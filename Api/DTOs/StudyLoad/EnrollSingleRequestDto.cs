namespace Api.DTOs.StudyLoad;

public class EnrollSingleRequestDto
{
    public Guid UserId { get; set; }
    public Guid ClassId { get; set; }
    public bool Force { get; set; } = false;
    public string? ForceReason { get; set; }
    public bool AsPending { get; set; } = false;

    /// <summary>
    /// With <see cref="Force"/>: the finding codes the person was shown and is approving. Anything
    /// else the server finds is not forced; it is sent back to be shown first. Left out, Force
    /// approves every forceable finding (older callers).
    /// </summary>
    public List<string>? AcknowledgedCodes { get; set; }

    /// <summary>Why a subject is added after the student is already enrolled for the term. Required in that case.</summary>
    [System.ComponentModel.DataAnnotations.MaxLength(500)]
    public string? ChangeReason { get; set; }
}
