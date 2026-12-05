using Microsoft.AspNetCore.Mvc.ModelBinding;

namespace Api.DTOs.Enrollment;

/// <summary>
/// What the Registrar narrowed the Enrollment list to. Every field is optional and null means
/// "do not narrow by this", so an empty filter is the whole list.
///
/// <para>
/// These are the filters the office already has in the system they use today, in their words:
/// school year, semester, grade level, student type, paid or not, department, and the dates a
/// record was confirmed between.
/// </para>
/// </summary>
public class EnrollmentListFilterDto
{
    /// <summary>
    /// 1 Pending, 2 Approved, 3 Rejected, 4 Active, 5 Confirmed, 6 Withdrawn.
    ///
    /// <para>
    /// NEVER bound from the query string. Callers send <c>?status=approved</c> by name, and this
    /// object is bound from the same query: without this attribute ASP.NET also binds "approved"
    /// into this int and fails, which [ApiController] turns into a 400 before the action runs.
    /// The controller parses the name and sets this itself.
    /// </para>
    /// </summary>
    [BindNever]
    public int? Status { get; set; }

    /// <summary>A single term, when she picked one outright.</summary>
    public Guid? TermID { get; set; }

    /// <summary>e.g. "2026-2027". Narrows across both semesters of that year.</summary>
    public string? SchoolYear { get; set; }

    /// <summary>1 First, 2 Second, 3 Summer.</summary>
    public int? Semester { get; set; }

    /// <summary>The incoming grade level on the form: the year they are enrolling INTO.</summary>
    public int? YearLevel { get; set; }

    /// <summary>Student type. True = old student enrolling again, false = new student.</summary>
    public bool? IsReturning { get; set; }

    /// <summary>Their "department": the academic program.</summary>
    public int? ProgramID { get; set; }

    /// <summary>
    /// True = only students Accounting is holding for an unpaid balance. False = only students
    /// with no such hold.
    ///
    /// <para>
    /// This reads Accounting's hold, not a sum of money: no amount is stored anywhere in this
    /// system. An applicant with no account yet has no hold and so counts as not held.
    /// </para>
    /// </summary>
    public bool? HasUnpaidBalance { get; set; }

    /// <summary>Confirmed on or after this date. The office's "Date confirmed from".</summary>
    public DateTime? ConfirmedFrom { get; set; }

    /// <summary>Confirmed on or before this date, the whole day included.</summary>
    public DateTime? ConfirmedTo { get; set; }

    /// <summary>Part of a name, matched against the form's first and last name.</summary>
    public string? Search { get; set; }

    /// <summary>
    /// One student's own enrollments, by their account. This is the student's enrollment
    /// history: every term they applied for, were confirmed in, or withdrew from.
    ///
    /// <para>
    /// Only a row that reached an account can match. A new applicant whose login has not been
    /// created yet has no <c>StudentUserID</c>, so their form belongs to the Enrollment list and
    /// not to anybody's history -- which is correct: until the account exists there is no
    /// student to have a history.
    /// </para>
    /// </summary>
    public Guid? StudentUserID { get; set; }

    /// <summary>True when nothing was narrowed, so the caller can take the cheaper path.</summary>
    public bool IsEmpty =>
        Status == null && TermID == null && string.IsNullOrWhiteSpace(SchoolYear) && Semester == null &&
        YearLevel == null && IsReturning == null && ProgramID == null && HasUnpaidBalance == null &&
        ConfirmedFrom == null && ConfirmedTo == null && string.IsNullOrWhiteSpace(Search) &&
        StudentUserID == null;
}
