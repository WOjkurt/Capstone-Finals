using Api.Domain.Enrollment;
using Api.DTOs.Enrollment;
using Microsoft.EntityFrameworkCore;

namespace Api.Repositories;

public class EnrollmentApplicationRepository : IEnrollmentApplicationRepository
{
    private readonly AppDbContext _context;

    public EnrollmentApplicationRepository(AppDbContext context)
    {
        _context = context;
    }

    public async Task<EnrollmentApplication?> GetByIdAsync(Guid applicationId)
    {
        return await _context.EnrollmentApplications
            .Include(ea => ea.Response)
            .Include(ea => ea.Program)
            .Include(ea => ea.Term)
            .Include(ea => ea.ReviewedByUser)
            .Include(ea => ea.StudentUser)
            .Include(ea => ea.CreatedByUser)
            .FirstOrDefaultAsync(ea => ea.ApplicationID == applicationId);
    }

    public async Task<List<EnrollmentApplication>> GetAllAsync()
    {
        return await _context.EnrollmentApplications
            .Include(ea => ea.Response)
            .Include(ea => ea.Program)
            .Include(ea => ea.Term)
            .Include(ea => ea.ReviewedByUser)
            .Include(ea => ea.StudentUser)
            .Include(ea => ea.CreatedByUser)
            .ToListAsync();
    }

    public async Task<List<EnrollmentApplication>> GetByStatusAsync(int status)
    {
        return await _context.EnrollmentApplications
            .Include(ea => ea.Response)
            .Include(ea => ea.Program)
            .Include(ea => ea.Term)
            .Include(ea => ea.ReviewedByUser)
            .Include(ea => ea.StudentUser)
            .Include(ea => ea.CreatedByUser)
            .Where(ea => ea.Status == status)
            .ToListAsync();
    }

    public async Task<List<EnrollmentApplication>> GetFilteredAsync(EnrollmentListFilterDto filter)
    {
        var query = _context.EnrollmentApplications
            .Include(ea => ea.Response)
            .Include(ea => ea.Program)
            .Include(ea => ea.Term)
            .Include(ea => ea.ReviewedByUser)
            .Include(ea => ea.StudentUser)
            .Include(ea => ea.CreatedByUser)
            .AsQueryable();

        if (filter.Status.HasValue) query = query.Where(ea => ea.Status == filter.Status.Value);
        if (filter.TermID.HasValue) query = query.Where(ea => ea.TermID == filter.TermID.Value);
        if (filter.ProgramID.HasValue) query = query.Where(ea => ea.ProgramID == filter.ProgramID.Value);
        if (filter.IsReturning.HasValue) query = query.Where(ea => ea.IsReturning == filter.IsReturning.Value);

        // One student's history. Guid.Empty is not a student, and rows with no account attached
        // must never fall into somebody's history, so an empty id matches nothing rather than
        // everything.
        if (filter.StudentUserID.HasValue)
        {
            var studentId = filter.StudentUserID.Value;
            if (studentId == Guid.Empty) return new List<EnrollmentApplication>();
            query = query.Where(ea => ea.StudentUserID == studentId);
        }

        if (!string.IsNullOrWhiteSpace(filter.SchoolYear))
        {
            var year = filter.SchoolYear.Trim();
            query = query.Where(ea => ea.Term != null && ea.Term.SchoolYear == year);
        }

        if (filter.Semester.HasValue)
        {
            query = query.Where(ea => ea.Term != null && ea.Term.Semester == filter.Semester.Value);
        }

        if (filter.ConfirmedFrom.HasValue)
        {
            var from = filter.ConfirmedFrom.Value.Date;
            query = query.Where(ea => ea.ConfirmedAt != null && ea.ConfirmedAt >= from);
        }

        if (filter.ConfirmedTo.HasValue)
        {
            // She picks a day, not a moment: "to the 28th" has to include everything that
            // happened on the 28th, so the bound is the start of the next day.
            var toExclusive = filter.ConfirmedTo.Value.Date.AddDays(1);
            query = query.Where(ea => ea.ConfirmedAt != null && ea.ConfirmedAt < toExclusive);
        }

        // Year level and the name live on the form, which is one row per application.
        if (filter.YearLevel.HasValue)
        {
            var year = filter.YearLevel.Value;
            query = query.Where(ea => _context.EnrollmentForms
                .Any(f => f.ApplicationID == ea.ApplicationID && f.YearLevel == year));
        }

        if (!string.IsNullOrWhiteSpace(filter.Search))
        {
            var term = filter.Search.Trim().ToLower();
            query = query.Where(ea => _context.EnrollmentForms.Any(f =>
                f.ApplicationID == ea.ApplicationID &&
                (f.FirstName.ToLower().Contains(term) || f.LastName.ToLower().Contains(term))));
        }

        if (filter.HasUnpaidBalance.HasValue)
        {
            // An open hold is one that was never removed. A row with no student attached has no
            // hold and therefore is not held -- a new applicant has no account for Accounting to
            // hold in the first place.
            if (filter.HasUnpaidBalance.Value)
            {
                query = query.Where(ea => ea.StudentUserID != null && _context.EnrollmentHolds.Any(h =>
                    h.UserID == ea.StudentUserID && h.Reason == EnrollmentHoldReasons.UnpaidBalance &&
                    h.RemovedAt == null));
            }
            else
            {
                query = query.Where(ea => ea.StudentUserID == null || !_context.EnrollmentHolds.Any(h =>
                    h.UserID == ea.StudentUserID && h.Reason == EnrollmentHoldReasons.UnpaidBalance &&
                    h.RemovedAt == null));
            }
        }

        // Newest first: the office works from today backwards, and a confirmed record is sorted
        // by the day it was confirmed rather than the day the form arrived.
        return await query
            .OrderByDescending(ea => ea.ConfirmedAt ?? ea.CreatedAt)
            .ToListAsync();
    }

    public async Task<HashSet<Guid>> GetStudentsWithUnpaidBalanceAsync(IReadOnlyCollection<Guid> studentIds)
    {
        if (studentIds.Count == 0) return new HashSet<Guid>();

        var held = await _context.EnrollmentHolds.AsNoTracking()
            .Where(h => studentIds.Contains(h.UserID) &&
                        h.Reason == EnrollmentHoldReasons.UnpaidBalance &&
                        h.RemovedAt == null)
            .Select(h => h.UserID)
            .Distinct()
            .ToListAsync();

        return held.ToHashSet();
    }

    public async Task AddAsync(EnrollmentApplication application)
    {
        await _context.EnrollmentApplications.AddAsync(application);
        await _context.SaveChangesAsync();
    }

    public async Task UpdateAsync(EnrollmentApplication application)
    {
        _context.EnrollmentApplications.Update(application);
        await _context.SaveChangesAsync();
    }

    public async Task DeleteAsync(Guid applicationId)
    {
        var application = await _context.EnrollmentApplications.FindAsync(applicationId);
        if (application != null)
        {
            _context.EnrollmentApplications.Remove(application);
            await _context.SaveChangesAsync();
        }
    }
}
