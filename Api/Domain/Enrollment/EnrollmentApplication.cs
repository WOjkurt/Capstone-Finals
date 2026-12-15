using System.ComponentModel.DataAnnotations;
using Api.Domain.IdentityAccess;

namespace Api.Domain.Enrollment;

public class EnrollmentApplication
{
    [Key]
    public Guid ApplicationID { get; set; }

    public Guid ResponseID { get; set; }
    public EnrollmentResponse? Response { get; set; }

    public int ProgramID { get; set; }
    public AcademicProgram? Program { get; set; }

    public Guid TermID { get; set; }
    public AcademicTerm? Term { get; set; }

    public int Status { get; set; }

    public Guid? ReviewedByUserID { get; set; }
    public User? ReviewedByUser { get; set; }

    public Guid? StudentUserID { get; set; }
    public User? StudentUser { get; set; }

    public string? SchoolEmail { get; set; }

    public DateTime CreatedAt { get; set; }

    public Guid? CreatedByUserID { get; set; }
    public User? CreatedByUser { get; set; }

    /// <summary>True when an old student enrolled again from the Student Portal (their account already exists).</summary>
    public bool IsReturning { get; set; }

    /// <summary>
    /// When the Registrar confirmed this term's enrollment. Null until then. This is the
    /// office's "Date Confirmed": <see cref="CreatedAt"/> is when the student sent the form,
    /// which is a different day and sometimes a different month.
    /// </summary>
    public DateTime? ConfirmedAt { get; set; }

    public Guid? ConfirmedByUserID { get; set; }
    public User? ConfirmedByUser { get; set; }

    /// <summary>When this term's enrollment was withdrawn, if it was.</summary>
    public DateTime? WithdrawnAt { get; set; }

    public Guid? WithdrawnByUserID { get; set; }
    public User? WithdrawnByUser { get; set; }

    /// <summary>Why it was withdrawn, in the Registrar's words.</summary>
    public string? WithdrawnReason { get; set; }

    /// <summary>When the Registrar rejected the application; <see cref="ReviewedByUserID"/> says who.</summary>
    public DateTime? RejectedAt { get; set; }

    /// <summary>Why it was rejected, in the Registrar's words. Required since UAT-005, so it can be
    /// read on the application itself and not only in the Activity Log.</summary>
    [MaxLength(1000)]
    public string? RejectionReason { get; set; }

    /// <summary>
    /// The applicant's name, copied from the form when it is processed. Accounting records a new
    /// applicant's enrollment fee before there is an account to read a name from, and the form
    /// itself stays closed to that office. Null for a returning student, whose account has it.
    /// </summary>
    [MaxLength(100)]
    public string? ApplicantFirstname { get; set; }

    [MaxLength(100)]
    public string? ApplicantLastname { get; set; }

    /// <summary>Why the enrollment went ahead before Accounting recorded the enrollment fee, if it did.</summary>
    [MaxLength(500)]
    public string? UnpaidFeeReason { get; set; }

    /// <summary>For a returning student: what they changed since last time, e.g. "Mobile Number, Barangay, Father".</summary>
    [MaxLength(2000)]
    public string? ChangedFields { get; set; }
}
