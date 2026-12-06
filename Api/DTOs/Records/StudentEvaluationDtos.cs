namespace Api.DTOs.Records;

/// <summary>A student's progress through their program's curriculum: what is done and what is left.</summary>
public class StudentEvaluationDto
{
    public Guid UserId { get; set; }
    public string FullName { get; set; } = string.Empty;
    public string? Lrn { get; set; }
    public string? StudentID { get; set; }
    public string ProgramCode { get; set; } = string.Empty;
    public string ProgramName { get; set; } = string.Empty;
    public int? YearLevel { get; set; }
    public Guid? CurriculumId { get; set; }
    /// <summary>For example "2018 curriculum (from SY 2018-2019)"; empty for old records without one.</summary>
    public string? CurriculumName { get; set; }

    public decimal TotalUnits { get; set; }
    /// <summary>Passed or credited.</summary>
    public decimal EarnedUnits { get; set; }
    public decimal InProgressUnits { get; set; }
    public decimal RemainingUnits { get; set; }

    public List<EvaluationSubjectDto> Subjects { get; set; } = new();
}

public class EvaluationSubjectDto
{
    public Guid SubjectId { get; set; }
    public string SubjectCode { get; set; } = string.Empty;
    public string SubjectTitle { get; set; } = string.Empty;
    public decimal Units { get; set; }
    public decimal LecHours { get; set; }
    public decimal LabHours { get; set; }
    /// <summary>Prerequisite codes and year standing as printed on the curriculum, e.g. "IT 101, 3rd year standing".</summary>
    public string? Prerequisites { get; set; }
    public string? Corequisites { get; set; }
    public int YearLevel { get; set; }
    public int Semester { get; set; }
    public bool IsMinor { get; set; }
    /// <summary>Passed, Credited, CrossEnrolled, PartiallyCredited, InProgress, Failed, Dropped, Withdrawn or NotTaken.</summary>
    public string Status { get; set; } = string.Empty;
    /// <summary>The final grade of the attempt that decided the status (a pass beats a fail).</summary>
    public decimal? FinalGrade { get; set; }
    public string? TermLabel { get; set; }
    /// <summary>For credited subjects: the other school and its grade as written.</summary>
    public string? CreditedFrom { get; set; }
    public string? CreditedGrade { get; set; }
    /// <summary>Units the Registrar credited (can be fewer than <see cref="Units"/>).</summary>
    public decimal? CreditedUnits { get; set; }
}

/// <summary>Everything printed on the Transcript of Records.</summary>
public class TranscriptDto
{
    public Guid UserId { get; set; }
    /// <summary>"LASTNAME, Firstname Middlename Suffix" from the enrollment form when there is one.</summary>
    public string FullName { get; set; } = string.Empty;
    public string? Lrn { get; set; }
    public string ProgramCode { get; set; } = string.Empty;
    public string ProgramName { get; set; } = string.Empty;
    public string? Address { get; set; }
    public DateOnly? DateOfBirth { get; set; }
    public string? PlaceOfBirth { get; set; }
    public string? Sex { get; set; }
    public string? Nationality { get; set; }
    /// <summary>The first term the student was enrolled in, e.g. "1st Semester, 2025-2026".</summary>
    public string? DateAdmitted { get; set; }
    /// <summary>Last school attended before DBTC (from the enrollment form).</summary>
    public string? EntranceData { get; set; }
    public List<TranscriptTermDto> Terms { get; set; } = new();
    public List<TranscriptCreditGroupDto> Credits { get; set; } = new();
}

public class TranscriptTermDto
{
    /// <summary>"1st Semester, 2025-2026" or "Summer, 2025-2026", as written on a transcript.</summary>
    public string Heading { get; set; } = string.Empty;
    public List<TranscriptRowDto> Rows { get; set; } = new();
}

public class TranscriptRowDto
{
    public string SubjectCode { get; set; } = string.Empty;
    public string SubjectTitle { get; set; } = string.Empty;
    /// <summary>"1.75", "5.00", "DO" (dropped officially), "W" (withdrawn), or empty when not graded yet.</summary>
    public string Final { get; set; } = string.Empty;
    public decimal Units { get; set; }
}

