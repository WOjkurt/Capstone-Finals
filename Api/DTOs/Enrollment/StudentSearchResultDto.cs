using Api.Domain.IdentityAccess;

namespace Api.DTOs.Enrollment;

public class StudentSearchResultDto
{
    public Guid UserId { get; set; }
    public string FullName { get; set; } = string.Empty;
    public string? Email { get; set; }
    /// <summary>False for students imported from the registrar's records who have not signed in yet.</summary>
    public bool HasSignedIn { get; set; } = true;
    public string? Lrn { get; set; }
    public string? StudentID { get; set; }
    public bool HasLrn { get; set; }
    public int? ProgramId { get; set; }
    public string? ProgramCode { get; set; }
    public string? ProgramName { get; set; }
    public int? YearLevel { get; set; }
    public Guid? CurriculumId { get; set; }
    public string? CurriculumName { get; set; }
    public int? StudentType { get; set; }
    public int? StudentStatus { get; set; }
    public string? Status { get; set; }

    /// <summary>
    /// "Studying", "Graduated" or "Left", derived from <c>GraduatedOn</c> and <c>LeftOn</c> --
    /// NOT from <c>StudentStatus</c>, which is an untyped int with no written vocabulary.
    /// Sent because a list narrowed to graduates is otherwise indistinguishable from one that
    /// is not, and a filtered list that looks like the whole list is the mistake worth avoiding.
    /// </summary>
    public string Standing { get; set; } = StudentStandings.Studying;

    /// <summary>
    /// The day they graduated, when they have. The Students page reads it to show the
    /// "Graduated" chip and to offer that date when the mark is corrected; without it a graduate
    /// opened as "Still studying" and marking again offered today's date.
    /// </summary>
    public DateOnly? GraduatedOn { get; set; }
}
