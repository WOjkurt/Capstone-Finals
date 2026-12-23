using Api.Auth;
using Api.Common;
using Api.Domain.Enrollment;
using Api.DTOs.Payments;
using Microsoft.EntityFrameworkCore;

namespace Api.Services;

public interface IPaymentStatusService
{
    /// <summary>Every term Accounting has recorded for a student, newest term first.</summary>
    Task<List<PaymentStatusDto>> GetByStudentAsync(Guid studentId);

    /// <summary>
    /// What the student themselves is shown, newest term first: status only, no note, no clerk.
    /// </summary>
    Task<List<StudentPaymentStatusDto>> GetOwnAsync(Guid studentId);

    /// <summary>Records a term's status, or corrects the one already there.</summary>
    Task<PaymentStatusDto> SaveAsync(Guid studentId, SavePaymentStatusDto dto, Guid actorId);

    /// <summary>
    /// Every student and what they have settled for one term, for the office's own report.
    /// Students with nothing recorded are included with a null status.
    /// </summary>
    Task<List<TermPaymentRowDto>> GetByTermAsync(Guid termId, int? programId, int? yearLevel);

    /// <summary>
    /// The students enrolling for one term and whether their enrollment fee is ticked: the
    /// Accounting Office's "New enrollees" list.
    /// </summary>
    Task<TermEnrolleesDto> GetEnrolleesAsync(Guid termId);

    /// <summary>
    /// Ticks or unticks the enrollment fee of a new applicant who has no account yet. Returns the
    /// applicant's name, for the activity log.
    /// </summary>
    Task<string> SaveApplicationFeeAsync(Guid applicationId, bool paid, Guid actorId);
}

/// <summary>
/// What Accounting has settled, per student per term. Status only -- no amount is stored.
///
/// <para>
/// Saving here never touches an <see cref="EnrollmentHold"/>. Marking a student paid in full and
/// lifting their hold are two deliberate actions: a hold may stand for something other than this
/// term's balance, and a student should not be released into enrollment by a side effect of a
/// clerk ticking a box.
/// </para>
/// </summary>
public class PaymentStatusService : IPaymentStatusService
{
    private readonly AppDbContext _context;

    public PaymentStatusService(AppDbContext context)
    {
        _context = context;
    }

    public async Task<List<PaymentStatusDto>> GetByStudentAsync(Guid studentId)
    {
        var rows = await _context.PaymentStatuses.AsNoTracking()
            .Include(p => p.Term)
            .Where(p => p.UserID == studentId)
            .ToListAsync();

        var names = await NamesAsync(rows.Select(p => p.RecordedByUserID));

        return rows
            .OrderByDescending(p => p.Term == null ? "" : p.Term.SchoolYear)
            .ThenByDescending(p => p.Term?.Semester ?? 0)
            .Select(p => ToDto(p, names))
            .ToList();
    }

    public async Task<List<TermPaymentRowDto>> GetByTermAsync(Guid termId, int? programId, int? yearLevel)
    {
        var term = await _context.AcademicTerms.AsNoTracking()
            .FirstOrDefaultAsync(t => t.TermID == termId)
            ?? throw new KeyNotFoundException("Term not found.");

        // Start from the students, not from the payment rows: a report built from what exists
        // can only ever show who has paid, and the office's question is who has not.
        var studentsQuery = _context.UserDetails.AsNoTracking()
            .Include(ud => ud.User)
            .Include(ud => ud.Program)
            .Where(ud => ud.User != null && ud.User.Role == RoleUtils.Student);

        if (programId.HasValue)
        {
            studentsQuery = studentsQuery.Where(ud => ud.ProgramID == programId.Value);
        }

        if (yearLevel.HasValue)
        {
            studentsQuery = studentsQuery.Where(ud => ud.YearLevel == yearLevel.Value);
        }

        var students = await studentsQuery
            .OrderBy(ud => ud.Lastname)
            .ThenBy(ud => ud.Firstname)
            .ToListAsync();

        var rows = await _context.PaymentStatuses.AsNoTracking()
            .Where(p => p.TermID == termId)
            .ToListAsync();

        var names = await NamesAsync(rows.Select(p => p.RecordedByUserID));
        var byStudent = rows.ToDictionary(p => p.UserID);

        return students.Select(ud =>
        {
            PaymentStatusDto? status = null;
            if (byStudent.TryGetValue(ud.UserID, out var row))
            {
                row.Term = term;
                status = ToDto(row, names);
            }

            return new TermPaymentRowDto
            {
                UserID = ud.UserID,
                StudentName = $"{ud.Lastname}, {ud.Firstname}".Trim().Trim(','),
                StudentID = ud.StudentID,
                Lrn = ud.LRN,
                ProgramCode = ud.Program?.ProgramCode,
                YearLevel = ud.YearLevel,
                Status = status,
            };
        }).ToList();
    }

