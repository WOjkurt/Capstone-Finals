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
/// What a student is shown for one of their own terms on the Clearance screen.
///
/// <para>
/// Deliberately smaller than <see cref="PaymentStatusDto"/>. It drops Accounting's free-text
/// <c>Note</c>, which is written by one clerk for the next and may say things about a student
/// that were never meant to be read back to them -- the same reason a grade's
/// <c>ModificationReason</c> is kept off the student's copy. It drops the recording clerk's name
/// too: a student with a question goes to the Accounting Office, not to a person, and naming
/// whoever happened to tick the box invites them to go round the office instead of to it.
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
