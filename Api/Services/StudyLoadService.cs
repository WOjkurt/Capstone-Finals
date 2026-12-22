using Api.Auth;
using Api.Common;
using Api.Constants;
using Api.Domain.Enrollment;
using Api.Domain.IdentityAccess;
using Api.DTOs.StudyLoad;
using Api.Repositories;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;

namespace Api.Services;

public class StudyLoadService : IStudyLoadService
{
    private readonly AppDbContext _context;
    private readonly IStudyLoadRepository _studyLoadRepository;
    private readonly IGradeClearanceService _clearanceService;
    private readonly ILogger<StudyLoadService> _logger;

    public StudyLoadService(AppDbContext context, IStudyLoadRepository studyLoadRepository, IGradeClearanceService clearanceService, ILogger<StudyLoadService> logger)
    {
        _context = context;
        _studyLoadRepository = studyLoadRepository;
        _clearanceService = clearanceService;
        _logger = logger;
    }

    public async Task<List<ProposedBlockItemDto>> GetProposedBlockAsync(Guid userId, Guid termId)
    {
        var userDetails = await _context.UserDetails
            .AsNoTracking()
            .FirstOrDefaultAsync(u => u.UserID == userId);

        if (userDetails == null)
        {
            throw new KeyNotFoundException($"UserDetails not found for user '{userId}'.");
        }

        if (!userDetails.ProgramID.HasValue || !userDetails.YearLevel.HasValue)
        {
            throw new InvalidOperationException("Cannot generate proposed block: Student's ProgramID and YearLevel must both be set.");
        }

        var term = await _context.AcademicTerms
            .AsNoTracking()
            .FirstOrDefaultAsync(t => t.TermID == termId);

        if (term == null)
        {
            throw new KeyNotFoundException($"AcademicTerm with ID '{termId}' was not found.");
        }

        var programSubjects = await _context.Subjects
            .AsNoTracking()
            .ForStudent(userDetails)
            .ToListAsync();

        var candidates = new List<(Subject Subject, string Category, decimal? LastGrade, string? LastGradeTerm)>();

        foreach (var s in programSubjects)
        {
            var satisfaction = await HasSatisfiedSubjectAsync(userId, s.SubjectID);

            bool isEarlierYear = s.YearLevel < userDetails.YearLevel.Value;
            bool isEarlierSemesterOfSameYear = s.YearLevel == userDetails.YearLevel.Value &&
                                               s.DefaultSemester < term.Semester;

            // 1. retake: latest attempt is Failed and never passed later (reuse HasSatisfiedSubjectAsync, status Failed). Any year level.
            if (satisfaction.Status == SubjectCompletionStatus.Failed)
            {
                candidates.Add((s, "retake", satisfaction.LastGrade, satisfaction.LastGradeTerm));
            }
            // 2. back_subject: earlier year level OR earlier semester of student's own year level,
            //    AND never taken (NeverTaken) or only dropped/withdrawn, and not in-progress or passed. Rejected loads are ignored.
            else if (isEarlierYear || isEarlierSemesterOfSameYear)
            {
                if (satisfaction.Status == SubjectCompletionStatus.NeverTaken || satisfaction.Status == SubjectCompletionStatus.DroppedOrWithdrawn)
                {
                    candidates.Add((s, "back_subject", null, null));
                }
            }
            // 3. regular: Subject.YearLevel == student year level AND DefaultSemester == term.Semester
            else if (s.YearLevel == userDetails.YearLevel.Value && s.DefaultSemester == term.Semester)
            {
                candidates.Add((s, "regular", null, null));
            }
        }

        var candidateSubjectIds = candidates.Select(c => c.Subject.SubjectID).ToHashSet();
        var allCandidateIdsList = candidates.Select(c => c.Subject.SubjectID).ToList();

        var allCoreqLinks = await _context.SubjectPrerequisites
            .AsNoTracking()
            .Include(sp => sp.Subject)
            .Include(sp => sp.PrerequisiteSubject)
            .Where(sp => sp.RequisiteType == RequisiteTypeConstants.Corequisite &&
                         (allCandidateIdsList.Contains(sp.SubjectID) || allCandidateIdsList.Contains(sp.PrerequisiteSubjectID)))
            .ToListAsync();

        var result = new List<ProposedBlockItemDto>();

        foreach (var (subject, category, lastGrade, lastGradeTerm) in candidates)
        {
            var prereqs = await _context.SubjectPrerequisites
                .AsNoTracking()
                .Include(sp => sp.PrerequisiteSubject)
                .Where(sp => sp.SubjectID == subject.SubjectID && sp.RequisiteType == RequisiteTypeConstants.Prerequisite)
                .ToListAsync();

            var prereqMessages = new List<string>();
            foreach (var sp in prereqs)
            {
                var pCode = sp.PrerequisiteSubject?.SubjectCode ?? "Unknown";
                var pTitle = sp.PrerequisiteSubject?.SubjectTitle ?? "Unknown";

                var prereqResult = await HasSatisfiedSubjectAsync(userId, sp.PrerequisiteSubjectID);
                switch (prereqResult.Status)
                {
                    case SubjectCompletionStatus.Passed:
                        break;
                    case SubjectCompletionStatus.NeverTaken:
                        prereqMessages.Add($"Prerequisite not met: {pCode} - {pTitle} (never taken)");
                        break;
                    case SubjectCompletionStatus.Failed:
                        string? gradeStr = prereqResult.LastGrade.HasValue
                            ? prereqResult.LastGrade.Value.ToString("0.0#")
                            : null;
                        prereqMessages.Add(gradeStr != null
                            ? $"Prerequisite not met: {pCode} - {pTitle} (failed, last grade {gradeStr})"
                            : $"Prerequisite not met: {pCode} - {pTitle} (failed)");
                        break;
                    case SubjectCompletionStatus.InProgress:
                        prereqMessages.Add($"Prerequisite not met: {pCode} - {pTitle} (grade not yet encoded)");
                        break;
                    case SubjectCompletionStatus.DroppedOrWithdrawn:
                        prereqMessages.Add($"Prerequisite not met: {pCode} - {pTitle} (dropped or withdrawn)");
                        break;
                }
            }

            string prereqStatus = prereqMessages.Count > 0 ? "unmet" : "met";

            string standingStatus = "not_required";
            if (subject.StandingYear.HasValue)
            {
                standingStatus = userDetails.YearLevel.Value >= subject.StandingYear.Value ? "met" : "unmet";
            }

            var coreqDtos = new List<ProposedBlockCorequisiteDto>();
            var seenCoreqIds = new HashSet<Guid>();
            foreach (var link in allCoreqLinks)
            {
                Subject? other = null;
                if (link.SubjectID == subject.SubjectID && link.PrerequisiteSubject != null)
                {
                    other = link.PrerequisiteSubject;
                }
                else if (link.PrerequisiteSubjectID == subject.SubjectID && link.Subject != null)
                {
                    other = link.Subject;
                }

                if (other != null && seenCoreqIds.Add(other.SubjectID))
                {
                    coreqDtos.Add(new ProposedBlockCorequisiteDto
                    {
                        SubjectId = other.SubjectID,
                        SubjectCode = other.SubjectCode,
                        IncludedInProposal = candidateSubjectIds.Contains(other.SubjectID)
                    });
                }
            }

            // ── Proposed Block Flags ──────────────────────────────────────────
            var subjectSatisfaction = await HasSatisfiedSubjectAsync(userId, subject.SubjectID);
            bool alreadyPassed = subjectSatisfaction.Status == SubjectCompletionStatus.Passed;

            var statusesThisTerm = await _context.StudyLoads
                .AsNoTracking()
                .Where(sl => sl.UserID == userId &&
                             (sl.LoadStatus == StudyLoadStatus.Enrolled || sl.LoadStatus == StudyLoadStatus.Pending) &&
                             sl.Class != null &&
                             sl.Class.TermID == termId &&
                             sl.Class.SubjectID == subject.SubjectID)
                .Select(sl => sl.LoadStatus)
                .ToListAsync();
            bool alreadyEnrolledThisTerm = statusesThisTerm.Count > 0;
            bool pendingThisTerm = alreadyEnrolledThisTerm && !statusesThisTerm.Contains(StudyLoadStatus.Enrolled);

            var classes = await _context.Classes
                .AsNoTracking()
                .Include(c => c.User)
                .Where(c => c.SubjectID == subject.SubjectID && c.TermID == termId)
                .ToListAsync();

            decimal units = subject.LecUnits + subject.LabUnits;

            if (classes.Count == 0)
            {
                result.Add(new ProposedBlockItemDto
                {
                    SubjectId = subject.SubjectID,
                    SubjectCode = subject.SubjectCode,
                    SubjectTitle = subject.SubjectTitle,
                    ClassId = null,
                    ClassName = null,
                    MatchType = "no_class_offered",
                    Options = null,
                    PrerequisiteStatus = prereqStatus,
                    PrerequisiteMessages = prereqMessages,
                    AlreadyPassed = alreadyPassed,
                    AlreadyEnrolledThisTerm = alreadyEnrolledThisTerm,
                    PendingThisTerm = pendingThisTerm,
                    Category = category,
                    SubjectYearLevel = subject.YearLevel,
                    Units = units,
                    LastGrade = lastGrade,
                    LastGradeTerm = lastGradeTerm,
                    StandingStatus = standingStatus,
                    Corequisites = coreqDtos
                });
            }
            else if (classes.Count == 1)
            {
                var singleClass = classes[0];
                result.Add(new ProposedBlockItemDto
                {
                    SubjectId = subject.SubjectID,
                    SubjectCode = subject.SubjectCode,
                    SubjectTitle = subject.SubjectTitle,
                    ClassId = singleClass.ClassID,
                    ClassName = singleClass.ClassName,
                    MatchType = "auto",
                    Options = null,
                    PrerequisiteStatus = prereqStatus,
                    PrerequisiteMessages = prereqMessages,
                    AlreadyPassed = alreadyPassed,
                    AlreadyEnrolledThisTerm = alreadyEnrolledThisTerm,
                    PendingThisTerm = pendingThisTerm,
                    Category = category,
                    SubjectYearLevel = subject.YearLevel,
                    Units = units,
                    LastGrade = lastGrade,
                    LastGradeTerm = lastGradeTerm,
                    StandingStatus = standingStatus,
                    Corequisites = coreqDtos
                });
            }
            else
            {
                var options = new List<ClassOptionDto>();
                foreach (var c in classes)
                {
                    string? teacherName = await ResolveTeacherNameAsync(c.UserID);
                    string scheduleStr = await FormatClassScheduleAsync(c.ClassID);

                    options.Add(new ClassOptionDto
                    {
                        ClassId = c.ClassID,
                        ClassName = c.ClassName,
                        TeacherName = teacherName,
                        Schedule = scheduleStr
                    });
                }

                result.Add(new ProposedBlockItemDto
                {
                    SubjectId = subject.SubjectID,
                    SubjectCode = subject.SubjectCode,
                    SubjectTitle = subject.SubjectTitle,
                    ClassId = null,
                    ClassName = null,
                    MatchType = "multiple_found",
                    Options = options,
                    PrerequisiteStatus = prereqStatus,
                    PrerequisiteMessages = prereqMessages,
                    AlreadyPassed = alreadyPassed,
                    AlreadyEnrolledThisTerm = alreadyEnrolledThisTerm,
                    PendingThisTerm = pendingThisTerm,
                    Category = category,
                    SubjectYearLevel = subject.YearLevel,
                    Units = units,
                    LastGrade = lastGrade,
                    LastGradeTerm = lastGradeTerm,
                    StandingStatus = standingStatus,
                    Corequisites = coreqDtos
                });
            }
        }

        int CategoryRank(string cat) => cat switch
        {
            "regular" => 1,
            "retake" => 2,
            "back_subject" => 3,
            _ => 4
        };

        return result
            .OrderBy(r => CategoryRank(r.Category))
            .ThenBy(r => r.SubjectYearLevel)
            .ThenBy(r => r.SubjectCode, StringComparer.OrdinalIgnoreCase)
            .ToList();
    }

