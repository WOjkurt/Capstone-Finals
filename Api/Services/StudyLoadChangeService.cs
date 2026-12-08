using Api.Domain.Enrollment;
using Api.DTOs.StudyLoad;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace Api.Services;

public interface IStudyLoadChangeService
{
    /// <summary>True when the student already has an Enrolled subject in the term, so a new subject is an "add".</summary>
    Task<bool> IsEnrolledInTermAsync(Guid userId, Guid termId);
    Task<Guid?> TermOfClassAsync(Guid classId);
    Task<int?> StatusOfAsync(Guid studyLoadId);
    Task RecordAsync(Guid studyLoadId, string kind, string? reason, Guid? changedBy);
    /// <summary>Records an "Added" change only for a load created at or after [since] (not one that already existed).</summary>
    Task RecordAddedIfNewAsync(Guid studyLoadId, DateTime since, string? reason, Guid? changedBy);
    /// <summary>When the student's newest Enrolled subject of the term was created; null if none.</summary>
    Task<DateTime?> NewestEnrolledAtAsync(Guid userId, Guid termId);
    /// <summary>
    /// Records "Added" for just-finalized loads created well after [newestEnrolledAt]: subjects the College Head
    /// added to an already enrolled student. Subjects saved together and finalized in parts are not adds.
    /// </summary>
    Task RecordLateAddsAsync(IEnumerable<Guid> finalizedLoadIds, DateTime newestEnrolledAt, Guid? changedBy);
    Task<List<StudyLoadChangeDto>> GetAsync(Guid userId, Guid termId);

    /// <summary>Open drop/withdraw advice for the student's term.</summary>
    Task<List<StudyLoadChangeDto>> GetAdviceAsync(Guid userId, Guid termId);

    /// <summary>
    /// Advises that an Enrolled subject be dropped ([status] 2) or withdrawn (3). Replaces any
    /// advice already on that subject. Returns a label for the activity log.
    /// </summary>
    Task<(Guid StudentId, Guid TermId, string Label)> AdviseAsync(Guid studyLoadId, int status, string reason, Guid? by);

    /// <summary>Removes one piece of advice (dismissed). Returns what it was, or null if it was gone.</summary>
    Task<(Guid StudentId, Guid TermId, string Label)?> DismissAdviceAsync(Guid changeId);

    /// <summary>Removes all advice on a subject: called once its status changes, which settles it.</summary>
    Task ClearAdviceAsync(Guid studyLoadId);
}

/// <summary>Adds and drops after enrollment, for the Adding/Dropping form.</summary>
public class StudyLoadChangeService : IStudyLoadChangeService
{
    private readonly AppDbContext _context;

    public StudyLoadChangeService(AppDbContext context)
    {
        _context = context;
    }

    public Task<bool> IsEnrolledInTermAsync(Guid userId, Guid termId) =>
        _context.StudyLoads.AnyAsync(sl => sl.UserID == userId && sl.LoadStatus == StudyLoadStatus.Enrolled &&
                                           sl.Class != null && sl.Class.TermID == termId);

    public async Task<Guid?> TermOfClassAsync(Guid classId) =>
        await _context.Classes.Where(c => c.ClassID == classId).Select(c => (Guid?)c.TermID).FirstOrDefaultAsync();

    public async Task<DateTime?> NewestEnrolledAtAsync(Guid userId, Guid termId) =>
        await _context.StudyLoads
            .Where(sl => sl.UserID == userId && sl.LoadStatus == StudyLoadStatus.Enrolled && sl.Class != null && sl.Class.TermID == termId)
            .MaxAsync(sl => (DateTime?)sl.CreatedAt);

