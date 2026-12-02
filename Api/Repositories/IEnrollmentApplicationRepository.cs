using Api.Domain.Enrollment;
using Api.DTOs.Enrollment;

namespace Api.Repositories;

public interface IEnrollmentApplicationRepository
{
    Task<EnrollmentApplication?> GetByIdAsync(Guid applicationId);
    Task<List<EnrollmentApplication>> GetAllAsync();
    Task<List<EnrollmentApplication>> GetByStatusAsync(int status);

    /// <summary>The Enrollment list as the Registrar narrowed it.</summary>
    Task<List<EnrollmentApplication>> GetFilteredAsync(EnrollmentListFilterDto filter);

    /// <summary>
    /// Of these students, the ones Accounting is holding for an unpaid balance. One query for
    /// the whole page: the list already costs three queries per row, and asking per row again
    /// would make a 45-row page noticeably slower for no reason.
    /// </summary>
    Task<HashSet<Guid>> GetStudentsWithUnpaidBalanceAsync(IReadOnlyCollection<Guid> studentIds);
    Task AddAsync(EnrollmentApplication application);
    Task UpdateAsync(EnrollmentApplication application);
    Task DeleteAsync(Guid applicationId);
}
