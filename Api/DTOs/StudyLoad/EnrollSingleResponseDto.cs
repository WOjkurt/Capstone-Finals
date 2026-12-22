namespace Api.DTOs.StudyLoad;

public class EnrollSingleResponseDto
{
    public bool Success { get; set; }
    public Guid? StudyLoadId { get; set; }
    public List<string> Warnings { get; set; } = new();

    /// <summary>The same findings as <see cref="Warnings"/>, with their codes, so a screen can tell what it is approving.</summary>
    public List<EnrollmentValidationFinding> Findings { get; set; } = new();
}