    public async Task<List<EnrollBatchResponseDto>> EnrollBatchAsync(EnrollBatchRequestDto dto, Guid createdByUserId, int? callerRole = null)
    {
        var user = await _context.Users.FindAsync(dto.UserId);
        if (user == null)
        {
            throw new KeyNotFoundException($"User with ID '{dto.UserId}' was not found.");
        }

        var term = await _context.AcademicTerms.FindAsync(dto.TermId);
        if (term == null)
        {
            throw new KeyNotFoundException($"AcademicTerm with ID '{dto.TermId}' was not found.");
        }

        int targetStatus = (callerRole == RoleUtils.CollegeHead || dto.AsPending)
            ? StudyLoadStatus.Pending
            : StudyLoadStatus.Enrolled;

        await ValidatePriorTermClearanceAsync(dto.UserId, dto.TermId);

        await using var transaction = await _context.Database.BeginTransactionAsync();
        try
        {
            await LockStudentAsync(dto.UserId);
            var resultList = new List<EnrollBatchResponseDto>();
            var newlyEnrolledCount = 0;
            var enrolledSubjectIdsInBatch = new HashSet<Guid>();
            var accepted = new List<(Guid ClassId, EnrollBatchResponseDto Result, decimal Units, Guid SubjectId)>();
            var alreadyOnLoad = (await _studyLoadRepository.GetActiveByUserAndTermAsync(dto.UserId, dto.TermId))
                .Select(l => l.ClassID).ToList();
            // A corequisite asked for in the same save counts as taken with it.
            var subjectsInBatch = await _context.Classes.AsNoTracking()
                .Where(c => dto.ClassIds.Contains(c.ClassID))
                .Select(c => c.SubjectID).ToListAsync();

            // Pass 1: check every class without saving, so the unit limit can be checked on the whole batch.
            foreach (var classId in dto.ClassIds)
            {
                var targetClass = await _context.Classes
                    .Include(c => c.Subject)
                    .Include(c => c.Term)
                    .FirstOrDefaultAsync(c => c.ClassID == classId);

                if (targetClass == null)
                {
                    throw new KeyNotFoundException($"Class with ID '{classId}' was not found.");
                }

                // The builder can still hold the classes of the term it showed before (if the new
                // term failed to load). Saving them under the new term would put them on the wrong load.
                if (targetClass.TermID != dto.TermId)
                {
                    throw new InvalidOperationException(
                        $"{targetClass.Subject?.SubjectCode ?? "A subject"} ({targetClass.ClassName}) is offered in another term, not the one chosen. Close the builder, open it again and try again.");
                }

                var findings = await ValidateEnrollmentRulesAsync(dto.UserId, classId, dto.TermId);

                if (enrolledSubjectIdsInBatch.Contains(targetClass.SubjectID))
                {
                    findings.Add(new EnrollmentValidationFinding
                    {
                        Code = EnrollmentRuleCodes.SameSubjectThisTerm,
                        Message = $"Student already has an active or pending enrollment for this subject in the current term: {targetClass.Subject?.SubjectCode ?? "Unknown"} - {targetClass.Subject?.SubjectTitle ?? "Unknown"}",
                        SubjectId = targetClass.SubjectID,
                        SubjectCode = targetClass.Subject?.SubjectCode,
                        CanForce = false
                    });
                }

                // Against what the student already has, and against the rest of this batch.
                var conflicts = await FindScheduleConflictsAsync(classId, alreadyOnLoad.Concat(accepted.Select(a => a.ClassId)));
                findings.AddRange(conflicts.Select(c => new EnrollmentValidationFinding
                {
                    Code = EnrollmentRuleCodes.ScheduleConflict,
                    Message = c.Message,
                    SubjectId = targetClass.SubjectID,
                    SubjectCode = targetClass.Subject?.SubjectCode
                }));

                findings.AddRange(await FindMissingCorequisitesAsync(dto.UserId, targetClass, dto.TermId, subjectsInBatch));

                if (findings.Count > 0)
                {
                    resultList.Add(new EnrollBatchResponseDto
                    {
                        ClassId = classId,
                        Enrolled = false,
                        StudyLoadId = null,
                        Reasons = findings.Select(f => f.Message).ToList(),
                        Findings = findings
                    });
                    continue;
                }

                enrolledSubjectIdsInBatch.Add(targetClass.SubjectID);
                var result = new EnrollBatchResponseDto { ClassId = classId, Enrolled = true, Reasons = new List<string>() };
                resultList.Add(result);
                accepted.Add((classId, result, (targetClass.Subject?.LecUnits ?? 0m) + (targetClass.Subject?.LabUnits ?? 0m), targetClass.SubjectID));
            }

            // Going over the CHED unit limit needs a written reason, which is recorded as the overload approval.
            // (Skipped for accounts without student details, which have no program or year to measure against.)
            if (accepted.Count > 0 && await _context.UserDetails.AnyAsync(u => u.UserID == dto.UserId))
            {
                var limit = await GetUnitLimitAsync(dto.UserId, dto.TermId);
                var retakes = limit.RetakesOutsideLimit ? await FailedBeforeSubjectIdsAsync(dto.UserId, dto.TermId) : new HashSet<Guid>();
                decimal projected = limit.CurrentUnits + accepted.Where(a => !retakes.Contains(a.SubjectId)).Sum(a => a.Units);
                if (projected > limit.MaxUnits)
                {
                    string? reason = dto.OverloadReason?.Trim();
                    if (string.IsNullOrEmpty(reason))
                    {
                        throw new InvalidOperationException(
                            $"This load would be {projected:0.#} units, over the limit of {limit.MaxUnits:0.#}. Enter a reason to approve the overload.");
                    }

                    var approval = await _context.OverloadApprovals
                        .FirstOrDefaultAsync(o => o.UserID == dto.UserId && o.TermID == dto.TermId);
                    if (approval == null)
                    {
                        approval = new OverloadApproval
                        {
                            OverloadApprovalID = Guid.NewGuid(),
                            UserID = dto.UserId,
                            TermID = dto.TermId,
                            Reason = reason
                        };
                        _context.OverloadApprovals.Add(approval);
                    }
                    approval.Units = projected;
                    approval.MaxUnits = limit.MaxUnits;
                    approval.Reason = reason;
                    approval.ApprovedByUserID = createdByUserId;
                    approval.ApprovedAt = DateTime.UtcNow;
                    await _context.SaveChangesAsync();
                }
            }

            // Pass 2: save the accepted classes.
            // Read once, not per class: every load in this batch belongs to the same student in
            // the same term, so they all carry the same year level.
            int? batchYearLevel = await GetCurrentYearLevelAsync(dto.UserId);
            foreach (var (classId, result, _, _) in accepted)
            {
                var studyLoad = new StudyLoad
                {
                    StudyLoadID = Guid.NewGuid(),
                    UserID = dto.UserId,
                    ClassID = classId,
                    LoadStatus = targetStatus,
                    CreatedAt = DateTime.UtcNow,
                    CreatedByUserID = createdByUserId,
                    YearLevel = batchYearLevel
                };

                await _studyLoadRepository.AddAsync(studyLoad);
                newlyEnrolledCount++;
                result.StudyLoadId = studyLoad.StudyLoadID;
            }

            // Ensure exactly one GradeClearance row exists for this student + term (idempotent)
            // Only create clearance if loads are enrolled directly
            if (newlyEnrolledCount > 0 && targetStatus == StudyLoadStatus.Enrolled)
            {
                await _clearanceService.EnsureClearanceAsync(dto.UserId, dto.TermId);
            }

            await transaction.CommitAsync();
            return resultList;
        }
        catch
        {
            await transaction.RollbackAsync();
            throw;
        }
    }