    /// <summary>
    /// Built from the term's enrollment applications, not from every student: the office's
    /// question here is "who is enrolling now, and have they paid the fee", and a list of the
    /// whole student body buries the twenty who just applied under the eight hundred who did not.
    ///
    /// <para>
    /// A new applicant has no account until the Registrar approves the enrollment, and that waits
    /// for the fee, so they are listed by the name on their application and their fee is recorded
    /// there (<see cref="SaveApplicationFeeAsync"/>).
    /// </para>
    ///
    /// <para>
    /// Rejected and withdrawn applications are left out: there is no fee to collect for either.
    /// The row-level security policy for Accounting is narrowed to the same four statuses.
    /// </para>
    /// </summary>
    public async Task<TermEnrolleesDto> GetEnrolleesAsync(Guid termId)
    {
        bool termExists = await _context.AcademicTerms.AsNoTracking().AnyAsync(t => t.TermID == termId);
        if (!termExists) throw new KeyNotFoundException("Term not found.");

        int[] open =
        [
            EnrollmentApplicationStatus.Pending,
            EnrollmentApplicationStatus.Approved,
            EnrollmentApplicationStatus.Active,
            EnrollmentApplicationStatus.Confirmed,
        ];

        var applications = await _context.EnrollmentApplications.AsNoTracking()
            .Include(a => a.Program)
            .Where(a => a.TermID == termId && open.Contains(a.Status))
            .ToListAsync();

        var linked = applications.Where(a => a.StudentUserID.HasValue).ToList();
        var studentIds = linked.Select(a => a.StudentUserID!.Value).Distinct().ToList();

        var details = await _context.UserDetails.AsNoTracking()
            .Where(d => studentIds.Contains(d.UserID))
            .ToDictionaryAsync(d => d.UserID);

        var feePaid = (await _context.PaymentStatuses.AsNoTracking()
                .Where(p => p.TermID == termId && p.EnrollmentFeePaid && studentIds.Contains(p.UserID))
                .Select(p => p.UserID)
                .ToListAsync())
            .ToHashSet();

        var applicants = applications.Where(a => !a.StudentUserID.HasValue).ToList();
        var applicantIds = applicants.Select(a => a.ApplicationID).ToList();
        var applicantsPaid = (await _context.ApplicationFees.AsNoTracking()
                .Where(f => applicantIds.Contains(f.ApplicationID))
                .Select(f => f.ApplicationID)
                .ToListAsync())
            .ToHashSet();

        var enrollees = linked
            // A student with two open applications for one term would be listed twice; the
            // newest is the one the Registrar is working on.
            .GroupBy(a => a.StudentUserID!.Value)
            .Select(g => g.OrderByDescending(a => a.CreatedAt).First())
            .Where(a => details.ContainsKey(a.StudentUserID!.Value))
            .Select(a =>
            {
                var d = details[a.StudentUserID!.Value];
                bool paid = feePaid.Contains(d.UserID);
                return new TermEnrolleeDto
                {
                    ApplicationID = a.ApplicationID,
                    UserID = d.UserID,
                    Firstname = d.Firstname,
                    Lastname = d.Lastname,
                    StudentID = d.StudentID,
                    ProgramID = a.ProgramID,
                    ProgramCode = a.Program?.ProgramCode,
                    YearLevel = d.YearLevel,
                    IsReturning = a.IsReturning,
                    ApplicationStatus = a.Status,
                    StageLabel = StageLabel(a.Status, paid),
                    EnrollmentFeePaid = paid,
                    AppliedAt = a.CreatedAt,
                };
            })
            .Concat(applicants.Select(a =>
            {
                bool paid = applicantsPaid.Contains(a.ApplicationID);
                return new TermEnrolleeDto
                {
                    ApplicationID = a.ApplicationID,
                    Firstname = a.ApplicantFirstname ?? string.Empty,
                    Lastname = a.ApplicantLastname ?? string.Empty,
                    ProgramID = a.ProgramID,
                    ProgramCode = a.Program?.ProgramCode,
                    IsReturning = a.IsReturning,
                    ApplicationStatus = a.Status,
                    StageLabel = StageLabel(a.Status, paid),
                    EnrollmentFeePaid = paid,
                    AppliedAt = a.CreatedAt,
                };
            }))
            .OrderBy(e => e.Lastname)
            .ThenBy(e => e.Firstname)
            .ToList();

        return new TermEnrolleesDto
        {
            Enrollees = enrollees,
        };
    }

