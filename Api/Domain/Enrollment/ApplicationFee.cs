using System.ComponentModel.DataAnnotations;
using Api.Domain.IdentityAccess;

namespace Api.Domain.Enrollment;

/// <summary>
/// Accounting's tick that a new applicant has paid the enrollment fee, before they have a student
/// account. The row existing IS the tick; unticking removes it.
///
/// <para>
/// <see cref="PaymentStatus"/> is kept per student, and an applicant is not one until the
/// Registrar approves the enrollment and creates the login -- which itself waits for the fee. When
/// the login is created the tick is copied to their PaymentStatus, and from then on that is the
/// record that counts.
/// </para>
/// </summary>
public class ApplicationFee
{
    [Key]
    public Guid ApplicationID { get; set; }
    public EnrollmentApplication? Application { get; set; }

    public Guid RecordedByUserID { get; set; }
    public User? RecordedByUser { get; set; }
    public DateTime RecordedAt { get; set; }
}