    public async Task<EnrollSingleResponseDto> EnrollSingleAsync(EnrollSingleRequestDto dto, Guid createdByUserId, int? callerRole = null)
    {
        var targetClass = await _context.Classes
            .Include(c => c.Subject)
            .Include(c => c.Term)
            .FirstOrDefaultAsync(c => c.ClassID == dto.ClassId);

        if (targetClass == null)
        {
            throw new KeyNotFoundException($"Class with ID '{dto.ClassId}' was not found.");
        }

        var subjectId = targetClass.SubjectID;
        var termId = targetClass.TermID;
        var subjectCode = targetClass.Subject?.SubjectCode ?? "This subject";

        int targetStatus = (callerRole == RoleUtils.CollegeHead || dto.AsPending)
            ? StudyLoadStatus.Pending
            : StudyLoadStatus.Enrolled;

        static EnrollSingleResponseDto Refused(List<EnrollmentValidationFinding> findings, params string[] extra) => new()
        {
            Success = false,
            StudyLoadId = null,
            Warnings = findings.Select(f => f.Message).Concat(extra).ToList(),
            Findings = findings
        };

        await using var transaction = _context.Database.IsRelational() ? await _context.Database.BeginTransactionAsync() : null;
        await LockStudentAsync(dto.UserId);

        // Check if active study load already exists for this exact class
        var existingActive = await _studyLoadRepository.GetByUserAndClassAsync(dto.UserId, dto.ClassId);
        if (existingActive != null && (existingActive.LoadStatus == StudyLoadStatus.Enrolled || existingActive.LoadStatus == StudyLoadStatus.Pending))
        {
            // Asked to enroll what is still Pending: answering "done" would leave it Pending.
            if (existingActive.LoadStatus == StudyLoadStatus.Pending && targetStatus == StudyLoadStatus.Enrolled)
            {
                return Refused(new(), $"{subjectCode} is already on the load as Pending. Finalize it from the student's study load.");
            }
            return new EnrollSingleResponseDto
            {
                Success = true,
                StudyLoadId = existingActive.StudyLoadID,
                Warnings = new List<string>()
            };
        }

        await ValidatePriorTermClearanceAsync(dto.UserId, termId);

        // ── 1. Shared Enrollment Rules Check ─────────────────────────────
        var findings = await ValidateEnrollmentRulesAsync(dto.UserId, dto.ClassId, termId);

        // ── 2. Schedule Conflict Check ──────────────────────────────────
        var others = (await _studyLoadRepository.GetActiveByUserAndTermAsync(dto.UserId, termId))
            .Where(l => l.ClassID != dto.ClassId)
            .Select(l => l.ClassID);
        findings.AddRange((await FindScheduleConflictsAsync(dto.ClassId, others)).Select(c => new EnrollmentValidationFinding
        {
            Code = EnrollmentRuleCodes.ScheduleConflict,
            Message = c.Message,
            SubjectId = subjectId,
            SubjectCode = targetClass.Subject?.SubjectCode
        }));

        // ── 3. Corequisites ─────────────────────────────────────────────
        findings.AddRange(await FindMissingCorequisitesAsync(dto.UserId, targetClass, termId, Array.Empty<Guid>()));

        // ── 4. Unit limit. Adding several at once already checked it; adding one did not. ──
        decimal? overloadUnits = null;
        decimal maxUnits = 0;
        if (await _context.UserDetails.AnyAsync(u => u.UserID == dto.UserId))
        {
            var limit = await GetUnitLimitAsync(dto.UserId, termId);
            bool retakeExtra = limit.RetakesOutsideLimit && (await FailedBeforeSubjectIdsAsync(dto.UserId, termId)).Contains(subjectId);
            decimal projected = limit.CurrentUnits + (retakeExtra ? 0m : (targetClass.Subject?.LecUnits ?? 0m) + (targetClass.Subject?.LabUnits ?? 0m));
            var approved = await _context.OverloadApprovals.AsNoTracking()
                .Where(o => o.UserID == dto.UserId && o.TermID == termId)
                .Select(o => (decimal?)o.Units).FirstOrDefaultAsync();
            if (projected > limit.MaxUnits && !(approved >= projected))
            {
                overloadUnits = projected;
                maxUnits = limit.MaxUnits;
                findings.Add(new EnrollmentValidationFinding
                {
                    Code = EnrollmentRuleCodes.UnitLimit,
                    Message = $"This load would be {projected:0.#} units, over the limit of {limit.MaxUnits:0.#}. Forcing it records the reason as the overload approval.",
                    SubjectId = subjectId,
                    SubjectCode = targetClass.Subject?.SubjectCode
                });
            }
        }

        // ── Evaluation ──────────────────────────────────────────────────
        if (findings.Count > 0 && !dto.Force)
        {
            return Refused(findings);
        }

        // ── Force Reason & Authorization Validation ─────────────────────
        bool isForced = findings.Count > 0 && dto.Force;
        string? trimmedReason = dto.ForceReason?.Trim();

        if (isForced)
        {
            if (findings.Any(f => !f.CanForce))
            {
                return Refused(findings);
            }

            // Force approves what the person was shown. Anything else goes back to be shown first.
            if (dto.AcknowledgedCodes != null && findings.Any(f => !dto.AcknowledgedCodes.Contains(f.Code)))
            {
                return Refused(findings, "Not forced yet: the server found more than the window showed. Check them all, then force again.");
            }

            int? effectiveRole = callerRole;
            if (!effectiveRole.HasValue)
            {
                var callerUser = await _context.Users.AsNoTracking().FirstOrDefaultAsync(u => u.UserID == createdByUserId);
                effectiveRole = callerUser?.Role;
            }

            int resolvedRole = effectiveRole ?? Api.Auth.RoleUtils.Registrar;
            if (resolvedRole != Api.Auth.RoleUtils.Registrar &&
                resolvedRole != Api.Auth.RoleUtils.CollegeHead &&
                resolvedRole != Api.Auth.RoleUtils.Admin)
            {
                return Refused(findings, "Only College Head and Registrar can force enrollment.");
            }

            if (string.IsNullOrWhiteSpace(trimmedReason))
            {
                return new EnrollSingleResponseDto
                {
                    Success = false,
                    StudyLoadId = null,
                    Warnings = new List<string> { "ForceReason is required when forcing enrollment past validation findings." },
                    Findings = findings
                };
            }

            if (trimmedReason.Length > Api.Constants.ValidationConstants.NotesMax)
            {
                return new EnrollSingleResponseDto
                {
                    Success = false,
                    StudyLoadId = null,
                    Warnings = new List<string> { $"ForceReason must not exceed {Api.Constants.ValidationConstants.NotesMax} characters." },
                    Findings = findings
                };
            }
        }

        var studyLoad = new StudyLoad
        {
            StudyLoadID = Guid.NewGuid(),
            UserID = dto.UserId,
            ClassID = dto.ClassId,
            LoadStatus = targetStatus,
            CreatedAt = DateTime.UtcNow,
            CreatedByUserID = createdByUserId,
            YearLevel = await GetCurrentYearLevelAsync(dto.UserId),
            IsForced = isForced,
            ForcedByUserID = isForced ? createdByUserId : null,
            ForcedReason = isForced ? trimmedReason : null
        };

        await _studyLoadRepository.AddAsync(studyLoad);

        // Forced past the unit limit: the reason is the overload approval, as when adding several.
        if (isForced && overloadUnits.HasValue)
        {
            var approval = await _context.OverloadApprovals
                .FirstOrDefaultAsync(o => o.UserID == dto.UserId && o.TermID == termId);
            if (approval == null)
            {
                approval = new OverloadApproval { OverloadApprovalID = Guid.NewGuid(), UserID = dto.UserId, TermID = termId, Reason = trimmedReason! };
                _context.OverloadApprovals.Add(approval);
            }
            approval.Units = overloadUnits.Value;
            approval.MaxUnits = maxUnits;
            approval.Reason = trimmedReason!;
            approval.ApprovedByUserID = createdByUserId;
            approval.ApprovedAt = DateTime.UtcNow;
            await _context.SaveChangesAsync();
        }

        if (isForced)
        {
            // Log metadata only: student id, class id, caller id, and reason length only. Never log the reason text.
            _logger.LogWarning(
                "Forced enrollment: StudentID={StudentId}, ClassID={ClassId}, CallerID={CallerId}, ReasonLength={ReasonLength}",
                dto.UserId, dto.ClassId, createdByUserId, trimmedReason!.Length);
        }

        // Ensure exactly one GradeClearance row exists for this student + term (idempotent)
        // Only if creating Enrolled loads
        if (targetStatus == StudyLoadStatus.Enrolled)
        {
            await _clearanceService.EnsureClearanceAsync(dto.UserId, termId);
        }

        if (transaction != null) await transaction.CommitAsync();

        return new EnrollSingleResponseDto
        {
            Success = true,
            StudyLoadId = studyLoad.StudyLoadID,
            Warnings = findings.Select(f => f.Message).ToList(),
            Findings = findings
        };
    }

    /// <summary>Share of a year level's units a student must pass to move up.</summary>
    public const decimal PromotionPassRatio = 0.75m;

    public async Task<YearLevelSuggestionDto> GetYearLevelSuggestionAsync(Guid userId)
    {
        var userDetails = await _context.UserDetails
            .AsNoTracking()
            .FirstOrDefaultAsync(u => u.UserID == userId);

        if (userDetails == null)
        {
            throw new KeyNotFoundException($"UserDetails not found for user '{userId}'.");
        }

        if (!userDetails.ProgramID.HasValue || !userDetails.YearLevel.HasValue)
        {
            throw new InvalidOperationException("Cannot suggest a year level: the student's program and year level must both be set.");
        }

        int current = userDetails.YearLevel.Value;
        var programSubjects = await _context.Subjects
            .AsNoTracking()
            .ForStudent(userDetails)
            .ToListAsync();

        var currentSubjects = programSubjects.Where(s => s.YearLevel == current).ToList();
        var statuses = new Dictionary<Guid, SubjectCompletionStatus>();
        foreach (var subject in currentSubjects)
        {
            statuses[subject.SubjectID] = (await HasSatisfiedSubjectAsync(userId, subject.SubjectID)).Status;
        }

        return BuildYearLevelSuggestion(current, programSubjects, s => statuses[s.SubjectID]);
    }

    /// <summary>
    /// Suggestions for every active student of a program (optionally one year level), for end-of-year promotion.
    /// Loads all attempts at once instead of per subject; the status rule is the same <see cref="ClassifyAttempts"/>.
    /// </summary>
    public async Task<List<StudentYearLevelSuggestionDto>> GetYearLevelSuggestionsAsync(int programId, int? yearLevel)
    {
        var students = await _context.UserDetails
            .AsNoTracking()
            // A graduate is not promoted to a sixth year, and nor is somebody who left: they are
            // finished or gone, not behind.
            .Where(StudentLifecycle.StillStudying)
            .Where(ud => ud.ProgramID == programId && ud.YearLevel != null &&
                         ud.User != null && ud.User.Role == RoleUtils.Student && ud.User.IsActive &&
                         (yearLevel == null || ud.YearLevel == yearLevel))
            .ToListAsync();
        if (students.Count == 0)
        {
            return new List<StudentYearLevelSuggestionDto>();
        }

        var programSubjects = await _context.Subjects.AsNoTracking().Where(s => s.ProgramID == programId).ToListAsync();
        var subjectIds = programSubjects.Select(s => s.SubjectID).ToList();
        var userIds = students.Select(s => s.UserID).ToList();

        var attempts = await _context.StudyLoads
            .AsNoTracking()
            .Where(sl => userIds.Contains(sl.UserID) && sl.Class != null && subjectIds.Contains(sl.Class.SubjectID))
            .Select(sl => new { sl.StudyLoadID, sl.UserID, SubjectID = sl.Class!.SubjectID, sl.LoadStatus })
            .ToListAsync();
        var loadIds = attempts.Select(a => a.StudyLoadID).ToList();
        var remarks = await _context.Grades
            .AsNoTracking()
            .Where(g => loadIds.Contains(g.StudyLoadID))
            .ToDictionaryAsync(g => g.StudyLoadID, g => g.Remarks);
        // Only credits with the subject's full units count as passed.
        var credited = (await _context.CreditedSubjects
                .AsNoTracking()
                .Where(c => userIds.Contains(c.UserID) && subjectIds.Contains(c.SubjectID) &&
                            c.CreditedUnits >= c.Subject!.LecUnits + c.Subject.LabUnits)
                .Select(c => new { c.UserID, c.SubjectID })
                .ToListAsync())
            .Select(c => (c.UserID, c.SubjectID))
            .ToHashSet();
        var attemptsBy = attempts.ToLookup(a => (a.UserID, a.SubjectID));

        // Each student is measured against their own curriculum (old records without one: the whole program).
        var byCurriculum = programSubjects.ToLookup(s => s.CurriculumID);
        var result = new List<StudentYearLevelSuggestionDto>();
        foreach (var student in students.OrderBy(s => s.YearLevel).ThenBy(s => s.Lastname).ThenBy(s => s.Firstname))
        {
            var mySubjects = student.CurriculumID is { } cid ? byCurriculum[cid].ToList() : programSubjects;
            var suggestion = BuildYearLevelSuggestion(student.YearLevel!.Value, mySubjects, subject =>
                ClassifyAttempts(
                    credited.Contains((student.UserID, subject.SubjectID)),
                    attemptsBy[(student.UserID, subject.SubjectID)]
                        .Select(a => (a.LoadStatus, remarks.TryGetValue(a.StudyLoadID, out var r) ? r : null))));

            result.Add(new StudentYearLevelSuggestionDto
            {
                UserId = student.UserID,
                FullName = $"{student.Firstname} {student.Lastname}".Trim(),
                Lrn = student.LRN,
                Suggestion = suggestion
            });
        }
        return result;
    }

