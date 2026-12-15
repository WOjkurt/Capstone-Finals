using System.ComponentModel.DataAnnotations;

namespace Api.Domain.Audit;

/// <summary>
/// One staff action worth tracing later: who did what, when, to which student and term.
/// Names are copied at the time of the action so the log still reads correctly if people are renamed.
/// </summary>
public class ActivityLog
{
    [Key]
    public Guid ActivityLogID { get; set; }

    public DateTime OccurredAt { get; set; }

    public Guid? ActorUserID { get; set; }

    [MaxLength(200)]
    public string ActorName { get; set; } = string.Empty;

    public int? ActorRole { get; set; }

    /// <summary>One of <see cref="ActivityActions"/>.</summary>
    [MaxLength(50)]
    public required string Action { get; set; }

    public Guid? StudentUserID { get; set; }

    [MaxLength(200)]
    public string? StudentName { get; set; }

    public Guid? TermID { get; set; }

    [MaxLength(1000)]
    public required string Summary { get; set; }
}

public static class ActivityActions
{
    public const string SignInBlocked = "SIGN_IN_BLOCKED";
    public const string AccessDenied = "ACCESS_DENIED";
    public const string LoadsSaved = "LOADS_SAVED";
    public const string ForcedEnrollment = "FORCED_ENROLLMENT";
    public const string LoadsFinalized = "LOADS_FINALIZED";
    public const string LoadStatusChanged = "LOAD_STATUS_CHANGED";
    public const string OverloadApproved = "OVERLOAD_APPROVED";
    public const string YearLevelChanged = "YEAR_LEVEL_CHANGED";
    public const string CreditAdded = "CREDIT_ADDED";
    public const string CreditEdited = "CREDIT_EDITED";
    public const string CreditRemoved = "CREDIT_REMOVED";
    public const string CreditsImported = "CREDITS_IMPORTED";
    public const string FormsImported = "FORMS_IMPORTED";
    public const string EmailsImported = "EMAILS_IMPORTED";
    public const string GradeCorrectionApproved = "GRADE_CORRECTION_APPROVED";
    public const string GradeCorrectionRejected = "GRADE_CORRECTION_REJECTED";
    public const string TeacherAssigned = "TEACHER_ASSIGNED";
    public const string ClearanceChanged = "CLEARANCE_CHANGED";
    public const string PersonalDetailsUpdated = "PERSONAL_DETAILS_UPDATED";
    public const string StandingChanged = "STANDING_CHANGED";
    public const string ProgramShifted = "PROGRAM_SHIFTED";
    public const string SettingsChanged = "SETTINGS_CHANGED";
    public const string HoldAdded = "HOLD_ADDED";
    public const string HoldRemoved = "HOLD_REMOVED";
    public const string ReenrollmentSubmitted = "REENROLLMENT_SUBMITTED";
    public const string CurriculumChanged = "CURRICULUM_CHANGED";
    public const string StudentIdChanged = "STUDENT_ID_CHANGED";
    public const string RecordsImported = "RECORDS_IMPORTED";
    public const string SchoolEmailSet = "SCHOOL_EMAIL_SET";
    public const string GradeSubmitted = "GRADE_SUBMITTED";
    public const string StaffCreated = "STAFF_CREATED";
    public const string RoleChanged = "ROLE_CHANGED";
    public const string AccountDisabled = "ACCOUNT_DISABLED";
    public const string AccountReactivated = "ACCOUNT_REACTIVATED";
    public const string ApplicationApproved = "APPLICATION_APPROVED";
    public const string ApplicationRejected = "APPLICATION_REJECTED";
    public const string AccountLinked = "ACCOUNT_LINKED";

    /// <summary>
    /// The school emailed an applicant: accepted, or their school email issued. Recorded whether
    /// or not it arrived, because "we told them" and "we tried to tell them" lead to different
    /// next steps for whoever picks the application up afterwards.
    /// </summary>
    public const string ApplicantNotified = "APPLICANT_NOTIFIED";

    /// <summary>
    /// The Registrar changed a grade that was already recorded. GradeCorrectionApproved and
    /// GradeCorrectionRejected stay defined even once that workflow is gone, because log rows
    /// written under them are still in the table and would otherwise render as raw codes.
    /// </summary>
    public const string GradeModified = "GRADE_MODIFIED";

    /// <summary>A Program Head or College Head checked a class's grade sheet.</summary>
    public const string GradeSheetVerified = "GRADE_SHEET_VERIFIED";

    /// <summary>The Registrar let a term's grades out to students, or pulled them back.</summary>
    public const string GradesReleased = "GRADES_RELEASED";

    /// <summary>
    /// A document the office was asked for was recorded, or handed over. Both go in the activity
    /// log as well as the DocumentRequests table: the table answers "what has this student been
    /// given", the log answers "what did this clerk do on Tuesday", and the office asks both.
    /// </summary>
    public const string DocumentRequested = "DOCUMENT_REQUESTED";

    /// <summary>A document was released -- which, before this existed, left no trace at all.</summary>
    public const string DocumentReleased = "DOCUMENT_RELEASED";

    /// <summary>The Registrar marked a student graduated -- the end of their time as a student.</summary>
    public const string StudentGraduated = "STUDENT_GRADUATED";

    /// <summary>And took it back off, which is nearly always the wrong student having been picked.</summary>
    public const string GraduationUndone = "GRADUATION_UNDONE";

    /// <summary>The Registrar marked a student as having left before finishing.</summary>
    public const string StudentLeft = "STUDENT_LEFT";

    /// <summary>And took it back off.</summary>
    public const string DepartureUndone = "DEPARTURE_UNDONE";

    /// <summary>The Registrar confirmed a term's enrollment, the step that produces the
    /// Enrollment Sheet.</summary>
    public const string EnrollmentConfirmed = "ENROLLMENT_CONFIRMED";

    /// <summary>A term's enrollment was withdrawn. Not the same as a student leaving the
    /// school, which is <see cref="StudentLeft"/>.</summary>
    public const string EnrollmentWithdrawn = "ENROLLMENT_WITHDRAWN";

    /// <summary>Accounting ticked, or unticked, the enrollment fee of an applicant with no account yet.</summary>
    public const string ApplicationFeeRecorded = "APPLICATION_FEE_RECORDED";

    /// <summary>The College Head advised that an enrolled subject be dropped or withdrawn, or the advice was dismissed.</summary>
    public const string LoadAdvice = "LOAD_ADVICE";

    public static readonly string[] All =
    {
        LoadsSaved, ForcedEnrollment, LoadsFinalized, LoadStatusChanged, OverloadApproved, YearLevelChanged,
        CreditAdded, CreditEdited, CreditRemoved, CreditsImported, FormsImported, EmailsImported, GradeCorrectionApproved, GradeCorrectionRejected, TeacherAssigned, ClearanceChanged,
        PersonalDetailsUpdated, StandingChanged, ProgramShifted, SettingsChanged, HoldAdded, HoldRemoved, ReenrollmentSubmitted, CurriculumChanged, StudentIdChanged, RecordsImported, SchoolEmailSet,
        DocumentRequested, DocumentReleased, StudentGraduated, GraduationUndone, StudentLeft, DepartureUndone, GradeSubmitted, StaffCreated, RoleChanged, AccountDisabled, AccountReactivated, ApplicationApproved, ApplicationRejected, AccountLinked,
        SignInBlocked, AccessDenied, ApplicantNotified, GradeModified, GradeSheetVerified, GradesReleased,
        EnrollmentConfirmed, EnrollmentWithdrawn, ApplicationFeeRecorded
    };
}
