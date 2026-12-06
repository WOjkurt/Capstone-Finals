using System.ComponentModel.DataAnnotations;
using Api.Domain.IdentityAccess;

namespace Api.Domain.Enrollment;

public class StudyLoad
{
    [Key]
    public Guid StudyLoadID { get; set; }

    public Guid UserID { get; set; }
    public User? User { get; set; }

    public Guid ClassID { get; set; }
    public Class? Class { get; set; }

    public int LoadStatus { get; set; }

    /// <summary>
    /// The student's year level when this load was made, or null for a record that predates the
    /// system stamping it.
    ///
    /// <para>
    /// Stored rather than read from <see cref="Api.Domain.IdentityAccess.UserDetails.YearLevel"/>
    /// because that field holds one value -- where the student is NOW. Promote them and every
    /// past term silently relabels itself to their new level, so a transcript read in August
    /// disagrees with the same transcript read in June. A year level belongs to the enrollment,
    /// not to the person.
    /// </para>
    /// </summary>
    public int? YearLevel { get; set; }

    public DateTime CreatedAt { get; set; }

    public Guid? CreatedByUserID { get; set; }
    public User? CreatedByUser { get; set; }

    // ── Force Enrollment Audit ───────────────────────────────────────
    public bool IsForced { get; set; }
    public Guid? ForcedByUserID { get; set; }
    public User? ForcedByUser { get; set; }

    [MaxLength(Api.Constants.ValidationConstants.NotesMax)]
    public string? ForcedReason { get; set; }
}