public class TranscriptCreditGroupDto
{
    public string SourceSchool { get; set; } = string.Empty;
    public List<TranscriptRowDto> Rows { get; set; } = new();
}

/// <summary>
/// A student's personal details for their records. Each value is the Registrar's saved one, or else the
/// enrollment form's; <see cref="FromForm"/> names the fields that came from the form.
/// </summary>
public class PersonalDetailsDto
{
    public Guid UserId { get; set; }
    public string Firstname { get; set; } = string.Empty;
    public string Lastname { get; set; } = string.Empty;
    public string? MiddleName { get; set; }
    public string? Suffix { get; set; }
    public string? Address { get; set; }
    public DateOnly? DateOfBirth { get; set; }
    public string? PlaceOfBirth { get; set; }
    public string? Sex { get; set; }
    public string? Nationality { get; set; }
    public string? EntranceData { get; set; }
    public string? DateAdmitted { get; set; }
    /// <summary>The first term the student was enrolled in, used when <see cref="DateAdmitted"/> is empty.</summary>
    public string? FirstTermEnrolled { get; set; }
    public bool HasEnrollmentForm { get; set; }
    public List<string> FromForm { get; set; } = new();
    public string? UpdatedBy { get; set; }
    public DateTime? UpdatedAt { get; set; }
}

/// <summary>What the Registrar saves. An empty field means "use the enrollment form".</summary>
public class UpdatePersonalDetailsDto
{
    /// <summary>Null keeps the current first name (older apps don't send it).</summary>
    [System.Text.Json.Serialization.JsonConverter(typeof(Api.Common.PlainNameConverter))] [Api.Common.PersonName] [System.ComponentModel.DataAnnotations.MaxLength(100)] public string? Firstname { get; set; }
    /// <summary>Null keeps the current last name.</summary>
    [System.Text.Json.Serialization.JsonConverter(typeof(Api.Common.PlainNameConverter))] [Api.Common.PersonName] [System.ComponentModel.DataAnnotations.MaxLength(100)] public string? Lastname { get; set; }
    [System.Text.Json.Serialization.JsonConverter(typeof(Api.Common.PlainNameConverter))] [Api.Common.PersonName] [System.ComponentModel.DataAnnotations.MaxLength(100)] public string? MiddleName { get; set; }
    [System.Text.Json.Serialization.JsonConverter(typeof(Api.Common.PlainNameConverter))] [Api.Common.PersonName] [System.ComponentModel.DataAnnotations.MaxLength(20)] public string? Suffix { get; set; }
    [System.ComponentModel.DataAnnotations.MaxLength(300)] public string? Address { get; set; }
    public DateOnly? DateOfBirth { get; set; }
    [System.ComponentModel.DataAnnotations.MaxLength(150)] public string? PlaceOfBirth { get; set; }
    [System.ComponentModel.DataAnnotations.MaxLength(20)] public string? Sex { get; set; }
    [System.ComponentModel.DataAnnotations.MaxLength(60)] public string? Nationality { get; set; }
    [System.ComponentModel.DataAnnotations.MaxLength(200)] public string? EntranceData { get; set; }
    [System.ComponentModel.DataAnnotations.MaxLength(60)] public string? DateAdmitted { get; set; }
}

/// <summary>
/// Regular or irregular, and progress back to regular: an irregular student becomes regular again after
/// passing 6 units of back major subjects (majors they had failed or dropped before).
/// </summary>
public class StandingDto
{
    public Guid UserId { get; set; }
    public bool IsRegular { get; set; }
    public DateTime? IrregularSince { get; set; }
    /// <summary>Back major units passed since <see cref="IrregularSince"/>.</summary>
    public decimal BackMajorUnitsPassed { get; set; }
    public decimal UnitsToRegular { get; set; } = StandingRules.BackMajorUnitsToRegular;
    /// <summary>The back major subjects counted in <see cref="BackMajorUnitsPassed"/>.</summary>
    public List<string> CountedSubjects { get; set; } = new();
    /// <summary>Subjects failed or dropped at DBTC and not yet passed or fully credited.</summary>
    public List<string> UnresolvedSubjects { get; set; } = new();
    /// <summary>Units the student is carrying in the active term.</summary>
    public decimal CurrentTermUnits { get; set; }