    /// <summary>Sets several students' year levels at once. All-or-nothing: one invalid entry saves nothing.</summary>
    public async Task<int> ApplyYearLevelsAsync(List<YearLevelChangeDto> changes)
    {
        if (changes.Count == 0)
        {
            return 0;
        }
        if (changes.Select(c => c.UserId).Distinct().Count() != changes.Count)
        {
            throw new InvalidOperationException("Each student may appear only once.");
        }
        var bad = changes.FirstOrDefault(c => c.YearLevel < 1 || c.YearLevel > 5);
        if (bad != null)
        {
            throw new InvalidOperationException("Year level must be between 1 and 5.");
        }

        var ids = changes.Select(c => c.UserId).ToList();
        var details = await _context.UserDetails
            .Include(ud => ud.User)
            .Where(ud => ids.Contains(ud.UserID))
            .ToListAsync();
        var students = details.Where(ud => ud.User?.Role == RoleUtils.Student).ToDictionary(ud => ud.UserID);
        if (students.Count != changes.Count)
        {
            throw new KeyNotFoundException("One or more students were not found.");
        }

        foreach (var change in changes)
        {
            var ud = students[change.UserId];
            _logger.LogInformation("Bulk YearLevel update: UserID={UserId}, Old={Old}, New={New}", ud.UserID, ud.YearLevel, change.YearLevel);
            ud.YearLevel = change.YearLevel;
        }
        await _context.SaveChangesAsync();
        return changes.Count;
    }

    private static YearLevelSuggestionDto BuildYearLevelSuggestion(
        int current, List<Subject> programSubjects, Func<Subject, SubjectCompletionStatus> statusOf)
    {
        var result = new YearLevelSuggestionDto { CurrentYearLevel = current, SuggestedYearLevel = current };
        int finalYear = programSubjects.Count > 0 ? programSubjects.Max(s => s.YearLevel) : current;
        result.IsFinalYear = current >= finalYear;

        foreach (var s in programSubjects.Where(s => s.YearLevel == current).OrderBy(s => s.SubjectCode))
        {
            decimal units = s.LecUnits + s.LabUnits;
            result.TotalSubjects++;
            result.TotalUnits += units;
            if (!s.IsMinor) result.TotalMajorUnits += units;

            switch (statusOf(s))
            {
                case SubjectCompletionStatus.Passed:
                    result.PassedSubjects++;
                    result.PassedUnits += units;
                    if (!s.IsMinor) result.PassedMajorUnits += units;
                    break;
                case SubjectCompletionStatus.Failed:
                    result.FailedSubjectCodes.Add(s.SubjectCode);
                    break;
                case SubjectCompletionStatus.InProgress:
                    result.UngradedSubjects++;
                    break;
                default:
                    result.NotTakenSubjectCodes.Add(s.SubjectCode);
                    break;
            }
        }

        if (result.TotalUnits == 0)
        {
            result.Reason = $"No subjects with units were found for Year {current} of this program.";
            return result;
        }

        int percent = (int)Math.Floor(result.PassedUnits / result.TotalUnits * 100);
        string summary = $"Passed {result.PassedUnits:0.#} of {result.TotalUnits:0.#} units ({percent}%) of Year {current} subjects; " +
                         $"{PromotionPassRatio * 100:0}% is needed to move up.";

        // Passing mostly minor subjects (GE, theology, PE) must not be enough on its own.
        bool enoughUnits = result.PassedUnits >= result.TotalUnits * PromotionPassRatio;
        bool enoughMajorUnits = result.TotalMajorUnits == 0 ||
                                result.PassedMajorUnits >= result.TotalMajorUnits * PromotionPassRatio;
        if (enoughUnits && !enoughMajorUnits)
        {
            int majorPercent = (int)Math.Floor(result.PassedMajorUnits / result.TotalMajorUnits * 100);
            summary = $"Passed {result.PassedUnits:0.#} of {result.TotalUnits:0.#} units ({percent}%), " +
                      $"but only {result.PassedMajorUnits:0.#} of {result.TotalMajorUnits:0.#} major units ({majorPercent}%); " +
                      $"{PromotionPassRatio * 100:0}% of major units is needed to move up.";
        }

        if (result.IsFinalYear)
        {
            result.Reason = $"Year {current} is the final year of this program. {summary}";
        }
        else if (enoughUnits && enoughMajorUnits)
        {
            result.SuggestedYearLevel = current + 1;
            result.Reason = summary;
        }
        else
        {
            result.Reason = summary;
        }

        if (result.UngradedSubjects > 0)
        {
            result.Reason += $" {result.UngradedSubjects} subject(s) still have no final grade.";
        }

        return result;
    }

    // CHED norms (CMO / MORPHE): no overload for non-graduating students; up to 6 extra units when graduating;
    // summer capped at 9 units (12 when graduating). Used for warnings only.
    public const decimal DefaultRegularMaxUnits = 21m;
    public const decimal GraduatingOverloadUnits = 6m;
    /// <summary>Defaults until the Registrar saves their own in Setup → Unit Limits.</summary>
    public const decimal SummerMaxUnits = 9m;
    public const decimal GraduatingSummerMaxUnits = 12m;

    public async Task<UnitLimitDto> GetUnitLimitAsync(Guid userId, Guid termId)
    {
        var userDetails = await _context.UserDetails
            .AsNoTracking()
            .FirstOrDefaultAsync(u => u.UserID == userId)
            ?? throw new KeyNotFoundException($"UserDetails not found for user '{userId}'.");

        var term = await _context.AcademicTerms
            .AsNoTracking()
            .FirstOrDefaultAsync(t => t.TermID == termId)
            ?? throw new KeyNotFoundException($"AcademicTerm with ID '{termId}' was not found.");

        var programSubjects = userDetails.ProgramID.HasValue
            ? await _context.Subjects.AsNoTracking().ForStudent(userDetails).ToListAsync()
            : new List<Subject>();

        int? yearLevel = userDetails.YearLevel;
        bool isGraduating = yearLevel.HasValue && programSubjects.Count > 0 && yearLevel.Value >= programSubjects.Max(s => s.YearLevel);
        bool isSummer = term.Semester == 3;

        decimal curriculumUnits = yearLevel.HasValue
            ? programSubjects.Where(s => s.YearLevel == yearLevel.Value && s.DefaultSemester == term.Semester)
                             .Sum(s => s.LecUnits + s.LabUnits)
            : 0m;

        var termLoads = await _context.StudyLoads
            .AsNoTracking()
            .Where(sl => sl.UserID == userId && sl.Class != null && sl.Class.TermID == termId &&
                         (sl.LoadStatus == StudyLoadStatus.Enrolled || sl.LoadStatus == StudyLoadStatus.Pending))
            .Select(sl => new { sl.Class!.SubjectID, Units = sl.Class!.Subject!.LecUnits + sl.Class!.Subject!.LabUnits })
            .ToListAsync();

        // DBTC: in summer a student may retake failed subjects on top of the normal summer load,
        // so retakes don't count toward the summer limit.
        var retakes = isSummer ? await FailedBeforeSubjectIdsAsync(userId, termId) : new HashSet<Guid>();
        decimal retakeUnits = termLoads.Where(l => retakes.Contains(l.SubjectID)).Sum(l => l.Units);
        decimal currentUnits = termLoads.Sum(l => l.Units) - retakeUnits;

        decimal max;
        string rule;
        if (isSummer)
        {
            // The Registrar can change these in Setup; until then the defaults apply.
            var settings = await _context.SchoolSettings.AsNoTracking().FirstOrDefaultAsync();
            max = isGraduating
                ? settings?.GraduatingSummerMaxUnits ?? GraduatingSummerMaxUnits
                : settings?.SummerMaxUnits ?? SummerMaxUnits;
            rule = (isGraduating ? $"Summer limit for graduating students: {max:0.#} units." : $"Summer limit: {max:0.#} units.") +
                   " Retakes of failed subjects are extra and don't count toward it.";
        }
        else
        {
            decimal regular = curriculumUnits > 0 ? curriculumUnits : DefaultRegularMaxUnits;
            string basis = curriculumUnits > 0 ? $"curriculum load {regular:0.#} units" : $"{regular:0.#} units (no curriculum load found)";
            max = isGraduating ? regular + GraduatingOverloadUnits : regular;
            rule = isGraduating
                ? $"Regular limit is the {basis}, plus up to {GraduatingOverloadUnits:0} units overload for graduating students."
                : $"Regular limit is the {basis}. Overload is allowed only for graduating students.";
        }

        var approval = await _context.OverloadApprovals
            .AsNoTracking()
            .FirstOrDefaultAsync(o => o.UserID == userId && o.TermID == termId);
        string? approvedBy = null;
        if (approval != null)
        {
            var approver = await _context.UserDetails.AsNoTracking().FirstOrDefaultAsync(u => u.UserID == approval.ApprovedByUserID);
            approvedBy = approver != null ? $"{approver.Firstname} {approver.Lastname}".Trim() : null;
        }

        return new UnitLimitDto
        {
            MaxUnits = max,
            CurrentUnits = currentUnits,
            RetakeUnits = retakeUnits,
            RetakesOutsideLimit = isSummer,
            CurriculumUnits = curriculumUnits,
            IsGraduating = isGraduating,
            IsSummer = isSummer,
            Rule = rule,
            OverloadReason = approval?.Reason,
            OverloadApprovedBy = approval != null ? (approvedBy ?? "Unknown staff") : null,
            OverloadApprovedAt = approval?.ApprovedAt
        };
    }

    /// <summary>Subjects the student failed in another term and hasn't passed or been credited since: a load of one is a retake.</summary>
    private async Task<HashSet<Guid>> FailedBeforeSubjectIdsAsync(Guid userId, Guid termId)
    {
        var attempts = await _context.StudyLoads
            .AsNoTracking()
            .Where(sl => sl.UserID == userId && sl.Class != null && sl.Class.TermID != termId && sl.LoadStatus == StudyLoadStatus.Enrolled)
            .Select(sl => new
            {
                sl.Class!.SubjectID,
                Remarks = _context.Grades.Where(g => g.StudyLoadID == sl.StudyLoadID).Select(g => (int?)g.Remarks).FirstOrDefault()
            })
            .ToListAsync();
        var passed = attempts.Where(a => a.Remarks == 1).Select(a => a.SubjectID).ToHashSet();
        var credited = await _context.CreditedSubjects.AsNoTracking()
            .Where(c => c.UserID == userId && c.CreditedUnits >= c.Subject!.LecUnits + c.Subject.LabUnits)
            .Select(c => c.SubjectID).ToListAsync();
        passed.UnionWith(credited);

        // Expand to every row meaning the same subject. Callers test this set against the
        // SubjectID of the load being enrolled now, which comes from the student's current
        // curriculum, while the failure that makes it a retake was recorded against whichever
        // row the import used. Without this a genuine retake is not recognised as one, and in
        // summer it is charged against the unit cap instead of being exempt from it.
        var expanded = new HashSet<Guid>();
        foreach (var subjectId in attempts.Where(a => a.Remarks == 2).Select(a => a.SubjectID).Distinct())
        {
            var equivalents = await EquivalentSubjectIdsAsync(subjectId);
            if (equivalents.Overlaps(passed)) continue;   // passed later under any curriculum
            expanded.UnionWith(equivalents);
        }
        return expanded;
    }

    internal enum SubjectCompletionStatus
    {
        Passed,
        Failed,
        InProgress,
        DroppedOrWithdrawn,
        NeverTaken
    }

