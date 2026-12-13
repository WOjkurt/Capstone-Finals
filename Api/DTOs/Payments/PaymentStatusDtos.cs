using System.ComponentModel.DataAnnotations;

namespace Api.DTOs.Payments;

/// <summary>What Accounting has settled for one student in one term. No amount, by design.</summary>
public class PaymentStatusDto
{
    public Guid PaymentStatusID { get; set; }
    public Guid UserID { get; set; }
    public Guid TermID { get; set; }
    public string? TermLabel { get; set; }

    public string? PaymentForm { get; set; }
    /// <summary>The payment form in the office's words, e.g. "Bank deposit or transfer".</summary>
    public string PaymentFormLabel { get; set; } = "Not recorded";

    public string? Plan { get; set; }
    /// <summary>The plan in the office's words, e.g. "Paid in full".</summary>
    public string PlanLabel { get; set; } = "Not recorded";

    public bool EnrollmentFeePaid { get; set; }
    public string? Note { get; set; }

    public string? RecordedByName { get; set; }
    public DateTime RecordedAt { get; set; }
    public DateTime? UpdatedAt { get; set; }
}

/// <summary>
/// One line of the student's own payment statement, as the Accounting Office already writes it.
///
/// <para>
/// This carries the same columns as the printed slip in the registrar app
/// (<c>payment_pdf.dart</c>), including the recording clerk and the note, because that slip is
/// handed to the student across the counter today. Its own reasoning is the point: it says what
/// was recorded, "by whom and when -- which is exactly what a student arguing 'but I already
/// paid' needs". A screen that showed the student less than the paper they can ask for would
/// send them to the counter to get the rest, which is the opposite of why it exists.
/// </para>
/// <para>
/// There is no amount here because there is no amount anywhere in this system. This says what
/// was settled and how, and it cannot be read as proof of a zero balance.
/// </para>
/// </summary>
public class StudentPaymentStatusDto
{
    public Guid TermID { get; set; }
    public string? TermLabel { get; set; }

    /// <summary>The payment form in the office's words, or "Not recorded".</summary>
    public string PaymentFormLabel { get; set; } = "Not recorded";

    /// <summary>The plan in the office's words, or "Not recorded".</summary>
    public string PlanLabel { get; set; } = "Not recorded";

    public bool EnrollmentFeePaid { get; set; }

    /// <summary>Accounting's note for the term, as it appears on the printed statement.</summary>
    public string? Note { get; set; }

    /// <summary>Who in the office recorded it. On the slip as "Recorded by".</summary>
    public string? RecordedByName { get; set; }

    /// <summary>When Accounting first recorded this term.</summary>
    public DateTime RecordedAt { get; set; }

    /// <summary>When they last changed it, or null if they never have.</summary>
    public DateTime? UpdatedAt { get; set; }
}

/// <summary>
/// One line of the office's term report: a student, and what Accounting has settled for them.
///
/// <para>
/// Carries the student's own details because this list is read and printed on its own, away from
/// the screen that looked the student up -- a row that says only "Full semester" against a UserID
/// is no use to the office that has to act on it.
/// </para>
///
/// <para>
/// Students with nothing recorded are included, with <see cref="Status"/> null. The office needs
/// to see who has NOT settled far more than who has, and a report that silently omits them
/// answers the easy question only.
/// </para>
/// </summary>
public class TermPaymentRowDto
{
    public Guid UserID { get; set; }
    public string StudentName { get; set; } = string.Empty;
    public string? StudentID { get; set; }
    public string? Lrn { get; set; }
    public string? ProgramCode { get; set; }
    public int? YearLevel { get; set; }

    /// <summary>Null when Accounting has recorded nothing for this student in this term.</summary>
    public PaymentStatusDto? Status { get; set; }
}

/// <summary>
/// One student enrolling for a term, as the Accounting Office's "New enrollees" list shows them:
/// who they are, where their enrollment stands, and whether the enrollment fee is ticked.
///
/// <para>
/// Built from the enrollment applications, so it holds this term's enrollees only, not the whole
/// student body. It carries no form data: the name comes from the student's account, which
/// Accounting could already read. The forms themselves stay closed to role 7.
/// </para>
/// </summary>
public class TermEnrolleeDto
{
    public Guid ApplicationID { get; set; }
    public Guid UserID { get; set; }
    public string Firstname { get; set; } = string.Empty;
    public string Lastname { get; set; } = string.Empty;
    public string? StudentID { get; set; }
    public int? ProgramID { get; set; }
    public string? ProgramCode { get; set; }
    public int? YearLevel { get; set; }

    /// <summary>True for an old student enrolling again; false for a first-time enrollee.</summary>
    public bool IsReturning { get; set; }

    /// <summary>The application status: 1 Pending, 2 Approved, 4 Active, 5 Confirmed.</summary>
    public int ApplicationStatus { get; set; }

    /// <summary>The same status in the office's words, e.g. "Waiting for the fee".</summary>
    public string StageLabel { get; set; } = string.Empty;

    public bool EnrollmentFeePaid { get; set; }
    public DateTime AppliedAt { get; set; }
}

/// <summary>The "New enrollees" list for one term.</summary>
public class TermEnrolleesDto
{
    public List<TermEnrolleeDto> Enrollees { get; set; } = [];

    /// <summary>
    /// New applicants for this term who have no student account yet (Pending or Approved, not
    /// linked). Accounting cannot record a fee for them until the Registrar links the account,
    /// so they are counted rather than listed, and the screen says so.
    /// </summary>
    public int WaitingForAccount { get; set; }
}

/// <summary>
/// Accounting recording or correcting a term's payment status.
///
/// <para>
/// Every field is optional: the office may know the form of payment before the plan, or tick the
/// enrollment fee on its own. Null means "not recorded yet", which is why Plan and PaymentForm
/// are nullable strings rather than enums with a zero value that would read as a real answer.
/// </para>
/// </summary>
public class SavePaymentStatusDto
{
    [Required]
    public Guid TermID { get; set; }

    /// <summary>One of <see cref="Api.Domain.Enrollment.PaymentForms"/>.</summary>
    [MaxLength(20)]
    public string? PaymentForm { get; set; }

    /// <summary>One of <see cref="Api.Domain.Enrollment.PaymentPlans"/>.</summary>
    [MaxLength(20)]
    public string? Plan { get; set; }

    public bool EnrollmentFeePaid { get; set; }

    [MaxLength(500)]
    public string? Note { get; set; }
}
