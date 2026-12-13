using eBiblioteka.Api.Data;
using eBiblioteka.Api.Data.Enums;
using eBiblioteka.Api.Exceptions;
using Microsoft.EntityFrameworkCore;

namespace eBiblioteka.Api.Services;

public class MemberEligibilityService : IMemberEligibilityService
{
    private readonly AppDbContext _db;

    public MemberEligibilityService(AppDbContext db)
    {
        _db = db;
    }

    public async Task<string?> GetRestrictionAsync(int userId)
    {
        var user = await _db.Users.AsNoTracking()
            .Where(u => u.Id == userId)
            .Select(u => new { u.IsBlocked, u.BlockReason })
            .FirstOrDefaultAsync()
            ?? throw new NotFoundException("Član nije pronađen.");

        if (user.IsBlocked)
        {
            return string.IsNullOrWhiteSpace(user.BlockReason)
                ? "Račun je blokiran."
                : $"Račun je blokiran: {user.BlockReason}";
        }

        var unpaid = await _db.Fines.CountAsync(f => f.UserId == userId && f.Status == FineStatus.Unpaid);
        if (unpaid == 1)
        {
            return "Postoji neplaćena zakasnina. Dok se ne plati, rezervacija i posudba knjiga nisu moguće.";
        }

        if (unpaid > 1)
        {
            return $"Postoje neplaćene zakasnine ({unpaid}). Dok se ne plate, rezervacija i posudba knjiga nisu moguće.";
        }

        return null;
    }
}