    private class SubjectSatisfactionResult
    {
        public SubjectCompletionStatus Status { get; set; }
        public decimal? LastGrade { get; set; }
        public string? LastGradeTerm { get; set; }
    }

    public async Task<List<EnrollmentValidationFinding>> ValidateEnrollmentRulesAsync(Guid userId, Guid classId, Guid termId)
    {
        var targetClass = await _context.Classes
            .AsNoTracking()
            .Include(c => c.Subject)
            .FirstOrDefaultAsync(c => c.ClassID == classId);

        if (targetClass == null)
        {
            throw new KeyNotFoundException($"Class with ID '{classId}' was not found.");
        }

        var subjectId = targetClass.SubjectID;
        var subjectCode = targetClass.Subject?.SubjectCode ?? "Unknown";
        var subjectTitle = targetClass.Subject?.SubjectTitle ?? "Unknown";
        var findings = new List<EnrollmentValidationFinding>();

        // ── 1. ALREADY_PASSED Check ──────────────────────────────────────
        var subjectResult = await HasSatisfiedSubjectAsync(userId, subjectId);
        if (subjectResult.Status == SubjectCompletionStatus.Passed)
        {
            findings.Add(new EnrollmentValidationFinding
            {
                Code = EnrollmentRuleCodes.AlreadyPassed,
                Message = $"Student has already passed this subject: {subjectCode} - {subjectTitle}",
                SubjectId = subjectId,
                SubjectCode = subjectCode
            });
        }

        // ── 2. SAME_SUBJECT_THIS_TERM Check ──────────────────────────────
        bool sameSubjectThisTerm = await _context.StudyLoads
            .AsNoTracking()
            .AnyAsync(sl => sl.UserID == userId &&
                            (sl.LoadStatus == StudyLoadStatus.Enrolled || sl.LoadStatus == StudyLoadStatus.Pending) &&
                            sl.Class != null &&
                            sl.Class.TermID == termId &&
                            sl.Class.SubjectID == subjectId);

        if (sameSubjectThisTerm)
        {
            findings.Add(new EnrollmentValidationFinding
            {
                Code = EnrollmentRuleCodes.SameSubjectThisTerm,
                Message = $"Student already has an active or pending enrollment for this subject in the current term: {subjectCode} - {subjectTitle}",
                SubjectId = subjectId,
                SubjectCode = subjectCode,
                // The same subject twice in one term is never right, so Force cannot do it.
                CanForce = false
            });
        }

        // ── 3. Direct Prerequisite Checks ────────────────────────────────
        var prereqs = await _context.SubjectPrerequisites
            .AsNoTracking()
            .Include(sp => sp.PrerequisiteSubject)
            .Where(sp => sp.SubjectID == subjectId && sp.RequisiteType == RequisiteTypeConstants.Prerequisite)
            .ToListAsync();

        foreach (var sp in prereqs)
        {
            var pCode = sp.PrerequisiteSubject?.SubjectCode ?? "Unknown";
            var pTitle = sp.PrerequisiteSubject?.SubjectTitle ?? "Unknown";

            var prereqResult = await HasSatisfiedSubjectAsync(userId, sp.PrerequisiteSubjectID);
            switch (prereqResult.Status)
            {
                case SubjectCompletionStatus.Passed:
                    break;

                case SubjectCompletionStatus.NeverTaken:
                    findings.Add(new EnrollmentValidationFinding
                    {
                        Code = EnrollmentRuleCodes.PrerequisiteNotTaken,
                        Message = $"Prerequisite not met: {pCode} - {pTitle} (never taken)",
                        SubjectId = sp.PrerequisiteSubjectID,
                        SubjectCode = pCode
                    });
                    break;

                case SubjectCompletionStatus.Failed:
                    string? gradeStr = prereqResult.LastGrade.HasValue
                        ? prereqResult.LastGrade.Value.ToString("0.0#")
                        : null;
                    string failedMsg = gradeStr != null
                        ? $"Prerequisite not met: {pCode} - {pTitle} (failed, last grade {gradeStr})"
                        : $"Prerequisite not met: {pCode} - {pTitle} (failed)";
                    findings.Add(new EnrollmentValidationFinding
                    {
                        Code = EnrollmentRuleCodes.PrerequisiteFailed,
                        Message = failedMsg,
                        SubjectId = sp.PrerequisiteSubjectID,
                        SubjectCode = pCode
                    });
                    break;

                case SubjectCompletionStatus.InProgress:
                    findings.Add(new EnrollmentValidationFinding
                    {
                        Code = EnrollmentRuleCodes.PrerequisiteInProgress,
                        Message = $"Prerequisite not met: {pCode} - {pTitle} (grade not yet encoded)",
                        SubjectId = sp.PrerequisiteSubjectID,
                        SubjectCode = pCode
                    });
                    break;

                case SubjectCompletionStatus.DroppedOrWithdrawn:
                    findings.Add(new EnrollmentValidationFinding
                    {
                        Code = EnrollmentRuleCodes.PrerequisiteDropped,
                        Message = $"Prerequisite not met: {pCode} - {pTitle} (dropped or withdrawn)",
                        SubjectId = sp.PrerequisiteSubjectID,
                        SubjectCode = pCode
                    });
                    break;
            }
        }

        // ── 4. Standing Requirement Check ────────────────────────────────
        if (targetClass.Subject?.StandingYear.HasValue == true)
        {
            var userDetails = await _context.UserDetails
                .AsNoTracking()
                .FirstOrDefaultAsync(ud => ud.UserID == userId);

            if (userDetails == null || !userDetails.YearLevel.HasValue)
            {
                findings.Add(new EnrollmentValidationFinding
                {
                    Code = EnrollmentRuleCodes.YearLevelNotSet,
                    Message = $"Student year level is not set: {subjectCode} - {subjectTitle} requires Year {targetClass.Subject.StandingYear.Value} standing",
                    SubjectId = subjectId,
                    SubjectCode = subjectCode,
                    CanForce = false
                });
            }
            else if (userDetails.YearLevel.Value < targetClass.Subject.StandingYear.Value)
            {
                findings.Add(new EnrollmentValidationFinding
                {
                    Code = EnrollmentRuleCodes.StandingYearRequired,
                    Message = $"Standing requirement not met: {subjectCode} - {subjectTitle} requires Year {targetClass.Subject.StandingYear.Value} standing (student is Year {userDetails.YearLevel.Value})",
                    SubjectId = subjectId,
                    SubjectCode = subjectCode,
                    CanForce = true
                });
            }
        }

        return findings;
    }

    /// <summary>
    /// The pass/fail rule for one subject, given whether it is credited and the student's study loads of it
    /// (load status and final-grade remarks). Pending and Rejected loads are not evidence; a pass anywhere wins.
    /// </summary>
    internal static SubjectCompletionStatus ClassifyAttempts(bool credited, IEnumerable<(int LoadStatus, int? Remarks)> attempts)
    {
        if (credited) return SubjectCompletionStatus.Passed;

        var counted = attempts
            .Where(a => a.LoadStatus != StudyLoadStatus.Pending && a.LoadStatus != StudyLoadStatus.Rejected)
            .ToList();
        if (counted.Any(a => a.LoadStatus == StudyLoadStatus.Enrolled && a.Remarks == 1)) return SubjectCompletionStatus.Passed;
        if (counted.Any(a => a.LoadStatus == StudyLoadStatus.Enrolled && a.Remarks is not (1 or 2))) return SubjectCompletionStatus.InProgress;
        if (counted.Any(a => a.LoadStatus == StudyLoadStatus.Enrolled && a.Remarks == 2)) return SubjectCompletionStatus.Failed;
        if (counted.Any(a => a.LoadStatus == StudyLoadStatus.Dropped || a.LoadStatus == StudyLoadStatus.Withdrawn))
            return SubjectCompletionStatus.DroppedOrWithdrawn;
        return SubjectCompletionStatus.NeverTaken;
    }

    /// <summary>
    /// Every Subject row that means the same subject as this one: same program, same code once
    /// punctuation and spacing are stripped.
    ///
    /// Subjects are stored per curriculum, so "IT 101" in the 2019 curriculum and "IT 101" in
    /// the 2024 one are two rows with different SubjectIDs. A student's grade is attached to
    /// whichever row the Excel import resolved -- often not the row in the curriculum they are
    /// on now -- while the study load builder only offers rows from their current curriculum.
    /// Asking "has she passed THIS SubjectID?" therefore answered no for a subject she had
    /// passed, and the builder offered it again as a back subject.
    ///
    /// Scoped to the program on purpose. Two programs may both use a code like "NSTP 01" for
    /// genuinely different subjects, and merging those would hide a subject a student still
    /// owes. Within one program the same code is the same subject.
    ///
    /// Built once per request and kept: the proposed-block builder calls this for every subject
    /// in the curriculum, and the service is registered scoped.
    /// </summary>
    private Dictionary<Guid, HashSet<Guid>>? _equivalentSubjectIds;

    private async Task<HashSet<Guid>> EquivalentSubjectIdsAsync(Guid subjectId)
    {
        if (_equivalentSubjectIds is null)
        {
            var all = await _context.Subjects
                .AsNoTracking()
                .Select(s => new { s.SubjectID, s.ProgramID, s.SubjectCode })
                .ToListAsync();

            var byProgramAndCode = all
                .GroupBy(s => (s.ProgramID, Code: SubjectCodes.Key(s.SubjectCode)))
                .ToDictionary(g => g.Key, g => g.Select(s => s.SubjectID).ToHashSet());

            _equivalentSubjectIds = all.ToDictionary(
                s => s.SubjectID,
                s => byProgramAndCode[(s.ProgramID, SubjectCodes.Key(s.SubjectCode))]);
        }

        // A subject that is somehow not in the table still answers for itself, so a missing
        // row degrades to the old behaviour rather than matching nothing at all.
        return _equivalentSubjectIds.TryGetValue(subjectId, out var set)
            ? set
            : new HashSet<Guid> { subjectId };
    }

