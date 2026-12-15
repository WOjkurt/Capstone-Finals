namespace Api.DTOs.Enrollment;

public class EnrollmentApplicationResponseDto
{
    public Guid ApplicationID { get; set; }
    public Guid ResponseID { get; set; }
    public int ProgramID { get; set; }
    public Guid TermID { get; set; }
    // 1 = Pending, 2 = Approved, 3 = Rejected, 4 = Active, 5 = Confirmed, 6 = Withdrawn
    public int Status { get; set; }
    public Guid? ReviewedByUserID { get; set; }
    public Guid? StudentUserID { get; set; }
    public DateTime CreatedAt { get; set; }
    public Guid? CreatedByUserID { get; set; }
    public string? SchoolEmail { get; set; }

    /// <summary>An old student who enrolled again from the Student Portal.</summary>
    public bool IsReturning { get; set; }

    /// <summary>What a returning student changed since their last enrollment.</summary>
    public List<string> ChangedFields { get; set; } = new();

    /// <summary>
    /// True when Accounting is holding this student for an unpaid balance. It is their hold,
    /// not an amount: no money is stored in this system, so this says "Accounting says not yet"
    /// and nothing more. False for an applicant with no account, who has no hold to have.
    /// </summary>
    public bool HasUnpaidBalance { get; set; }

    /// <summary>
    /// True when Accounting has ticked "Enrollment fee paid" for this student in this
    /// application's term, or for this application when there is no account yet. Approving and
    /// confirming need it, or a written reason.
    /// </summary>
    public bool EnrollmentFeePaid { get; set; }

    /// <summary>Why the enrollment went ahead without the fee, if it did.</summary>
    public string? UnpaidFeeReason { get; set; }

    /// <summary>The office's "Date Confirmed": when the Registrar confirmed this term's
    /// enrollment, which is a different day from <see cref="CreatedAt"/>.</summary>
    public DateTime? ConfirmedAt { get; set; }

    public Guid? ConfirmedByUserID { get; set; }
    public DateTime? WithdrawnAt { get; set; }
    public Guid? WithdrawnByUserID { get; set; }
    public string? WithdrawnReason { get; set; }
    public DateTime? RejectedAt { get; set; }
    public string? RejectionReason { get; set; }

    public EnrollmentFormDto? Form { get; set; }
    public List<ContactDto> Contacts { get; set; } = new();
    public UserDetailsDto? UserDetails { get; set; }
}
