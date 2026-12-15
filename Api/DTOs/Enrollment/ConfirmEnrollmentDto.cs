namespace Api.DTOs.Enrollment;

public class ConfirmEnrollmentDto
{
    /// <summary>Why the student is enrolled before Accounting recorded the enrollment fee. Needed only then.</summary>
    public string? UnpaidFeeReason { get; set; }
}
