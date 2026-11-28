using System.ComponentModel.DataAnnotations;
using Api.Domain.Enrollment;

namespace Api.Domain.IdentityAccess;

public class UserDetails
{
    [Key]
    public Guid UserDetailID { get; set; }

    public Guid UserID { get; set; }
    public User? User { get; set; }

    public required string Firstname { get; set; }
    public required string Lastname { get; set; }

    public string? LRN { get; set; }

    /// <summary>For students: the DBTC student ID (digits, e.g. 25060208). Empty until the school assigns one.</summary>
    [MaxLength(20)]
    public string? StudentID { get; set; }

    public int? ProgramID { get; set; }
    public AcademicProgram? Program { get; set; }

    /// <summary>For students: the curriculum they follow. Empty means "all subjects of the program" (old records).</summary>
    public Guid? CurriculumID { get; set; }
    public Curriculum? Curriculum { get; set; }

    public int? StudentType { get; set; }
    public int? StudentStatus { get; set; }
    public int? YearLevel { get; set; }

    public int? EmployeeID { get; set; }

    public Guid? PositionID { get; set; }
    public Position? Position { get; set; }

    /// <summary>
    /// For students: the day the Registrar marked them graduated. Empty for everybody still
    /// studying, which is what every "active student" sweep in the system means by active.
    ///
    /// <para>
    /// Its own column rather than a value of <see cref="StudentStatus"/>, which is an untyped int
    /// with no vocabulary written down anywhere -- only "1 // Enrolled" appears, hardcoded in two
    /// services -- so adding meanings to it would be guessing at what the imported records hold.
    /// A date also answers "when", which a status cannot, and which a Certificate of Graduation
    /// has to print.
    /// </para>
    ///
    /// <para>
    /// Graduating does NOT disable the account. A graduate still signs in to see their grades and
    /// ask for documents; what they stop being is a student the school is still teaching.
    /// </para>
    /// </summary>
    public DateOnly? GraduatedOn { get; set; }

    /// <summary>Who marked them graduated, for the activity log's sake and the Registrar's.</summary>
    public Guid? GraduatedByUserID { get; set; }

    /// <summary>
    /// For students: the day they left DBTC before finishing -- transferred out, dropped out, or
    /// otherwise gone. Empty for everybody still here and for everybody who graduated, which is
    /// a different ending with its own date.
    /// </summary>
    public DateOnly? LeftOn { get; set; }

    /// <summary>One of <see cref="StudentDeparture"/>. Null while they are still here.</summary>
    [MaxLength(30)]
    public string? LeftReason { get; set; }

    /// <summary>
    /// Where they went, when that is known: "University of San Carlos". An Honorable Dismissal is
    /// addressed to the school receiving them, so this is the one detail that document needs and
    /// the record cannot work out for itself.
    /// </summary>
    [MaxLength(200)]
    public string? LeftFor { get; set; }

    public Guid? LeftByUserID { get; set; }

    public bool IsRegular { get; set; } = true;

    /// <summary>
    /// For students: when they were marked irregular. Back major subjects passed since then count toward
    /// becoming regular again (6 units). Empty while regular.
    /// </summary>
    public DateTime? IrregularSince { get; set; }
}
