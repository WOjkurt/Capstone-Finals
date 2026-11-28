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

    public Guid? UpdatedByUserID { get; set; }
    public DateTime UpdatedAt { get; set; }
}
