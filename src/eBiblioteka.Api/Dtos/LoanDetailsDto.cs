namespace eBiblioteka.Api.Dtos;

// Detalji jedne posudbe člana: posudba, njena zakasnina i ocjena (ako postoje).
public class LoanDetailsDto
{
    public LoanDto Loan { get; set; } = null!;
    public FineDto? Fine { get; set; }
    public ReviewDto? Review { get; set; }
}