    public async Task<string> SaveApplicationFeeAsync(Guid applicationId, bool paid, Guid actorId)
    {
        var application = await _context.EnrollmentApplications.AsNoTracking()
            .FirstOrDefaultAsync(a => a.ApplicationID == applicationId)
            ?? throw new KeyNotFoundException("Application not found.");

        if (application.StudentUserID.HasValue)
        {
            throw new InvalidOperationException(
                "This applicant has a student account now. Choose them again in the list and record the fee on their account.");
        }
        if (application.Status is not (EnrollmentApplicationStatus.Pending or EnrollmentApplicationStatus.Approved))
        {
            throw new InvalidOperationException("This application is closed, so there is no fee to record.");
        }

        var row = await _context.ApplicationFees.FirstOrDefaultAsync(f => f.ApplicationID == applicationId);
        if (paid && row == null)
        {
            _context.ApplicationFees.Add(new ApplicationFee
            {
                ApplicationID = applicationId,
                RecordedByUserID = actorId,
                RecordedAt = DateTime.UtcNow,
            });
        }
        else if (!paid && row != null)
        {
            _context.ApplicationFees.Remove(row);
        }
        await _context.SaveChangesAsync();

        return $"{application.ApplicantLastname}, {application.ApplicantFirstname}";
    }

    /// <summary>Where the enrollment stands, in the words the office uses at the counter.</summary>
    private static string StageLabel(int status, bool feePaid) => status switch
    {
        EnrollmentApplicationStatus.Confirmed => "Enrolled",
        EnrollmentApplicationStatus.Active => feePaid ? "Ready for the Registrar to confirm" : "Waiting for the fee",
        EnrollmentApplicationStatus.Pending => feePaid ? "Ready for the Registrar to approve" : "Waiting for the fee",
        _ => "With the Registrar",
    };

    /// <summary>
    /// The student's own terms, trimmed to what they may see.
    ///
    /// <para>
    /// Built on <see cref="GetByStudentAsync"/> rather than querying again so the two cannot
    /// drift apart on ordering or labels -- the student and the office read the same rows, and
    /// this one simply shows fewer columns of them.
    /// </para>
    /// </summary>
    public async Task<List<StudentPaymentStatusDto>> GetOwnAsync(Guid studentId)
    {
        var rows = await GetByStudentAsync(studentId);
        return rows.Select(r => new StudentPaymentStatusDto
        {
            TermID = r.TermID,
            TermLabel = r.TermLabel,
            PaymentFormLabel = r.PaymentFormLabel,
            PlanLabel = r.PlanLabel,
            EnrollmentFeePaid = r.EnrollmentFeePaid,
            Note = r.Note,
            RecordedByName = r.RecordedByName,
            RecordedAt = r.RecordedAt,
            UpdatedAt = r.UpdatedAt,
        }).ToList();
    }

