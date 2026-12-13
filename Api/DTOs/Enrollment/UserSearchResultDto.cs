namespace Api.DTOs.Enrollment;

public class UserSearchResultDto
{
    public Guid UserID { get; set; }
    public string Firstname { get; set; } = string.Empty;
    public string Lastname { get; set; } = string.Empty;
    public string Email { get; set; } = string.Empty;

    /// <summary>The school's student number, e.g. 25060208; null until one is assigned.</summary>
    public string? StudentID { get; set; }
    public int? ProgramID { get; set; }
    public string? ProgramCode { get; set; }
    public int? YearLevel { get; set; }
    public int? StudentStatus { get; set; }

    /// <summary>The day the Registrar marked them graduated; null while they are still studying.</summary>
    public DateOnly? GraduatedOn { get; set; }
    public int Role { get; set; }
    public string RoleName { get; set; } = string.Empty;
}