    /// <summary>
    /// The units a regular student of their year level carries this semester -- their curriculum's
    /// load, the same figure the Dean's list and the unit limit use.
    /// </summary>
    public decimal RegularLoadUnits { get; set; }

    /// <summary>True when they are carrying at least a regular student's load this term.</summary>
    public bool CarriesRegularLoad { get; set; }

    /// <summary>The active term the load was read from; null when no term is open.</summary>
    public string? CurrentTermLabel { get; set; }

    /// <summary>"MarkRegular", "MarkIrregular", or null when the status fits.</summary>
    public string? Suggestion { get; set; }
}

public class SetStandingDto
{
    public bool IsRegular { get; set; }
}

public static class StandingRules
{
    /// <summary>
    /// DBTC policy, from the Registrar (2026-11-29): an irregular student becomes regular again
    /// when they have passed their failed backlog subjects AND are carrying a regular student's
    /// study load for their year level and semester. Both, not either.
    ///
    /// <para>
    /// It replaces an earlier reading of the policy -- "six units of back major subjects" -- which
    /// was recorded at the time as a trigger still to confirm. It was wrong in two ways: it let a
    /// student back to regular with backlog subjects still outstanding, and it ignored the load
    /// they were actually carrying. BackMajorUnitsToRegular is kept because the figure is still
    /// shown on the profile as progress, but nothing decides anything by it any more.
    /// </para>
    /// </summary>
    public const decimal BackMajorUnitsToRegular = 6m;

    /// <summary>
    /// The load assumed when a student's curriculum says nothing for their year and semester --
    /// the same fallback the Dean's list uses, so the two never disagree about a regular load.
    /// </summary>
    public const decimal FallbackRegularLoadUnits = 15m;
}

/// <summary>An irregular student and their progress back to regular.</summary>
public class IrregularStudentDto
{
    public Guid UserId { get; set; }
    public string StudentName { get; set; } = string.Empty;
    public string? Lrn { get; set; }
    public string? ProgramCode { get; set; }
    public int? YearLevel { get; set; }
    public DateTime? IrregularSince { get; set; }
    public decimal BackMajorUnitsPassed { get; set; }

    /// <summary>Backlog subjects still owed -- the first half of the rule.</summary>
    public List<string> UnresolvedSubjects { get; set; } = new();

    /// <summary>Whether they are carrying a regular load this term -- the second half.</summary>
    public bool CarriesRegularLoad { get; set; }
    public decimal CurrentTermUnits { get; set; }
    public decimal RegularLoadUnits { get; set; }

    public bool ReadyToBeRegular { get; set; }
}

public class ShiftProgramDto
{
    public int ProgramId { get; set; }

    [System.ComponentModel.DataAnnotations.MaxLength(500)]
    public string Reason { get; set; } = string.Empty;
}

/// <summary>What the shift changed, and what the Registrar should look at next.</summary>
public class ShiftResultDto
{
    public string? FromProgramCode { get; set; }
    public int ProgramId { get; set; }
    public string ProgramCode { get; set; } = string.Empty;
    /// <summary>Old-program subjects the student is enrolled in and has no grade for yet.</summary>
    public int InProgressSubjects { get; set; }
    /// <summary>Old-program subjects still Pending; they may need rejecting.</summary>
    public int PendingSubjects { get; set; }
}

/// <summary>A subject passed or being taken in a previous program, which the Registrar may credit to the current one.</summary>
public class PreviousProgramSubjectDto
{
    public string SubjectCode { get; set; } = string.Empty;
    public string SubjectTitle { get; set; } = string.Empty;
    public string ProgramCode { get; set; } = string.Empty;
    public decimal Units { get; set; }
    /// <summary>Passed or InProgress.</summary>
    public string Status { get; set; } = string.Empty;
    public decimal? FinalGrade { get; set; }
    public string SchoolYear { get; set; } = string.Empty;
    public string TermLabel { get; set; } = string.Empty;
    /// <summary>The current program's subject with the same code or title, if any.</summary>
    public Guid? SuggestedSubjectId { get; set; }
    public string? SuggestedSubjectCode { get; set; }
    public decimal? SuggestedUnits { get; set; }
    public bool AlreadyCredited { get; set; }
}