    private async Task<SubjectSatisfactionResult> HasSatisfiedSubjectAsync(Guid userId, Guid subjectId)
    {
        // Match the subject by what it IS, not by which curriculum's row was asked about.
        var subjectIds = await EquivalentSubjectIdsAsync(subjectId);

        // A subject credited from another school with its full units counts as passed; a partial credit does not.
        if (await _context.CreditedSubjects.AnyAsync(c => c.UserID == userId && subjectIds.Contains(c.SubjectID) &&
                                                          c.CreditedUnits >= c.Subject!.LecUnits + c.Subject.LabUnits))
        {
            return new SubjectSatisfactionResult { Status = SubjectCompletionStatus.Passed };
        }

        var loads = await _context.StudyLoads
            .AsNoTracking()
            .Include(sl => sl.Class)
                .ThenInclude(c => c!.Term)
            .Where(sl => sl.UserID == userId && sl.Class != null && subjectIds.Contains(sl.Class.SubjectID))
            .ToListAsync();

        if (loads.Count == 0)
        {
            return new SubjectSatisfactionResult { Status = SubjectCompletionStatus.NeverTaken };
        }

        var loadIds = loads.Select(sl => sl.StudyLoadID).ToList();
        var grades = await _context.Grades
            .AsNoTracking()
            .Where(g => loadIds.Contains(g.StudyLoadID))
            .ToListAsync();
        var gradeMap = grades.ToDictionary(g => g.StudyLoadID);

        // Only StudyLoads with LoadStatus == Enrolled count as evidence.
        // A Pending load is NOT evidence. Dropped and Withdrawn loads are NOT evidence.
        // A Rejected proposal is NOT evidence anywhere (must not count as dropped, failed, or taken).
        var nonPendingLoads = loads.Where(sl => sl.LoadStatus != StudyLoadStatus.Pending && sl.LoadStatus != StudyLoadStatus.Rejected).ToList();
        if (nonPendingLoads.Count == 0)
        {
            return new SubjectSatisfactionResult { Status = SubjectCompletionStatus.NeverTaken };
        }

        // 1. Check if student passed on an Enrolled load anywhere ("a Passed grade anywhere clears earlier Failed ones")
        bool hasPassed = nonPendingLoads.Any(sl =>
            sl.LoadStatus == StudyLoadStatus.Enrolled &&
            gradeMap.TryGetValue(sl.StudyLoadID, out var g) &&
            g.Remarks == 1);

        if (hasPassed)
        {
            return new SubjectSatisfactionResult { Status = SubjectCompletionStatus.Passed };
        }

        // 2. Check if the subject is currently in progress: student has an Enrolled load with no final grade
        bool hasInProgress = nonPendingLoads.Any(sl =>
            sl.LoadStatus == StudyLoadStatus.Enrolled &&
            (!gradeMap.TryGetValue(sl.StudyLoadID, out var g) || !g.Remarks.HasValue || (g.Remarks != 1 && g.Remarks != 2)));

        if (hasInProgress)
        {
            return new SubjectSatisfactionResult { Status = SubjectCompletionStatus.InProgress };
        }

        // 3. Check for Failed grade on an Enrolled load
        var failedLoads = nonPendingLoads
            .Where(sl => sl.LoadStatus == StudyLoadStatus.Enrolled &&
                         gradeMap.TryGetValue(sl.StudyLoadID, out var g) &&
                         g.Remarks == 2)
            .OrderByDescending(sl => sl.Class?.Term?.SchoolYear)
            .ThenByDescending(sl => sl.Class?.Term?.Semester)
            .ThenByDescending(sl => sl.CreatedAt)
            .ToList();

        if (failedLoads.Count > 0)
        {
            var latestLoad = failedLoads[0];
            var latestGrade = gradeMap[latestLoad.StudyLoadID];
            string? termLabel = latestLoad.Class?.Term != null
                ? TermLabel.Format(latestLoad.Class.Term.SchoolYear, latestLoad.Class.Term.Semester)
                : null;

            return new SubjectSatisfactionResult
            {
                Status = SubjectCompletionStatus.Failed,
                LastGrade = latestGrade.FinalGrade,
                LastGradeTerm = termLabel
            };
        }

        // 4. Check if student only has Dropped or Withdrawn loads
        bool hasDroppedOrWithdrawn = nonPendingLoads.Any(sl =>
            sl.LoadStatus == StudyLoadStatus.Dropped || sl.LoadStatus == StudyLoadStatus.Withdrawn);

        if (hasDroppedOrWithdrawn)
        {
            return new SubjectSatisfactionResult { Status = SubjectCompletionStatus.DroppedOrWithdrawn };
        }

        return new SubjectSatisfactionResult { Status = SubjectCompletionStatus.NeverTaken };
    }

    public async Task<StudyLoadResponseDto> UpdateStatusAsync(Guid studyLoadId, int newStatus, int? callerRole = null)
    {
        if (!StudyLoadStatus.IsValid(newStatus))
        {
            throw new ArgumentException($"Invalid LoadStatus '{newStatus}'.");
        }

        if (newStatus == StudyLoadStatus.Pending)
        {
            throw new InvalidOperationException("Pending status cannot be set via this endpoint.");
        }

        var studyLoad = await _studyLoadRepository.GetByIdAsync(studyLoadId);
        if (studyLoad == null)
        {
            throw new KeyNotFoundException($"StudyLoad with ID '{studyLoadId}' was not found.");
        }

        var oldStatus = studyLoad.LoadStatus;

        if (newStatus == StudyLoadStatus.Rejected && oldStatus != StudyLoadStatus.Pending)
        {
            throw new InvalidOperationException($"Only Pending study loads can be marked as Rejected. Current status is '{StudyLoadStatus.GetDisplayText(oldStatus)}'.");
        }

        // Pending becomes Enrolled only through Finalize, which checks it first; a rejected
        // subject is added back from the builder. This endpoint checked neither.
        if (newStatus == StudyLoadStatus.Enrolled && oldStatus == StudyLoadStatus.Pending)
        {
            throw new InvalidOperationException("A pending subject is enrolled by finalizing it. Use Finalize.");
        }
        if (newStatus == StudyLoadStatus.Enrolled && oldStatus == StudyLoadStatus.Rejected)
        {
            throw new InvalidOperationException("A rejected subject is added back from the Study-Load Builder.");
        }

        await using var transaction = _context.Database.IsRelational() ? await _context.Database.BeginTransactionAsync() : null;
        await LockStudentAsync(studyLoad.UserID);

        // Re-enrolling a dropped or withdrawn subject puts it back on the load, so it gets the
        // same checks as adding it: not twice in the term, and no clash with the rest.
        if (newStatus == StudyLoadStatus.Enrolled && oldStatus != StudyLoadStatus.Enrolled && studyLoad.Class != null)
        {
            var code = studyLoad.Class.Subject?.SubjectCode ?? "This subject";
            var active = await _studyLoadRepository.GetActiveByUserAndTermAsync(studyLoad.UserID, studyLoad.Class.TermID);
            active = active.Where(l => l.StudyLoadID != studyLoadId).ToList();
            if (active.Any(l => l.Class?.SubjectID == studyLoad.Class.SubjectID))
            {
                throw new InvalidOperationException($"{code} is already on the student's load this term, in another section. It cannot be re-enrolled as well.");
            }
            var clashes = await FindScheduleConflictsAsync(studyLoad.ClassID, active.Select(l => l.ClassID));
            if (clashes.Count > 0)
            {
                throw new InvalidOperationException($"{code} cannot be re-enrolled. {string.Join("; ", clashes.Select(c => c.Message))}. Drop the other subject first, or add {code} again from the Study-Load Builder with Force.");
            }
        }

        // Tracked since it was read, so only the status is written; Update() would write back the
        // class and its schedules as read, undoing a colleague's change made since.
        studyLoad.LoadStatus = newStatus;
        if (_context.Entry(studyLoad).State == EntityState.Detached)
        {
            await _studyLoadRepository.UpdateAsync(studyLoad);
        }
        else
        {
            await _context.SaveChangesAsync();
        }

        if (transaction != null) await transaction.CommitAsync();

        var updated = await _studyLoadRepository.GetByIdAsync(studyLoadId);
        int effectiveRole = callerRole ?? RoleUtils.Registrar;
        return await MapToDtoAsync(updated!, callerRole: effectiveRole);
    }

    /// <summary>
    /// The student's year level right now, to be stamped onto a load as it is created.
    ///
    /// <para>
    /// Null when the student has no year level on file, which is left as null rather than
    /// defaulted to 1: a guessed first year printed on an enrollment record is a wrong answer
    /// that looks like a right one, where a blank sends somebody to check.
    /// </para>
    /// </summary>
    private async Task<int?> GetCurrentYearLevelAsync(Guid userId)
    {
        return await _context.UserDetails
            .AsNoTracking()
            .Where(u => u.UserID == userId)
            .Select(u => u.YearLevel)
            .FirstOrDefaultAsync();
    }

    /// <summary>
    /// Adding a rejected subject back creates a new load and keeps the rejected one, so the same
    /// subject would be listed twice. A rejection is listed only while it is the latest word on
    /// its subject; the row itself stays in the database and the activity log.
    /// </summary>
    private static List<StudyLoad> WithoutSupersededRejections(List<StudyLoad> loads) =>
        loads.Where(sl => sl.LoadStatus != StudyLoadStatus.Rejected ||
                          !loads.Any(other => other.StudyLoadID != sl.StudyLoadID &&
                                              other.Class?.SubjectID == sl.Class?.SubjectID &&
                                              (other.LoadStatus != StudyLoadStatus.Rejected || other.CreatedAt > sl.CreatedAt)))
            .ToList();

    public async Task<List<StudyLoadResponseDto>> GetByStudentAsync(Guid userId, Guid termId, bool isStudentCaller = false, int? callerRole = null)
    {
        var loads = WithoutSupersededRejections(await _studyLoadRepository.GetByUserAndTermAsync(userId, termId));
        var result = new List<StudyLoadResponseDto>();

        var ud = await _context.UserDetails.AsNoTracking().FirstOrDefaultAsync(u => u.UserID == userId);

        int effectiveRole;
        if (callerRole.HasValue)
        {
            effectiveRole = callerRole.Value;
        }
        else if (isStudentCaller)
        {
            effectiveRole = RoleUtils.Student;
        }
        else
        {
            effectiveRole = RoleUtils.Registrar;
        }

        bool? hasLrn = null;
        string? lrn = null;

        if (effectiveRole == RoleUtils.Teacher)
        {
            hasLrn = null;
            lrn = null;
        }
        else if (effectiveRole == RoleUtils.Registrar || effectiveRole == RoleUtils.Admin || effectiveRole == RoleUtils.CollegeHead)
        {
            hasLrn = !string.IsNullOrWhiteSpace(ud?.LRN);
            lrn = ud?.LRN;
        }
        else if (effectiveRole == RoleUtils.ProgramHead || effectiveRole == RoleUtils.Student)
        {
            hasLrn = !string.IsNullOrWhiteSpace(ud?.LRN);
            lrn = null;
        }

        foreach (var sl in loads)
        {
            result.Add(await MapToDtoAsync(sl, callerRole: effectiveRole, hasLrn: hasLrn, lrn: lrn));
        }

        return result;
    }

