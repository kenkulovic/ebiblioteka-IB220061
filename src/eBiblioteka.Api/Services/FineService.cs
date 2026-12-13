using eBiblioteka.Api.Constants;
using eBiblioteka.Api.Data;
using eBiblioteka.Api.Data.Entities;
using eBiblioteka.Api.Data.Enums;
using eBiblioteka.Api.Dtos;
using eBiblioteka.Api.Exceptions;
using eBiblioteka.Api.Extensions;
using Microsoft.EntityFrameworkCore;

namespace eBiblioteka.Api.Services;

public class FineService : IFineService
{
    private readonly AppDbContext _db;
    private readonly INotificationService _notifications;
    private readonly ILogger<FineService> _logger;

    public FineService(AppDbContext db, INotificationService notifications, ILogger<FineService> logger)
    {
        _db = db;
        _notifications = notifications;
        _logger = logger;
    }

    public async Task<PagedResultDto<FineDto>> GetAllAsync(FineQueryDto query)
    {
        return await FilterAndProject(_db.Fines.AsNoTracking(), query, includeMemberSearch: true)
            .ToPagedAsync(query);
    }

    public async Task<PagedResultDto<FineDto>> GetMineAsync(int userId, FineQueryDto query)
    {
        // Član vidi prvo neplaćene zakasnine, pa grupe "Neplaćene" i "Plaćene i stornirane" rade i kroz više stranica.
        var fines = _db.Fines.AsNoTracking().Where(f => f.UserId == userId);
        return await FilterAndProject(fines, query, includeMemberSearch: false, unpaidFirst: true).ToPagedAsync(query);
    }

    public async Task<FineDto?> GetForLoanAsync(int loanId) =>
        await FilterAndProject(_db.Fines.AsNoTracking().Where(f => f.LoanId == loanId),
                new FineQueryDto(), includeMemberSearch: false)
            .FirstOrDefaultAsync();

    public async Task<FineDto> PayAtCounterAsync(int adminId, int fineId)
    {
        var fine = await _db.Fines.Include(f => f.Loan).ThenInclude(l => l.Book)
            .FirstOrDefaultAsync(f => f.Id == fineId)
            ?? throw new NotFoundException("Zakasnina nije pronađena.");

        if (fine.Status == FineStatus.Paid)
        {
            throw new ConflictException("Zakasnina je već plaćena.");
        }

        if (fine.Status == FineStatus.Cancelled)
        {
            throw new ConflictException("Zakasnina je stornirana i ne naplaćuje se.");
        }

        var now = DateTime.UtcNow;
        var staleBefore = now.AddMinutes(-LibraryRules.PendingPaymentMinutes);

        // Online plaćanje pokrenuto u posljednjih 30 minuta može još uspjeti: šalterska uplata bi tada
        // dovela do dvostruke naplate. Starije plaćanje je napušteno (aplikacija zatvorena prije odobrenja).
        if (await _db.Payments.AnyAsync(p =>
                p.FineId == fineId && p.Status == PaymentStatus.Pending && p.CreatedAt >= staleBefore))
        {
            throw new ConflictException(
                $"Član je upravo pokrenuo online plaćanje ove zakasnine. Šalterska uplata je moguća kad član " +
                $"otkaže plaćanje ili nakon {LibraryRules.PendingPaymentMinutes} minuta.");
        }

        // Napušteno plaćanje se zatvara i šalterska uplata se upisuje u istoj transakciji. Zatvaranje ide prvo,
        // jer baza dozvoljava samo jednu otvorenu ili završenu uplatu po zakasnini.
        await using var transaction = await _db.Database.BeginTransactionAsync();

        var abandoned = await _db.Payments
            .Where(p => p.FineId == fineId && p.Status == PaymentStatus.Pending)
            .ExecuteUpdateAsync(s => s.SetProperty(p => p.Status, PaymentStatus.Failed));

        fine.Status = FineStatus.Paid;
        fine.PaidAt = now;

        _db.Payments.Add(new Payment
        {
            FineId = fine.Id,
            Method = PaymentMethod.Counter,
            Status = PaymentStatus.Completed,
            AmountKm = fine.Amount,
            CreatedAt = now,
            CompletedAt = now
        });

        _notifications.AddWithEmail(fine.UserId, "Zakasnina plaćena",
            $"Evidentirana je uplata zakasnine od {fine.Amount:0.00} KM za knjigu \"{fine.Loan.Book.Title}\".");

        await _db.SaveChangesAsync();
        await transaction.CommitAsync();
        await _notifications.SendPendingEmailsAsync();

        _logger.LogInformation(
            "Zakasnina {FineId} plaćena na šalteru (bibliotekar {AdminId}), zatvoreno napuštenih online plaćanja: {Abandoned}",
            fineId, adminId, abandoned);

        return await FilterAndProject(_db.Fines.AsNoTracking().Where(f => f.Id == fineId),
                new FineQueryDto(), includeMemberSearch: false)
            .FirstAsync();
    }

    private static IQueryable<FineDto> FilterAndProject(
        IQueryable<Fine> fines,
        FineQueryDto query,
        bool includeMemberSearch,
        bool unpaidFirst = false)
    {
        // Plaćanje na čekanju duže od 30 minuta smatra se napuštenim i ne prikazuje se kao "u toku".
        var staleBefore = DateTime.UtcNow.AddMinutes(-LibraryRules.PendingPaymentMinutes);

        if (query.UserId.HasValue)
        {
            fines = fines.Where(f => f.UserId == query.UserId.Value);
        }

        if (query.Status.HasValue)
        {
            fines = fines.Where(f => f.Status == query.Status.Value);
        }

        if (!string.IsNullOrWhiteSpace(query.Search))
        {
            var search = query.Search.Trim();
            fines = includeMemberSearch
                ? fines.Where(f =>
                    f.Loan.Book.Title.Contains(search) ||
                    (f.User.FirstName + " " + f.User.LastName).Contains(search) ||
                    f.User.MembershipNumber.Contains(search))
                : fines.Where(f => f.Loan.Book.Title.Contains(search));
        }

        var ordered = unpaidFirst
            ? fines.OrderBy(f => f.Status == FineStatus.Unpaid ? 0 : 1).ThenByDescending(f => f.CreatedAt)
            : fines.OrderByDescending(f => f.CreatedAt);

        return ordered
            .ThenByDescending(f => f.Id)
            .Select(f => new FineDto
            {
                Id = f.Id,
                Amount = f.Amount,
                DaysLate = f.DaysLate,
                Status = f.Status,
                CreatedAt = f.CreatedAt,
                PaidAt = f.PaidAt,
                LoanId = f.LoanId,
                BookId = f.Loan.BookId,
                BookTitle = f.Loan.Book.Title,
                BookHasCover = f.Loan.Book.CoverImage != null,
                UserId = f.UserId,
                UserFullName = f.User.FirstName + " " + f.User.LastName,
                PendingPaymentId = f.Payments
                    .Where(p => p.Status == PaymentStatus.Pending && p.CreatedAt >= staleBefore)
                    .Select(p => (int?)p.Id)
                    .FirstOrDefault(),
                PaymentMethod = f.Payments
                    .Where(p => p.Status == PaymentStatus.Completed)
                    .OrderByDescending(p => p.CreatedAt)
                    .Select(p => (PaymentMethod?)p.Method)
                    .FirstOrDefault()
            });
    }
}
