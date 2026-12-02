using System.ComponentModel.DataAnnotations;
using Api.Domain.IdentityAccess;

namespace Api.Domain.Enrollment;

/// <summary>
/// What Accounting has settled for one student in one term. Status only: no amount is stored
/// anywhere in this system.
///
/// <para>
/// That is a deliberate limit, not an omission. The school's real books live in the cashier's
/// own records, and a figure kept here would have to reconcile with them -- and would disagree
/// visibly the first time it did not. So this records only what was settled, how it was paid, and
/// whether the term is covered in full or by installment. Nobody can dispute a tick.
/// </para>
/// <para>
/// This does NOT release an enrollment hold. Marking a student fully paid and lifting their hold
/// are two deliberate actions, because a hold may exist for reasons other than this term's
/// balance, and nothing should be released as a side effect. See <see cref="EnrollmentHold"/>.
/// </para>
/// </summary>
public class PaymentStatus
{
    [Key]
    public Guid PaymentStatusID { get; set; }

    public Guid UserID { get; set; }
    public User? User { get; set; }

    public Guid TermID { get; set; }
    public AcademicTerm? Term { get; set; }

    /// <summary>One of <see cref="PaymentForms"/>, or null before Accounting has recorded one.</summary>
    [MaxLength(20)]
    public string? PaymentForm { get; set; }

    /// <summary>One of <see cref="PaymentPlans"/>, or null before Accounting has recorded one.</summary>
    [MaxLength(20)]
    public string? Plan { get; set; }

    /// <summary>Whether the enrollment fee itself has been settled.</summary>
    public bool EnrollmentFeePaid { get; set; }

    [MaxLength(500)]
    public string? Note { get; set; }

    public Guid RecordedByUserID { get; set; }
    public User? RecordedByUser { get; set; }
    public DateTime RecordedAt { get; set; }
    public DateTime? UpdatedAt { get; set; }
}

/// <summary>How the school takes money, in the office's own words.</summary>
public static class PaymentForms
{
    public const string Cash = "Cash";
    public const string GCash = "GCash";
    public const string Cheque = "Cheque";
    public const string BankDeposit = "BankDeposit";

    public static readonly string[] All = { Cash, GCash, Cheque, BankDeposit };

    public static string Label(string? form) => form switch
    {
        Cash => "Cash",
        GCash => "GCash",
        Cheque => "Cheque",
        BankDeposit => "Bank deposit or transfer",
        _ => "Not recorded",
    };
}

/// <summary>Whether the term is settled in one go or spread out.</summary>
public static class PaymentPlans
{
    /// <summary>The whole semester is settled.</summary>
    public const string FullSemester = "FullSemester";

    /// <summary>Being paid in parts; the office tracks the parts in their own books.</summary>
    public const string Installment = "Installment";

    public static readonly string[] All = { FullSemester, Installment };

    public static string Label(string? plan) => plan switch
    {
        FullSemester => "Paid in full",
        Installment => "Installment",
        _ => "Not recorded",
    };
}