/// <summary>A subject the student took, with or without a grade: one row of the residency record and grade sheet.</summary>
public class StudentGradeRowDto
{
    public Guid StudyLoadId { get; set; }
    public Guid? GradeId { get; set; }
    public string SubjectCode { get; set; } = string.Empty;
    public string SubjectTitle { get; set; } = string.Empty;
    public string ClassName { get; set; } = string.Empty;
    public decimal Units { get; set; }
    public decimal? MidtermGrade { get; set; }
    public decimal? FinalGrade { get; set; }
    /// <summary>1 Passed, 2 Failed, empty when there is no final grade yet.</summary>
    public int? Remarks { get; set; }
    public Guid TermId { get; set; }
    public string SchoolYear { get; set; } = string.Empty;
    public int Semester { get; set; }
    public string TermLabel { get; set; } = string.Empty;
    /// <summary>
    /// The year the student was in that term: stamped on the enrollment, or read off the subjects
    /// for imported records. Null when there is nothing to go on.
    /// </summary>
    public int? YearLevel { get; set; }
    /// <summary>1 Enrolled, 2 Dropped, 3 Withdrawn.</summary>
    public int LoadStatus { get; set; }
    public string? TeacherName { get; set; }

    /// <summary>When the Registrar last changed this mark, or null if nobody has.</summary>
    public DateTime? ModifiedAt { get; set; }

    /// <summary>
    /// Whether it can still be changed — only in the active term. Decided here so the screen
    /// never offers an Edit that the server would refuse.
    /// </summary>
    public bool CanModify { get; set; }
}

/// <summary>Whether a student has been marked graduated, and when.</summary>
public class GraduationDto
{
    public Guid UserId { get; set; }
    public required string FullName { get; set; }
    public string? ProgramName { get; set; }

    /// <summary>The day the Registrar marked them graduated; null while they are still studying.</summary>
    public DateOnly? GraduatedOn { get; set; }

    public bool HasGraduated { get; set; }

    /// <summary>Who marked them, so a wrong one can be traced rather than argued about.</summary>
    public string? MarkedByName { get; set; }
}

public class SetGraduatedDto
{
    /// <summary>The day they graduated. Null takes the mark off, for when it was the wrong student.</summary>
    public DateOnly? GraduatedOn { get; set; }
}

/// <summary>
/// A student who left before finishing, and what an Honorable Dismissal has to say about them.
/// The holds and uncleared terms are reported so the Registrar can see them, never to refuse.
/// </summary>
public class DepartureDto
{
    public Guid UserId { get; set; }
    public required string FullName { get; set; }
    public string? ProgramName { get; set; }

    public DateOnly? LeftOn { get; set; }
    public string? Reason { get; set; }
    public string? ReasonLabel { get; set; }

    /// <summary>The school receiving them, when it is known. An Honorable Dismissal names it.</summary>
    public string? LeftFor { get; set; }

    public bool HasLeft { get; set; }
    public string? MarkedByName { get; set; }

    /// <summary>The span the certificate states they were here: first and last term enrolled.</summary>
    public string? FirstTermLabel { get; set; }
    public string? LastTermLabel { get; set; }

    /// <summary>Open holds, e.g. "Unpaid balance". Shown as a warning before issuing.</summary>
    public List<string> OpenHolds { get; set; } = new();

    /// <summary>Terms they were enrolled in but were never cleared for.</summary>
    public List<string> UnclearedTerms { get; set; } = new();
}

public class SetDepartureDto
{
    /// <summary>The day they left. Null takes the mark off.</summary>
    public DateOnly? LeftOn { get; set; }

    /// <summary>One of StudentDeparture: Transferred, Dropped or Other.</summary>
    public string? Reason { get; set; }

    /// <summary>The school receiving them, for a transfer.</summary>
    public string? LeftFor { get; set; }
}
