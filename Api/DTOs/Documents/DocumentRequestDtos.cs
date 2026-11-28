using System.ComponentModel.DataAnnotations;
using Api.Domain.Enrollment;

namespace Api.DTOs.Documents;

public class DocumentRequestDto
{
    public Guid RequestId { get; set; }
    public Guid StudentUserId { get; set; }

    /// <summary>Who the document is about, for the office-wide list where the student varies per row.</summary>
    public string? StudentName { get; set; }
    public string? StudentNumber { get; set; }

    public required string DocumentKind { get; set; }
    public required string DocumentLabel { get; set; }
    public string? RequestedBy { get; set; }
    public string? Purpose { get; set; }
    public int Copies { get; set; }
    public string? Note { get; set; }

    public DateTime RecordedAt { get; set; }
    public string? RecordedByName { get; set; }

    public DateTime? ReleasedAt { get; set; }
    public string? ReleasedByName { get; set; }
    public string? ReleaseNote { get; set; }
    public bool IsReleased { get; set; }
}

public class RecordDocumentRequestDto : IValidatableObject
{
    /// <summary>One of <see cref="DocumentKinds"/>.</summary>
    [Required]
    public required string DocumentKind { get; set; }

    [StringLength(120)]
    public string? RequestedBy { get; set; }

    [StringLength(300)]
    public string? Purpose { get; set; }

    public int Copies { get; set; } = 1;

    [StringLength(500)]
    public string? Note { get; set; }

    /// <summary>
    /// True when the office is printing the document there and then, which is the common case at
    /// the counter: the request and the release are the same moment, and asking the clerk to
    /// record the same thing twice is how a log stops being kept.
    /// </summary>
    public bool ReleaseNow { get; set; }

    [StringLength(200)]
    public string? ReleaseNote { get; set; }

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        if (!DocumentKinds.IsKnown(DocumentKind))
        {
            yield return new ValidationResult("That is not a document this office issues.", [nameof(DocumentKind)]);
        }
        if (Copies is < 1 or > 20)
        {
            yield return new ValidationResult("Copies must be between 1 and 20.", [nameof(Copies)]);
        }
    }
}

public class ReleaseDocumentRequestDto
{
    /// <summary>For example "Printed, 2 copies, picked up by the mother".</summary>
    [StringLength(200)]
    public string? Note { get; set; }
}

/// <summary>What the app says after it has built a document in the browser.</summary>
public class RecordPrintedDto
{
    [Required]
    public required string DocumentKind { get; set; }

    [StringLength(300)]
    public string? Purpose { get; set; }

    [StringLength(200)]
    public string? ReleaseNote { get; set; }
}