    public async Task<List<StudyLoadResponseDto>> GetByClassAsync(Guid classId, bool excludePending = false, int? callerRole = null)
    {
        var loads = await _studyLoadRepository.GetByClassIdAsync(classId);
        // Rosters hide Rejected loads by default across all views (Teacher, Registrar, Program Head, etc.)
        loads = loads.Where(sl => sl.LoadStatus != StudyLoadStatus.Rejected).ToList();
        if (excludePending)
        {
            loads = loads.Where(sl => sl.LoadStatus != StudyLoadStatus.Pending).ToList();
        }
        var result = new List<StudyLoadResponseDto>();

        var userIds = loads.Select(sl => sl.UserID).Distinct().ToList();
        var userDetailsList = await _context.UserDetails
            .AsNoTracking()
            .Where(ud => userIds.Contains(ud.UserID))
            .ToListAsync();
        var userDetailsMap = userDetailsList.ToDictionary(ud => ud.UserID);

        int effectiveRole;
        if (callerRole.HasValue)
        {
            effectiveRole = callerRole.Value;
        }
        else if (excludePending)
        {
            effectiveRole = RoleUtils.Teacher;
        }
        else
        {
            effectiveRole = RoleUtils.Registrar;
        }

        foreach (var sl in loads)
        {
            string? studentName = null;
            bool? studentHasLrn = null;
            string? studentLrn = null;

            if (userDetailsMap.TryGetValue(sl.UserID, out var ud))
            {
                if (!string.IsNullOrWhiteSpace(ud.Firstname) || !string.IsNullOrWhiteSpace(ud.Lastname))
                {
                    studentName = $"{ud.Firstname} {ud.Lastname}".Trim();
                }

                if (effectiveRole == RoleUtils.Teacher)
                {
                    studentHasLrn = null;
                    studentLrn = null;
                }
                else if (effectiveRole == RoleUtils.Registrar || effectiveRole == RoleUtils.Admin || effectiveRole == RoleUtils.CollegeHead)
                {
                    studentHasLrn = !string.IsNullOrWhiteSpace(ud.LRN);
                    studentLrn = ud.LRN;
                }
                else if (effectiveRole == RoleUtils.ProgramHead || effectiveRole == RoleUtils.Student)
                {
                    studentHasLrn = !string.IsNullOrWhiteSpace(ud.LRN);
                    studentLrn = null;
                }
            }
            else if (sl.User != null && !string.IsNullOrWhiteSpace(sl.User.Email))
            {
                studentName = sl.User.Email;
            }

            result.Add(await MapToDtoAsync(sl, studentName, callerRole: effectiveRole, hasLrn: studentHasLrn, lrn: studentLrn));
        }

        return result;
    }

    // ── Helper Methods ─────────────────────────────────────────────────
    private async Task<StudyLoadResponseDto> MapToDtoAsync(StudyLoad sl, string? studentName = null, int? callerRole = null, bool? hasLrn = null, string? lrn = null)
    {
        string? teacherName = null;
        if (sl.Class != null && sl.Class.UserID.HasValue)
        {
            teacherName = await ResolveTeacherNameAsync(sl.Class.UserID.Value);
        }

        string termLabel = "N/A";
        if (sl.Class?.Term != null)
        {
            termLabel = TermLabel.Format(sl.Class.Term.SchoolYear, sl.Class.Term.Semester);
        }

        decimal units = 0;
        if (sl.Class?.Subject != null)
        {
            units = sl.Class.Subject.LecUnits + sl.Class.Subject.LabUnits;
        }

        var schedules = sl.Class?.ClassSchedules?
            .Select(s => new ClassScheduleItemDto
            {
                ScheduleId = s.ScheduleID,
                ClassId = s.ClassID,
                DaysOfWeek = s.DaysOfWeek,
                StartTime = s.StartTime,
                EndTime = s.EndTime,
                Room = s.Room
            })
            .ToList() ?? new List<ClassScheduleItemDto>();

        var dto = new StudyLoadResponseDto
        {
            StudyLoadId = sl.StudyLoadID,
            ClassId = sl.ClassID,
            StudentUserId = sl.UserID,
            StudentName = studentName,
            SubjectCode = sl.Class?.Subject?.SubjectCode ?? "N/A",
            SubjectTitle = sl.Class?.Subject?.SubjectTitle ?? "N/A",
            Units = units,
            ClassName = sl.Class?.ClassName ?? "N/A",
            TeacherName = teacherName,
            LoadStatus = FormatLoadStatus(sl.LoadStatus),
            TermLabel = termLabel,
            Schedules = schedules,
            IsForced = sl.IsForced,
            ForcedByUserID = sl.ForcedByUserID,
            ForcedReason = sl.ForcedReason,
            HasLrn = hasLrn,
            LRN = lrn
        };

        dto.ApplyForceAuditMask(callerRole);
        return dto;
    }

    private async Task<string?> ResolveTeacherNameAsync(Guid? teacherUserId)
    {
        if (!teacherUserId.HasValue) return null;

        var userDetails = await _context.UserDetails
            .AsNoTracking()
            .FirstOrDefaultAsync(u => u.UserID == teacherUserId.Value);

        if (userDetails != null)
        {
            return $"{userDetails.Firstname} {userDetails.Lastname}".Trim();
        }

        var user = await _context.Users
            .AsNoTracking()
            .FirstOrDefaultAsync(u => u.UserID == teacherUserId.Value);

        return user?.Email;
    }

    private async Task ValidatePriorTermClearanceAsync(Guid userId, Guid enrollingTermId)
    {
        var enrolling = await _context.AcademicTerms.AsNoTracking().FirstOrDefaultAsync(t => t.TermID == enrollingTermId);
        var otherTerms = await _context.StudyLoads
            .AsNoTracking()
            .Where(sl => sl.UserID == userId && sl.LoadStatus == StudyLoadStatus.Enrolled && sl.Class != null && sl.Class.TermID != enrollingTermId)
            .Select(sl => sl.Class!.Term)
            .Where(t => t != null)
            .Distinct()
            .ToListAsync();

        // Only an earlier term can hold up enrollment; a late add to the current term must not trip on a later one.
        var priorTerm = otherTerms
            .Where(t => enrolling == null || IsEarlier(t!, enrolling))
            .OrderByDescending(t => t!.SchoolYear, StringComparer.Ordinal)
            .ThenByDescending(t => t!.Semester)
            .FirstOrDefault();

        if (priorTerm != null)
        {
            bool isCleared = await _clearanceService.IsClearedAsync(userId, priorTerm.TermID);
            if (!isCleared)
            {
                string termLabel = TermLabel.Format(priorTerm.SchoolYear, priorTerm.Semester);
                throw new InvalidOperationException($"Cannot enroll: student has an unresolved clearance hold for {termLabel}.");
            }
        }
    }

    private static bool IsEarlier(AcademicTerm a, AcademicTerm b)
    {
        int year = string.CompareOrdinal(a.SchoolYear, b.SchoolYear);
        return year != 0 ? year < 0 : a.Semester < b.Semester;
    }

    private async Task<string> FormatClassScheduleAsync(Guid classId)
    {
        var schedules = await _context.ClassSchedules
            .AsNoTracking()
            .Where(cs => cs.ClassID == classId)
            .ToListAsync();

        if (schedules.Count == 0)
        {
            return "TBA";
        }

        return string.Join("; ", schedules.Select(s => $"{s.DaysOfWeek} {s.StartTime:HH:mm}-{s.EndTime:HH:mm} ({s.Room})"));
    }

    private static string FormatLoadStatus(int status)
    {
        return StudyLoadStatus.GetDisplayText(status);
    }

    /// <summary>
    /// Makes two staff saving the same student's load wait for each other, so both cannot pass the
    /// "already on the load" check before either has saved. Held until the transaction ends; does
    /// nothing outside one, or on the in-memory test database.
    /// </summary>
    private async Task LockStudentAsync(Guid userId)
    {
        if (_context.Database.IsNpgsql() && _context.Database.CurrentTransaction != null)
        {
            await _context.Database.ExecuteSqlInterpolatedAsync(
                $"SELECT pg_advisory_xact_lock(hashtextextended({userId.ToString()}, 0))");
        }
    }

    /// <summary>
    /// Corequisites of <paramref name="target"/>'s subject the student has neither passed nor
    /// taken: not on the load this term, not in <paramref name="alsoTaking"/>, not in progress.
    /// Forceable, like a missing prerequisite.
    /// </summary>
    private async Task<List<EnrollmentValidationFinding>> FindMissingCorequisitesAsync(
        Guid userId, Class target, Guid termId, IEnumerable<Guid> alsoTaking)
    {
        var coreqs = await _context.SubjectPrerequisites
            .AsNoTracking()
            .Include(sp => sp.PrerequisiteSubject)
            .Where(sp => sp.SubjectID == target.SubjectID && sp.RequisiteType == RequisiteTypeConstants.Corequisite)
            .ToListAsync();
        if (coreqs.Count == 0) return new();

        var taking = (await _context.StudyLoads
                .AsNoTracking()
                .Where(sl => sl.UserID == userId && sl.Class != null && sl.Class.TermID == termId &&
                             (sl.LoadStatus == StudyLoadStatus.Enrolled || sl.LoadStatus == StudyLoadStatus.Pending))
                .Select(sl => sl.Class!.SubjectID)
                .ToListAsync())
            .Concat(alsoTaking)
            .ToHashSet();

        var missing = new List<EnrollmentValidationFinding>();
        foreach (var sp in coreqs)
        {
            if ((await EquivalentSubjectIdsAsync(sp.PrerequisiteSubjectID)).Overlaps(taking)) continue;
            var status = (await HasSatisfiedSubjectAsync(userId, sp.PrerequisiteSubjectID)).Status;
            if (status is SubjectCompletionStatus.Passed or SubjectCompletionStatus.InProgress) continue;

            var pCode = sp.PrerequisiteSubject?.SubjectCode ?? "Unknown";
            missing.Add(new EnrollmentValidationFinding
            {
                Code = EnrollmentRuleCodes.CorequisiteMissing,
                Message = $"Corequisite not taken: {pCode} - {sp.PrerequisiteSubject?.SubjectTitle ?? "Unknown"} is taken with {target.Subject?.SubjectCode ?? "this subject"}, or passed before it",
                SubjectId = sp.PrerequisiteSubjectID,
                SubjectCode = pCode
            });
        }
        return missing;
    }

    /// <summary>
    /// The meetings of <paramref name="classId"/> that clash with one of <paramref name="otherClassIds"/>.
    /// Every way a subject gets onto a study load checks this: adding one, adding several, finalizing.
    /// </summary>
    private async Task<List<(Guid OtherClassId, string Message)>> FindScheduleConflictsAsync(Guid classId, IEnumerable<Guid> otherClassIds)
    {
        var otherIds = otherClassIds.Where(id => id != classId).ToHashSet();
        var ids = otherIds.Append(classId).ToList();
        var schedules = await _context.ClassSchedules
            .AsNoTracking()
            .Include(cs => cs.Class)
                .ThenInclude(c => c!.Subject)
            .Where(cs => ids.Contains(cs.ClassID))
            .ToListAsync();

        return (from mine in schedules.Where(s => s.ClassID == classId)
                from other in schedules.Where(s => s.ClassID != classId)
                where ClassDays.Clash(mine, other)
                select (other.ClassID,
                    $"Schedule conflict with {other.Class?.Subject?.SubjectCode ?? "Unknown"} ({ClassDays.Describe(other)})"))
            .ToList();
    }

