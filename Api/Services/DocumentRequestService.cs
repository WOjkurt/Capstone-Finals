using Api.Auth;
using Api.Domain.Enrollment;
using Api.DTOs.Documents;
using Microsoft.EntityFrameworkCore;

namespace Api.Services;

public interface IDocumentRequestService
{
    /// <summary>Everything ever asked for about one student, newest first.</summary>
    Task<List<DocumentRequestDto>> GetByStudentAsync(Guid studentId);

    /// <summary>
    /// The office-wide list. <paramref name="outstandingOnly"/> is the queue of things promised
    /// and not yet handed over, which is the view the counter actually works from.
    /// </summary>
    Task<List<DocumentRequestDto>> GetAllAsync(bool outstandingOnly, string? kind, int limit);

    Task<DocumentRequestDto> RecordAsync(Guid studentId, RecordDocumentRequestDto dto, Guid actorId);

    /// <summary>Marks an outstanding request as handed over.</summary>
    Task<DocumentRequestDto> ReleaseAsync(Guid requestId, ReleaseDocumentRequestDto dto, Guid actorId);

    /// <summary>
    /// The app reporting that it just produced a document. Settles the oldest outstanding request
    /// for that document if there is one, and otherwise records a release that nobody asked for
    /// in advance -- which is the common case, since most printing happens at the counter.
    /// </summary>
    Task<DocumentRequestDto> RecordPrintedAsync(Guid studentId, string documentKind, string? purpose, string? releaseNote, Guid actorId);
}

/// <summary>
/// The log of documents the office was asked for and handed out.
///
/// <para>
/// The documents themselves are built in the browser, so the server never sees one. That means
/// a release can only ever be something the app reports, not something the API can observe --
/// and it is why this is a log the office keeps rather than an audit trail the system enforces.
/// Worth being honest about: a document downloaded and never recorded leaves no row here.
/// </para>
/// </summary>
public class DocumentRequestService : IDocumentRequestService
{
    private readonly AppDbContext _context;

    /// <summary>A cap, so the office-wide list cannot ask for the whole table by accident.</summary>
    public const int MaxLimit = 500;

    public DocumentRequestService(AppDbContext context)
    {
        _context = context;
    }

    public async Task<List<DocumentRequestDto>> GetByStudentAsync(Guid studentId)
    {
        var rows = await _context.DocumentRequests.AsNoTracking()
            .Where(d => d.StudentUserID == studentId)
            .OrderByDescending(d => d.RecordedAt)
            .ToListAsync();
        return await ToDtosAsync(rows);
    }

    public async Task<List<DocumentRequestDto>> GetAllAsync(bool outstandingOnly, string? kind, int limit)
    {
        var query = _context.DocumentRequests.AsNoTracking().AsQueryable();
        if (outstandingOnly) query = query.Where(d => d.ReleasedAt == null);
        if (DocumentKinds.IsKnown(kind)) query = query.Where(d => d.DocumentKind == kind);

        // Outstanding first when showing everything, so the queue is not buried under history.
        var rows = await query
            .OrderBy(d => d.ReleasedAt != null)
            .ThenByDescending(d => d.RecordedAt)
            .Take(Math.Clamp(limit, 1, MaxLimit))
            .ToListAsync();
        return await ToDtosAsync(rows);
    }

    public async Task<DocumentRequestDto> RecordAsync(Guid studentId, RecordDocumentRequestDto dto, Guid actorId)
    {
        bool isStudent = await _context.Users.AnyAsync(u => u.UserID == studentId && u.Role == RoleUtils.Student);
        if (!isStudent) throw new KeyNotFoundException("Student not found.");

        var now = DateTime.UtcNow;
        var row = new DocumentRequest
        {
            RequestID = Guid.NewGuid(),
            StudentUserID = studentId,
            DocumentKind = dto.DocumentKind,
            RequestedBy = Clean(dto.RequestedBy, 120),
            Purpose = Clean(dto.Purpose, 300),
            Copies = dto.Copies,
            Note = Clean(dto.Note, 500),
            RecordedByUserID = actorId,
            RecordedAt = now,
        };
        if (dto.ReleaseNow)
        {
            row.ReleasedAt = now;
            row.ReleasedByUserID = actorId;
            row.ReleaseNote = Clean(dto.ReleaseNote, 200);
        }
        _context.DocumentRequests.Add(row);
        await _context.SaveChangesAsync();
        return (await ToDtosAsync(new List<DocumentRequest> { row })).Single();
    }

