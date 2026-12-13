using eBiblioteka.Api.Dtos;

namespace eBiblioteka.Api.Services;

public interface ILoanService
{
    Task<LoanDto> IssueAsync(int adminId, IssueLoanDto dto);
    Task<LoanDto> ReturnAsync(int adminId, int loanId);
    Task<LoanDto> ExtendAsync(int userId, int loanId);
    Task<PagedResultDto<LoanDto>> GetMineAsync(int userId, LoanQueryDto query);
    Task<LoanDetailsDto> GetMineDetailsAsync(int userId, int loanId);
    Task<PagedResultDto<LoanDto>> GetAllAsync(LoanQueryDto query);

    Task<IssueCheckDto> CheckIssueAsync(int userId, int bookId);
    Task<ReturnPreviewDto> PreviewReturnAsync(int loanId);

    // Obavijest + e-mail članovima čiji rok povrata ističe sutra (svaki član dobije podsjetnik samo jednom po roku).
    Task<int> SendDueRemindersAsync();
}
