using System.ComponentModel.DataAnnotations;
using Api.Domain.IdentityAccess;

namespace Api.Domain.Enrollment;

/// <summary>
/// A document the office was asked for, and when it was handed over.
///
/// <para>
/// Before this, releasing a transcript left no trace anywhere: the documents are built in the
/// browser and downloaded, so nothing reached the server at all. The office could not answer
/// "who asked for this student's TOR, and when did it go out" from the system.
/// </para>
///
/// <para>
/// Recorded by the office, not by students -- there is no request form in the Student Portal, so
/// every row here is entered by staff on somebody's behalf. A row starts as a request and
/// becomes a release when the document is actually printed; the two are separate moments and
/// both are kept, because the gap between them is the thing the office is usually asked about.
/// </para>
/// </summary>
public class DocumentRequest
{
    [Key]
    public Guid RequestID { get; set; }

    /// <summary>The student the document is about.</summary>
    public Guid StudentUserID { get; set; }
    public User? Student { get; set; }

    /// <summary>One of <see cref="DocumentKinds"/>.</summary>
    [MaxLength(40)]
    public required string DocumentKind { get; set; }

    /// <summary>
    /// Who asked. Usually the student, but a parent, an employer or another school asks often
    /// enough that it is worth a field of its own rather than guessing from the student.
    /// </summary>
    [MaxLength(120)]
    public string? RequestedBy { get; set; }

    /// <summary>Why they want it -- "for employment", "for transfer to USC". Printed on some documents.</summary>
    [MaxLength(300)]
    public string? Purpose { get; set; }

    public int Copies { get; set; } = 1;

    [MaxLength(500)]
    public string? Note { get; set; }

    /// <summary>The staff member who took the request down.</summary>
    public Guid RecordedByUserID { get; set; }
    public DateTime RecordedAt { get; set; }

    /// <summary>Set when the document is actually produced. Null means still outstanding.</summary>
    public DateTime? ReleasedAt { get; set; }
    public Guid? ReleasedByUserID { get; set; }

    /// <summary>
    /// How it went out -- printed, or handed over as a file. Free text rather than a code because
    /// the office's answer here is a note to itself, not something the system reasons about.
    /// </summary>
    [MaxLength(200)]
    public string? ReleaseNote { get; set; }

    public bool IsReleased => ReleasedAt != null;
}

/// <summary>
/// The documents the office hands out. The six that could already be printed, plus the ones added
/// alongside this log. Stored as a string so an old row still says what it was after the list grows.
/// </summary>
public static class DocumentKinds
{
    public const string CertificateOfEnrollment = "CertificateOfEnrollment";
    public const string CertificateOfGrades = "CertificateOfGrades";
    public const string TranscriptOfRecords = "TranscriptOfRecords";
    public const string EnrollmentSheet = "EnrollmentSheet";
    public const string EvaluationChecklist = "EvaluationChecklist";
    public const string ResidencySheet = "ResidencySheet";
    public const string CertificateOfGoodMoral = "CertificateOfGoodMoral";
    public const string HonorableDismissal = "HonorableDismissal";
    public const string CertificateOfGraduation = "CertificateOfGraduation";

    public static readonly string[] All =
    {
        CertificateOfEnrollment, CertificateOfGrades, CertificateOfGoodMoral, TranscriptOfRecords,
        EnrollmentSheet, EvaluationChecklist, ResidencySheet, HonorableDismissal, CertificateOfGraduation,
    };

    public static bool IsKnown(string? kind) => kind != null && All.Contains(kind);

    public static string Label(string kind) => kind switch
    {
        CertificateOfEnrollment => "Certificate of Enrollment",
        CertificateOfGrades => "Certificate of Grades",
        CertificateOfGoodMoral => "Certificate of Good Moral Character",
        TranscriptOfRecords => "Transcript of Records",
        EnrollmentSheet => "Enrollment Sheet",
        EvaluationChecklist => "Evaluation Checklist",
        ResidencySheet => "Residency Sheet",
        HonorableDismissal => "Honorable Dismissal",
        CertificateOfGraduation => "Certificate of Graduation",
        _ => kind,
    };
}