    public async Task<DocumentRequestDto> ReleaseAsync(Guid requestId, ReleaseDocumentRequestDto dto, Guid actorId)
    {
        var row = await _context.DocumentRequests.FirstOrDefaultAsync(d => d.RequestID == requestId)
            ?? throw new KeyNotFoundException("That document request is not on file.");

        // Not re-releasable: the first handover is the one the office is asked to account for, and
        // overwriting it would quietly lose both the date and who did it. A second copy is a
        // second request, which is also the honest record of what happened.
        if (row.IsReleased)
        {
            throw new InvalidOperationException(
                $"This was already released on {row.ReleasedAt:MMMM d, yyyy}. Record a new request for another copy.");
        }

        row.ReleasedAt = DateTime.UtcNow;
        row.ReleasedByUserID = actorId;
        row.ReleaseNote = Clean(dto.Note, 200);
        await _context.SaveChangesAsync();
        return (await ToDtosAsync(new List<DocumentRequest> { row })).Single();
    }

    public async Task<DocumentRequestDto> RecordPrintedAsync(
        Guid studentId, string documentKind, string? purpose, string? releaseNote, Guid actorId)
    {
        if (!DocumentKinds.IsKnown(documentKind))
        {
            throw new InvalidOperationException("That is not a document this office issues.");
        }

        // Settle what was already promised rather than filing a second row beside it. Without
        // this, recording a request on Monday and printing it on Thursday would leave the Monday
        // request outstanding for ever, and the counter's queue would fill with things long since
        // handed over -- which is the fastest way to make a queue nobody trusts.
        var waiting = await _context.DocumentRequests
            .Where(d => d.StudentUserID == studentId && d.DocumentKind == documentKind && d.ReleasedAt == null)
            .OrderBy(d => d.RecordedAt)
            .FirstOrDefaultAsync();
        if (waiting != null)
        {
            waiting.ReleasedAt = DateTime.UtcNow;
            waiting.ReleasedByUserID = actorId;
            waiting.ReleaseNote = Clean(releaseNote, 200);
            await _context.SaveChangesAsync();
            return (await ToDtosAsync(new List<DocumentRequest> { waiting })).Single();
        }

        return await RecordAsync(studentId, new RecordDocumentRequestDto
        {
            DocumentKind = documentKind,
            Purpose = purpose,
            Copies = 1,
            ReleaseNow = true,
            ReleaseNote = releaseNote,
        }, actorId);
    }

    private static string? Clean(string? text, int max)
    {
        if (string.IsNullOrWhiteSpace(text)) return null;
        var trimmed = text.Trim();
        return trimmed.Length <= max ? trimmed : trimmed[..max];
    }

    private async Task<List<DocumentRequestDto>> ToDtosAsync(List<DocumentRequest> rows)
    {
        var staffIds = rows.SelectMany(r => new[] { (Guid?)r.RecordedByUserID, r.ReleasedByUserID });
        var studentIds = rows.Select(r => (Guid?)r.StudentUserID);
        var people = await PeopleAsync(staffIds.Concat(studentIds));

        return rows.Select(r => new DocumentRequestDto
        {
            RequestId = r.RequestID,
            StudentUserId = r.StudentUserID,
            StudentName = people.GetValueOrDefault(r.StudentUserID)?.Name,
            StudentNumber = people.GetValueOrDefault(r.StudentUserID)?.StudentId,
            DocumentKind = r.DocumentKind,
            DocumentLabel = DocumentKinds.Label(r.DocumentKind),
            RequestedBy = r.RequestedBy,
            Purpose = r.Purpose,
            Copies = r.Copies,
            Note = r.Note,
            RecordedAt = r.RecordedAt,
            RecordedByName = people.GetValueOrDefault(r.RecordedByUserID)?.Name,
            ReleasedAt = r.ReleasedAt,
            ReleasedByName = r.ReleasedByUserID is { } rel ? people.GetValueOrDefault(rel)?.Name : null,
            ReleaseNote = r.ReleaseNote,
            IsReleased = r.IsReleased,
        }).ToList();
    }

    private sealed record Person(string Name, string? StudentId);

    private async Task<Dictionary<Guid, Person>> PeopleAsync(IEnumerable<Guid?> ids)
    {
        var wanted = ids.Where(i => i.HasValue).Select(i => i!.Value).Distinct().ToList();
        if (wanted.Count == 0) return new();
        return await _context.UserDetails.AsNoTracking()
            .Where(d => wanted.Contains(d.UserID))
            .ToDictionaryAsync(d => d.UserID, d => new Person($"{d.Firstname} {d.Lastname}".Trim(), d.StudentID));
    }
}