    public async Task RecordLateAddsAsync(IEnumerable<Guid> finalizedLoadIds, DateTime newestEnrolledAt, Guid? changedBy)
    {
        var ids = finalizedLoadIds.ToList();
        var cutoff = newestEnrolledAt.AddMinutes(1);
        var late = await _context.StudyLoads.AsNoTracking()
            .Where(sl => ids.Contains(sl.StudyLoadID) && sl.CreatedAt > cutoff)
            .Select(sl => sl.StudyLoadID)
            .ToListAsync();
        foreach (var id in late)
        {
            await RecordAsync(id, StudyLoadChangeKinds.Added, "Pending subject finalized after enrollment", changedBy);
        }
    }

    public async Task<int?> StatusOfAsync(Guid studyLoadId) =>
        await _context.StudyLoads.Where(sl => sl.StudyLoadID == studyLoadId).Select(sl => (int?)sl.LoadStatus).FirstOrDefaultAsync();

    public async Task RecordAddedIfNewAsync(Guid studyLoadId, DateTime since, string? reason, Guid? changedBy)
    {
        var isNew = await _context.StudyLoads.AnyAsync(sl => sl.StudyLoadID == studyLoadId &&
                                                            sl.LoadStatus == StudyLoadStatus.Enrolled && sl.CreatedAt >= since);
        if (isNew) await RecordAsync(studyLoadId, StudyLoadChangeKinds.Added, reason, changedBy);
    }

    public async Task RecordAsync(Guid studyLoadId, string kind, string? reason, Guid? changedBy)
    {
        var load = await _context.StudyLoads.AsNoTracking()
            .Where(sl => sl.StudyLoadID == studyLoadId && sl.Class != null)
            .Select(sl => new { sl.UserID, sl.Class!.TermID })
            .FirstOrDefaultAsync();
        if (load == null) return;
        _context.StudyLoadChanges.Add(new StudyLoadChange
        {
            ChangeID = Guid.NewGuid(),
            StudyLoadID = studyLoadId,
            UserID = load.UserID,
            TermID = load.TermID,
            Kind = kind,
            Reason = string.IsNullOrWhiteSpace(reason) ? null : reason.Trim(),
            ChangedByUserID = changedBy,
            ChangedAt = DateTime.UtcNow
        });
        await _context.SaveChangesAsync();
    }

    public Task<List<StudyLoadChangeDto>> GetAsync(Guid userId, Guid termId) =>
        ReadAsync(userId, termId, advice: false);

    public Task<List<StudyLoadChangeDto>> GetAdviceAsync(Guid userId, Guid termId) =>
        ReadAsync(userId, termId, advice: true);

    public async Task<(Guid StudentId, Guid TermId, string Label)> AdviseAsync(Guid studyLoadId, int status, string reason, Guid? by)
    {
        if (status != StudyLoadStatus.Dropped && status != StudyLoadStatus.Withdrawn)
            throw new ArgumentException("Advice is either to drop or to withdraw the subject.");
        if (string.IsNullOrWhiteSpace(reason))
            throw new ArgumentException("Give a reason for the advice.");

        var load = await _context.StudyLoads.AsNoTracking()
            .Where(sl => sl.StudyLoadID == studyLoadId)
            .Select(sl => new { sl.UserID, sl.LoadStatus, TermID = (Guid?)sl.Class!.TermID, Code = sl.Class.Subject!.SubjectCode })
            .FirstOrDefaultAsync()
            ?? throw new KeyNotFoundException("That subject is not on the student's study load.");
        if (load.LoadStatus != StudyLoadStatus.Enrolled || load.TermID == null)
            throw new InvalidOperationException(
                "Only an enrolled subject can be dropped or withdrawn. A pending one is changed in the study load builder.");

        await ClearAdviceAsync(studyLoadId);
        var kind = status == StudyLoadStatus.Dropped ? StudyLoadChangeKinds.DropAdvised : StudyLoadChangeKinds.WithdrawAdvised;
        _context.StudyLoadChanges.Add(new StudyLoadChange
        {
            ChangeID = Guid.NewGuid(),
            StudyLoadID = studyLoadId,
            UserID = load.UserID,
            TermID = load.TermID.Value,
            Kind = kind,
            Reason = reason.Trim(),
            ChangedByUserID = by,
            ChangedAt = DateTime.UtcNow
        });
        await _context.SaveChangesAsync();
        return (load.UserID, load.TermID.Value, $"{kind}: {load.Code} ({reason.Trim()})");
    }

