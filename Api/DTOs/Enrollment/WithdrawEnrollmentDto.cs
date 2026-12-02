namespace Api.DTOs.Enrollment;

/// <summary>Why a term's enrollment was withdrawn, in the Registrar's words. Optional.</summary>
public class WithdrawEnrollmentDto
{
    public string? Reason { get; set; }
}
