namespace Api.DTOs.Payments;

/// <summary>Accounting ticking, or unticking, the enrollment fee of an applicant with no account yet.</summary>
public class SaveApplicationFeeDto
{
    public bool EnrollmentFeePaid { get; set; }
}