    public async Task<(Guid StudentId, Guid TermId, string Label)?> DismissAdviceAsync(Guid changeId)
    {
        var row = await _context.StudyLoadChanges
            .Include(c => c.StudyLoad).ThenInclude(sl => sl!.Class).ThenInclude(c => c!.Subject)
            .FirstOrDefaultAsync(c => c.ChangeID == changeId);
        if (row == null || !StudyLoadChangeKinds.IsAdvice(row.Kind)) return null;
        _context.StudyLoadChanges.Remove(row);
        await _context.SaveChangesAsync();
        return (row.UserID, row.TermID, $"Dismissed \"{row.Kind}\": {row.StudyLoad?.Class?.Subject?.SubjectCode}");
    }

    public async Task ClearAdviceAsync(Guid studyLoadId)
    {
        var rows = await _context.StudyLoadChanges
            .Where(c => c.StudyLoadID == studyLoadId &&
                        (c.Kind == StudyLoadChangeKinds.DropAdvised || c.Kind == StudyLoadChangeKinds.WithdrawAdvised))
            .ToListAsync();
        if (rows.Count == 0) return;
        _context.StudyLoadChanges.RemoveRange(rows);
        await _context.SaveChangesAsync();
    }

    private async Task<List<StudyLoadChangeDto>> ReadAsync(Guid userId, Guid termId, bool advice)
    {
        var adviceKinds = new[] { StudyLoadChangeKinds.DropAdvised, StudyLoadChangeKinds.WithdrawAdvised };
        var scoped = _context.StudyLoadChanges.AsNoTracking()
            .Where(c => c.UserID == userId && c.TermID == termId);
        scoped = advice
            ? scoped.Where(c => adviceKinds.Contains(c.Kind))
            : scoped.Where(c => !adviceKinds.Contains(c.Kind));
        var rows = await scoped
            .Select(c => new
            {
                c.ChangeID,
                c.StudyLoadID,
                c.Kind,
                c.Reason,
                c.ChangedByUserID,
                c.ChangedAt,
                Code = c.StudyLoad!.Class!.Subject!.SubjectCode,
                Title = c.StudyLoad.Class.Subject.SubjectTitle,
                c.StudyLoad.Class.ClassName,
                Units = c.StudyLoad.Class.Subject.LecUnits + c.StudyLoad.Class.Subject.LabUnits
            })
            .ToListAsync();
        var staffIds = rows.Where(r => r.ChangedByUserID.HasValue).Select(r => r.ChangedByUserID!.Value).Distinct().ToList();
        var names = await _context.UserDetails.AsNoTracking()
            .Where(u => staffIds.Contains(u.UserID))
            .ToDictionaryAsync(u => u.UserID, u => $"{u.Firstname} {u.Lastname}".Trim());
        return rows
            .OrderBy(r => r.ChangedAt)
            .Select(r => new StudyLoadChangeDto
            {
                ChangeId = r.ChangeID,
                StudyLoadId = r.StudyLoadID,
                Kind = r.Kind,
                SubjectCode = r.Code,
                SubjectTitle = r.Title,
                ClassName = r.ClassName,
                Units = r.Units,
                Reason = r.Reason,
                ChangedBy = r.ChangedByUserID.HasValue ? names.GetValueOrDefault(r.ChangedByUserID.Value) : null,
                ChangedAt = r.ChangedAt
            })
            .ToList();
    }
}

public static class StudyLoadChangeControllerExtensions
{
    /// <summary>The change recorder, or null when the controller is built without services (unit tests).</summary>
    public static IStudyLoadChangeService? LoadChanges(this ControllerBase controller) =>
        controller.HttpContext?.RequestServices?.GetService(typeof(IStudyLoadChangeService)) as IStudyLoadChangeService;
}
