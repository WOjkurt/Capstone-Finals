using Api.Common;
using Api.Data;
using Microsoft.EntityFrameworkCore;

namespace Api.Services;

public interface ITermYearLevelService
{
    /// <summary>
    /// Which year level a student was in, for every term they have an enrollment in.
    /// Terms with nothing to go on are left out rather than guessed at.
    /// </summary>
    Task<Dictionary<Guid, int>> GetByTermAsync(Guid studentId);
}

/// <summary>
/// Answers "what year was I in that term?" for one student, for every term at once.
///
/// <para>
/// One place computes this, and both student screens read it, because My Schedule and My Grades
/// show the same terms in the same dropdown. Two derivations would eventually disagree, and a
/// term that reads "2nd Year" on one screen and "3rd Year" on the other is worse than no year
/// level at all.
/// </para>
/// <para>
/// It reads enrollments rather than marks deliberately. A student's current term normally has no
/// marks in it yet -- that is the whole point of it being current -- so anything derived from
/// grades cannot label the one term they are actually in, which is the term My Schedule opens on.
/// </para>
/// </summary>
public class TermYearLevelService : ITermYearLevelService
{
    private readonly AppDbContext _context;

    public TermYearLevelService(AppDbContext context)
    {
        _context = context;
    }

    public async Task<Dictionary<Guid, int>> GetByTermAsync(Guid studentId)
    {
        var rows = await _context.StudyLoads
            .AsNoTracking()
            .Where(sl => sl.UserID == studentId && sl.Class != null)
            .Select(sl => new
            {
                TermId = sl.Class!.TermID,
                Stamped = sl.YearLevel,
                SubjectYear = sl.Class!.Subject != null ? sl.Class.Subject.YearLevel : (int?)null,
                Units = sl.Class!.Subject != null
                    ? sl.Class.Subject.LecUnits + sl.Class.Subject.LabUnits
                    : 0m,
            })
            .ToListAsync();

        var result = new Dictionary<Guid, int>();

        foreach (var group in rows.GroupBy(r => r.TermId))
        {
            // What was recorded beats what can be inferred. Taking the lowest of several stamped
            // values rather than the first keeps the answer stable: a term's loads are saved in
            // one batch and carry one value, so a disagreement means something was edited later,
            // and the earliest year a student could have been in is the safer of two readings.
            var stamped = group.Where(r => r.Stamped is int and > 0).Select(r => r.Stamped!.Value).ToList();
            if (stamped.Count > 0)
            {
                result[group.Key] = stamped.Min();
                continue;
            }

            var derived = TermYearLevel.FromSubjects(group.Select(r => (r.SubjectYear, r.Units)));
            if (derived is int d) result[group.Key] = d;
        }

        return result;
    }
}
