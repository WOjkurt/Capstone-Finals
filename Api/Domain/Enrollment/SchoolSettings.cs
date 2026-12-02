using System.ComponentModel.DataAnnotations;

namespace Api.Domain.Enrollment;

/// <summary>
/// School-wide values the Registrar can change. One row at most; with no row the defaults in
/// StudyLoadService apply.
/// </summary>
public class SchoolSettings
{
    public const int SingleId = 1;

    [Key]
    public int SettingsID { get; set; } = SingleId;

    public decimal SummerMaxUnits { get; set; }
    public decimal GraduatingSummerMaxUnits { get; set; }

    /// <summary>Dean's list: highest GWA that qualifies. Null = DBTC's 1.7.</summary>
    public decimal? DeansListMaxGwa { get; set; }
    /// <summary>Dean's list: no subject grade may be higher (worse) than this. Null = DBTC's 2.3.</summary>
    public decimal? DeansListWorstGrade { get; set; }

    /// <summary>
    /// The highest mark that still passes. Null means the DBTC default of 3.0.
    ///
    /// <para>
    /// Forward-looking only. A grade's Passed/Failed remark is worked out when the mark is
    /// recorded and stored on the row, so changing this never rewrites what is already on
    /// record -- which is the point: a student who passed under the old mark did pass, and a
    /// transcript printed last year must not quietly change meaning. The screen says so.
    /// </para>
    /// </summary>
    public decimal? PassingGrade { get; set; }

    /// <summary>
    /// The most units one subject may be given, lecture and laboratory added together. Null
    /// means the default in <see cref="Services.SubjectService.DefaultMaxSubjectUnits"/>.
    ///
    /// <para>
    /// This is the Registrar's call, not a number in the code: what counts as too big for a
    /// single subject is the school's own rule, and a practicum is not a lecture. It is checked
    /// when a subject is saved by hand, so changing it never touches subjects already on a
    /// curriculum -- the same forward-only rule as <see cref="PassingGrade"/>.
    /// </para>
    /// </summary>
    public decimal? MaxSubjectUnits { get; set; }

    /// <summary>The most hours a week one subject may be given, lecture and laboratory added
    /// together. Null means <see cref="Services.SubjectService.DefaultMaxSubjectHours"/>.</summary>
    public decimal? MaxSubjectHours { get; set; }

    public Guid? UpdatedByUserID { get; set; }
    public DateTime UpdatedAt { get; set; }
}