    public async Task<PaymentStatusDto> SaveAsync(Guid studentId, SavePaymentStatusDto dto, Guid actorId)
    {
        Validate(dto);

        bool isStudent = await _context.Users
            .AnyAsync(u => u.UserID == studentId && u.Role == RoleUtils.Student);
        if (!isStudent) throw new KeyNotFoundException("Student not found.");

        var term = await _context.AcademicTerms.FirstOrDefaultAsync(t => t.TermID == dto.TermID)
            ?? throw new KeyNotFoundException("Term not found.");

        var row = await _context.PaymentStatuses
            .FirstOrDefaultAsync(p => p.UserID == studentId && p.TermID == dto.TermID);

        if (row == null)
        {
            row = new PaymentStatus
            {
                PaymentStatusID = Guid.NewGuid(),
                UserID = studentId,
                TermID = dto.TermID,
                RecordedByUserID = actorId,
                RecordedAt = DateTime.UtcNow,
            };
            _context.PaymentStatuses.Add(row);
        }
        else
        {
            // A correction keeps who recorded it first; UpdatedAt says it was touched again.
            row.UpdatedAt = DateTime.UtcNow;
        }

        row.PaymentForm = dto.PaymentForm;
        row.Plan = dto.Plan;
        row.EnrollmentFeePaid = dto.EnrollmentFeePaid;
        row.Note = Clean(dto.Note);

        await _context.SaveChangesAsync();
        row.Term = term;
        return ToDto(row, await NamesAsync([row.RecordedByUserID]));
    }

    /// <summary>
    /// A form or plan the office does not use is a typo, not a new policy. Null is allowed
    /// throughout: Accounting may know the form of payment before the plan, or tick the
    /// enrollment fee on its own.
    /// </summary>
    private static void Validate(SavePaymentStatusDto dto)
    {
        if (dto.PaymentForm is { } form && !PaymentForms.All.Contains(form))
        {
            throw new InvalidOperationException(
                $"\"{form}\" is not a form of payment this school takes. Use one of: {string.Join(", ", PaymentForms.All)}.");
        }

        if (dto.Plan is { } plan && !PaymentPlans.All.Contains(plan))
        {
            throw new InvalidOperationException(
                $"\"{plan}\" is not a payment plan. Use one of: {string.Join(", ", PaymentPlans.All)}.");
        }
    }

    private static string? Clean(string? note) => string.IsNullOrWhiteSpace(note) ? null : note.Trim();

    private async Task<Dictionary<Guid, string>> NamesAsync(IEnumerable<Guid> ids)
    {
        var wanted = ids.Distinct().ToList();
        return await _context.UserDetails.AsNoTracking()
            .Where(d => wanted.Contains(d.UserID))
            .ToDictionaryAsync(d => d.UserID, d => $"{d.Firstname} {d.Lastname}".Trim());
    }

    private static PaymentStatusDto ToDto(PaymentStatus p, Dictionary<Guid, string> names) => new()
    {
        PaymentStatusID = p.PaymentStatusID,
        UserID = p.UserID,
        TermID = p.TermID,
        TermLabel = p.Term == null ? null : TermLabel.Format(p.Term.SchoolYear, p.Term.Semester),
        PaymentForm = p.PaymentForm,
        PaymentFormLabel = PaymentForms.Label(p.PaymentForm),
        Plan = p.Plan,
        PlanLabel = PaymentPlans.Label(p.Plan),
        EnrollmentFeePaid = p.EnrollmentFeePaid,
        Note = p.Note,
        RecordedByName = names.GetValueOrDefault(p.RecordedByUserID),
        RecordedAt = p.RecordedAt,
        UpdatedAt = p.UpdatedAt,
    };
}
