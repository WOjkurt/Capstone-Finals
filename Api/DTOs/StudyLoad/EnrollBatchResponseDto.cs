namespace Api.DTOs.StudyLoad;

public class EnrollBatchResponseDto
{
    public Guid ClassId { get; set; }
    public bool Enrolled { get; set; }
    public Guid? StudyLoadId { get; set; }
    public List<string> Reasons { get; set; } = new();

    /// <summary>Why it was refused, with codes: a screen offers Force only for findings that can be forced.</summary>
    public List<EnrollmentValidationFinding> Findings { get; set; } = new();
}