    public async Task<FinalizeStudyLoadsResponseDto> FinalizeBatchAsync(FinalizeStudyLoadsRequestDto dto, Guid callerUserId, int? callerRole = null)
    {
        int effectiveRole = callerRole ?? RoleUtils.Registrar;
        if (effectiveRole != RoleUtils.Registrar && effectiveRole != RoleUtils.Admin)
        {
            throw new UnauthorizedAccessException("Access denied. Only Registrar and Admin can finalize study loads.");
        }

        var user = await _context.Users.FindAsync(dto.UserId);
        if (user == null)
        {
            throw new KeyNotFoundException($"User with ID '{dto.UserId}' was not found.");
        }

        var term = await _context.AcademicTerms.FindAsync(dto.TermId);
        if (term == null)
        {
            throw new KeyNotFoundException($"AcademicTerm with ID '{dto.TermId}' was not found.");
        }

        // Checked and saved in one transaction, with the student locked, so nothing is added between.
        await using var transaction = _context.Database.IsRelational() ? await _context.Database.BeginTransactionAsync() : null;
        await LockStudentAsync(dto.UserId);

        List<StudyLoad> selectedLoads;
        if (dto.StudyLoadIds != null && dto.StudyLoadIds.Count > 0)
        {
            selectedLoads = await _context.StudyLoads
                .Include(sl => sl.Class)
                    .ThenInclude(c => c!.Subject)
                .Include(sl => sl.Class)
                    .ThenInclude(c => c!.Term)
                .Include(sl => sl.Class)
                    .ThenInclude(c => c!.ClassSchedules)
                .Where(sl => dto.StudyLoadIds.Contains(sl.StudyLoadID) && sl.UserID == dto.UserId)
                .ToListAsync();

            if (selectedLoads.Count != dto.StudyLoadIds.Count)
            {
                throw new KeyNotFoundException("One or more specified study loads were not found for this student.");
            }

            foreach (var sl in selectedLoads)
            {
                if (sl.Class?.TermID != dto.TermId)
                {
                    throw new ArgumentException($"Study load '{sl.StudyLoadID}' belongs to a different term.");
                }
                if (sl.LoadStatus != StudyLoadStatus.Pending)
                {
                    throw new InvalidOperationException($"Only Pending study loads can be finalized. StudyLoad '{sl.StudyLoadID}' has status '{StudyLoadStatus.GetDisplayText(sl.LoadStatus)}'.");
                }
            }
        }
        else
        {
            selectedLoads = await _context.StudyLoads
                .Include(sl => sl.Class)
                    .ThenInclude(c => c!.Subject)
                .Include(sl => sl.Class)
                    .ThenInclude(c => c!.Term)
                .Include(sl => sl.Class)
                    .ThenInclude(c => c!.ClassSchedules)
                .Where(sl => sl.UserID == dto.UserId && sl.Class != null && sl.Class.TermID == dto.TermId && sl.LoadStatus == StudyLoadStatus.Pending)
                .ToListAsync();
        }

        if (selectedLoads.Count == 0)
        {
            return new FinalizeStudyLoadsResponseDto
            {
                Success = true,
                FinalizedLoads = new List<StudyLoadResponseDto>(),
                Message = "No pending study loads to finalize."
            };
        }

        // Validate prior term clearance
        await ValidatePriorTermClearanceAsync(dto.UserId, dto.TermId);

        var allFindings = new List<EnrollmentValidationFinding>();
        var selectedIds = selectedLoads.Select(sl => sl.StudyLoadID).ToHashSet();

        // A load forced in with a written reason was already accepted, clash and all.
        var unforcedClassIds = (await _studyLoadRepository.GetActiveByUserAndTermAsync(dto.UserId, dto.TermId))
            .Where(l => !l.IsForced)
            .Select(l => l.ClassID).ToList();
        var reportedClashes = new HashSet<(Guid, Guid)>();

        // Two pending loads of one subject, both being finalized: the check below looks only at
        // loads outside the selection, so it let both through.
        foreach (var twice in selectedLoads.Where(sl => sl.Class != null).GroupBy(sl => sl.Class!.SubjectID).Where(g => g.Count() > 1))
        {
            var c = twice.First().Class!;
            allFindings.Add(new EnrollmentValidationFinding
            {
                Code = EnrollmentRuleCodes.SameSubjectThisTerm,
                Message = $"{c.Subject?.SubjectCode ?? "A subject"} is pending twice ({string.Join(", ", twice.Select(t => t.Class!.ClassName))}). Reject one, then finalize.",
                SubjectId = c.SubjectID,
                SubjectCode = c.Subject?.SubjectCode,
                CanForce = false
            });
        }

        foreach (var sl in selectedLoads)
        {
            if (sl.Class == null)
            {
                allFindings.Add(new EnrollmentValidationFinding
                {
                    Code = "CLASS_NOT_FOUND",
                    Message = "The class associated with this study load no longer exists.",
                    CanForce = false
                });
                continue;
            }

            // 1. ALREADY_PASSED check
            var subjectResult = await HasSatisfiedSubjectAsync(dto.UserId, sl.Class.SubjectID);
            if (subjectResult.Status == SubjectCompletionStatus.Passed)
            {
                allFindings.Add(new EnrollmentValidationFinding
                {
                    Code = EnrollmentRuleCodes.AlreadyPassed,
                    Message = $"Student has already passed this subject: {sl.Class.Subject?.SubjectCode ?? "Unknown"} - {sl.Class.Subject?.SubjectTitle ?? "Unknown"}",
                    SubjectId = sl.Class.SubjectID,
                    SubjectCode = sl.Class.Subject?.SubjectCode,
                    CanForce = false
                });
            }

            // 2. SAME_SUBJECT_THIS_TERM check (excluding loads currently being finalized)
            bool otherSameSubject = await _context.StudyLoads
                .AsNoTracking()
                .AnyAsync(other => other.UserID == dto.UserId &&
                                   !selectedIds.Contains(other.StudyLoadID) &&
                                   other.Class != null &&
                                   other.Class.TermID == dto.TermId &&
                                   other.Class.SubjectID == sl.Class.SubjectID &&
                                   (other.LoadStatus == StudyLoadStatus.Enrolled || other.LoadStatus == StudyLoadStatus.Pending));

            if (otherSameSubject)
            {
                allFindings.Add(new EnrollmentValidationFinding
                {
                    Code = EnrollmentRuleCodes.SameSubjectThisTerm,
                    Message = $"Student already has an active or pending enrollment for this subject in the current term: {sl.Class.Subject?.SubjectCode ?? "Unknown"} - {sl.Class.Subject?.SubjectTitle ?? "Unknown"}",
                    SubjectId = sl.Class.SubjectID,
                    SubjectCode = sl.Class.Subject?.SubjectCode,
                    CanForce = false
                });
            }

            // 3. Re-run rules for non-forced loads
            if (!sl.IsForced)
            {
                var loadFindings = await ValidateEnrollmentRulesAsync(dto.UserId, sl.ClassID, dto.TermId);
                foreach (var f in loadFindings)
                {
                    // Exclude ALREADY_PASSED and SAME_SUBJECT_THIS_TERM because evaluated without self-conflict above
                    if (f.Code == EnrollmentRuleCodes.AlreadyPassed || f.Code == EnrollmentRuleCodes.SameSubjectThisTerm)
                    {
                        continue;
                    }
                    allFindings.Add(f);
                }

                // 4. SCHEDULE_CONFLICT check. Two loads that clash are named once, not once each.
                foreach (var (otherClassId, message) in await FindScheduleConflictsAsync(sl.ClassID, unforcedClassIds))
                {
                    if (reportedClashes.Contains((otherClassId, sl.ClassID))) continue;
                    reportedClashes.Add((sl.ClassID, otherClassId));
                    allFindings.Add(new EnrollmentValidationFinding
                    {
                        Code = EnrollmentRuleCodes.ScheduleConflict,
                        Message = message,
                        SubjectId = sl.Class.SubjectID,
                        SubjectCode = sl.Class.Subject?.SubjectCode
                    });
                }
            }
        }

        if (allFindings.Count > 0)
        {
            return new FinalizeStudyLoadsResponseDto
            {
                Success = false,
                Findings = allFindings,
                Message = "Finalization blocked by enrollment rules."
            };
        }

        // All-or-nothing
        try
        {
            // The loads are tracked, so only the status is saved. Update() would also write back the
            // class, its teacher and schedules as read above, undoing a colleague's change made since.
            foreach (var sl in selectedLoads)
            {
                sl.LoadStatus = StudyLoadStatus.Enrolled;
            }
            await _context.SaveChangesAsync();

            // Call EnsureClearanceAsync once for the term
            await _clearanceService.EnsureClearanceAsync(dto.UserId, dto.TermId);

            if (transaction != null) await transaction.CommitAsync();

            _logger.LogInformation(
                "Study loads finalized: FinalizedBy={FinalizedBy}, StudentID={StudentId}, TermID={TermId}, Count={Count}",
                callerUserId, dto.UserId, dto.TermId, selectedLoads.Count);

            var finalizedDtos = new List<StudyLoadResponseDto>();
            foreach (var sl in selectedLoads)
            {
                finalizedDtos.Add(await MapToDtoAsync(sl, callerRole: effectiveRole));
            }

            return new FinalizeStudyLoadsResponseDto
            {
                Success = true,
                FinalizedLoads = finalizedDtos,
                Message = $"Successfully finalized {selectedLoads.Count} study load(s)."
            };
        }
        catch
        {
            if (transaction != null) await transaction.RollbackAsync();
            throw;
        }
    }

    public async Task<List<PendingStudyLoadSummaryDto>> GetPendingSummaryAsync(Guid? termId = null)
    {
        Guid resolvedTermId;
        if (termId.HasValue && termId.Value != Guid.Empty)
        {
            resolvedTermId = termId.Value;
        }
        else
        {
            var activeTerm = await _context.AcademicTerms.AsNoTracking().FirstOrDefaultAsync(t => t.IsActive);
            if (activeTerm == null)
            {
                return new List<PendingStudyLoadSummaryDto>();
            }
            resolvedTermId = activeTerm.TermID;
        }

        var pendingLoads = await _context.StudyLoads
            .AsNoTracking()
            .Include(sl => sl.Class)
                .ThenInclude(c => c!.Subject)
            .Where(sl => sl.LoadStatus == StudyLoadStatus.Pending &&
                         sl.Class != null &&
                         sl.Class.TermID == resolvedTermId)
            .ToListAsync();

        if (pendingLoads.Count == 0)
        {
            return new List<PendingStudyLoadSummaryDto>();
        }

        var userIds = pendingLoads.Select(sl => sl.UserID).Distinct().ToList();
        var userDetailsList = await _context.UserDetails
            .AsNoTracking()
            .Include(ud => ud.Program)
            .Where(ud => userIds.Contains(ud.UserID))
            .ToListAsync();
        var userDetailsMap = userDetailsList.ToDictionary(ud => ud.UserID);

        var grouped = pendingLoads.GroupBy(sl => sl.UserID);
        var result = new List<PendingStudyLoadSummaryDto>();

        foreach (var g in grouped)
        {
            userDetailsMap.TryGetValue(g.Key, out var ud);
            string fullName = ud != null ? $"{ud.Firstname} {ud.Lastname}".Trim() : "Unknown Student";
            decimal totalUnits = g.Sum(sl => (sl.Class?.Subject?.LecUnits ?? 0m) + (sl.Class?.Subject?.LabUnits ?? 0m));

            var limit = await GetUnitLimitAsync(g.Key, resolvedTermId);

            result.Add(new PendingStudyLoadSummaryDto
            {
                TermUnits = limit.CurrentUnits,
                MaxUnits = limit.MaxUnits,
                IsOverloaded = limit.IsOverloaded,
                OverloadReason = limit.OverloadReason,
                OverloadApprovedBy = limit.OverloadApprovedBy,
                UserId = g.Key,
                FullName = fullName,
                Lrn = ud?.LRN,
                ProgramCode = ud?.Program?.ProgramCode,
                ProgramName = ud?.Program?.FullName,
                YearLevel = ud?.YearLevel,
                PendingCount = g.Count(),
                PendingUnits = totalUnits
            });
        }

        return result.OrderBy(r => r.FullName).ToList();
    }
}

