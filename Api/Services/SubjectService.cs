using Api.Constants;
using Api.Domain.Enrollment;
using Api.DTOs.Setup;
using Api.Repositories;
using Microsoft.EntityFrameworkCore;

namespace Api.Services;

public class SubjectService : ISubjectService
{
    private readonly AppDbContext _context;
    private readonly ISubjectRepository _subjectRepository;
    private readonly ISubjectPrerequisiteRepository _prerequisiteRepository;
    private readonly IAcademicProgramRepository _programRepository;

    public SubjectService(
        AppDbContext context,
        ISubjectRepository subjectRepository,
        ISubjectPrerequisiteRepository prerequisiteRepository,
        IAcademicProgramRepository programRepository)
    {
        _context = context;
        _subjectRepository = subjectRepository;
        _prerequisiteRepository = prerequisiteRepository;
        _programRepository = programRepository;
    }

    public async Task<SubjectDto> CreateAsync(CreateSubjectDto dto)
    {
        var program = await _programRepository.GetByIdAsync(dto.ProgramID);
        if (program == null)
        {
            throw new KeyNotFoundException($"AcademicProgram with ID '{dto.ProgramID}' was not found.");
        }

        if (dto.StandingYear.HasValue && (dto.StandingYear.Value < 1 || dto.StandingYear.Value > 4))
        {
            throw new ArgumentException("StandingYear must be between 1 and 4.", nameof(dto.StandingYear));
        }

        await CheckUnitsAndHoursAsync(dto);

        var normalizedCode = NormalizeSubjectCode(dto.SubjectCode);
        if (string.IsNullOrWhiteSpace(normalizedCode))
        {
            throw new ArgumentException("SubjectCode cannot be empty.", nameof(dto.SubjectCode));
        }

        var curriculum = await ResolveCurriculumAsync(dto.ProgramID, dto.CurriculumID);
        var duplicateExists = await _context.Subjects
            .AnyAsync(s => s.CurriculumID == curriculum.CurriculumID && s.SubjectCode == normalizedCode);
        if (duplicateExists)
        {
            throw new DuplicateSubjectCodeException(normalizedCode, program.ProgramCode);
        }

        var subject = new Subject
        {
            SubjectID = Guid.NewGuid(),
            SubjectCode = normalizedCode,
            SubjectTitle = dto.SubjectTitle,
            LecUnits = dto.LecUnits,
            LabUnits = dto.LabUnits,
            LecHours = dto.LecHours,
            LabHours = dto.LabHours,
            ProgramID = dto.ProgramID,
            CurriculumID = curriculum.CurriculumID,
            YearLevel = dto.YearLevel,
            DefaultSemester = dto.DefaultSemester,
            StandingYear = dto.StandingYear,
            IsMinor = dto.IsMinor ?? false
        };

        await _subjectRepository.AddAsync(subject);

        return new SubjectDto
        {
            SubjectID = subject.SubjectID,
            SubjectCode = subject.SubjectCode,
            SubjectTitle = subject.SubjectTitle,
            LecUnits = subject.LecUnits,
            LabUnits = subject.LabUnits,
            LecHours = subject.LecHours,
            LabHours = subject.LabHours,
            ProgramID = subject.ProgramID,
            ProgramCode = program.ProgramCode,
            CurriculumID = subject.CurriculumID,
            CurriculumName = curriculum.Name,
            YearLevel = subject.YearLevel,
            DefaultSemester = subject.DefaultSemester,
            StandingYear = subject.StandingYear,
            IsMinor = subject.IsMinor,
            Prerequisites = new List<PrerequisiteDto>()
        };
    }

    private async Task<Dictionary<Guid, string>> CurriculumNamesAsync(IEnumerable<Guid> ids)
    {
        var wanted = ids.Distinct().ToList();
        return await _context.Curricula.AsNoTracking()
            .Where(c => wanted.Contains(c.CurriculumID))
            .ToDictionaryAsync(c => c.CurriculumID, c => c.Name);
    }

    /// <summary>The given curriculum (it must be one of the program's), or the program's newest one.</summary>
    /// <summary>Units for one subject when the Registrar has not set a limit. Generous on purpose:
    /// a DBTC subject is typically 3 units, and the biggest (practicum, thesis) are well under this.
    /// The point of the default is to stop nonsense, not to express a rule.</summary>
    public const decimal DefaultMaxSubjectUnits = 12m;

    /// <summary>Hours a week for one subject when the Registrar has not set a limit.</summary>
    public const decimal DefaultMaxSubjectHours = 24m;

    /// <summary>
    /// Checks what a person typed into the subject form against the Registrar's limits.
    ///
    /// <para>
    /// A negative figure is refused outright and is not a setting: no school's rule makes a
    /// subject worth minus three units, and a negative subject is worse than wrong on the screen
    /// -- it SUBTRACTS from a study load total, so it would let a student past the unit cap that
    /// <c>StudyLoadService</c> enforces, quietly and in the student's favour.
    /// </para>
    /// <para>
    /// The ceiling is the Registrar's, from Setup → Unit limits. Zero is allowed: a lecture-only
    /// subject has no laboratory units or hours, and a subject that carries no units at all is
    /// strange but is the office's business, not a thing to refuse.
    /// </para>
    /// </summary>
    private async Task CheckUnitsAndHoursAsync(CreateSubjectDto dto)
    {
        foreach (var (name, value) in new[]
        {
            (nameof(dto.LecUnits), dto.LecUnits),
            (nameof(dto.LabUnits), dto.LabUnits),
            (nameof(dto.LecHours), dto.LecHours),
            (nameof(dto.LabHours), dto.LabHours),
        })
        {
            if (value < 0)
            {
                throw new ArgumentException("Units and hours cannot be negative.", name);
            }
        }

        var settings = await _context.SchoolSettings.AsNoTracking().FirstOrDefaultAsync();
        var maxUnits = settings?.MaxSubjectUnits ?? DefaultMaxSubjectUnits;
        var maxHours = settings?.MaxSubjectHours ?? DefaultMaxSubjectHours;

        var units = dto.LecUnits + dto.LabUnits;
        if (units > maxUnits)
        {
            throw new ArgumentException(
                $"This subject comes to {units:0.#} units, over the limit of {maxUnits:0.#}. " +
                "Setup → Unit limits is where the limit is changed.",
                nameof(dto.LecUnits));
        }

        var hours = dto.LecHours + dto.LabHours;
        if (hours > maxHours)
        {
            throw new ArgumentException(
                $"This subject comes to {hours:0.#} hours a week, over the limit of {maxHours:0.#}. " +
                "Setup → Unit limits is where the limit is changed.",
                nameof(dto.LecHours));
        }
    }

    private async Task<Curriculum> ResolveCurriculumAsync(int programId, Guid? curriculumId)
    {
        var id = curriculumId ?? await new CurriculumService(_context).NewestOrCreateAsync(programId);
        var curriculum = await _context.Curricula.AsNoTracking().FirstOrDefaultAsync(c => c.CurriculumID == id)
            ?? throw new KeyNotFoundException($"Curriculum with ID '{id}' was not found.");
        if (curriculum.ProgramID != programId)
        {
            throw new ArgumentException("That curriculum belongs to another program.");
        }
        return curriculum;
    }

    public static string NormalizeSubjectCode(string? code)
    {
        if (string.IsNullOrWhiteSpace(code)) return string.Empty;
        return System.Text.RegularExpressions.Regex.Replace(code.Trim(), @"\s+", " ").ToUpperInvariant();
    }

    public async Task<List<SubjectDto>> GetAllAsync(int? programId = null, int? yearLevel = null, Guid? curriculumId = null)
    {
        var query = _context.Subjects
            .Include(s => s.Program)
            .AsQueryable();

        if (curriculumId.HasValue)
        {
            query = query.Where(s => s.CurriculumID == curriculumId.Value);
        }

        if (programId.HasValue)
        {
            query = query.Where(s => s.ProgramID == programId.Value);
        }

        if (yearLevel.HasValue)
        {
            query = query.Where(s => s.YearLevel == yearLevel.Value);
        }

        var subjects = await query.ToListAsync();
        var curriculumNames = await CurriculumNamesAsync(subjects.Select(s => s.CurriculumID));
        var allPrereqs = await _context.SubjectPrerequisites
            .Include(sp => sp.PrerequisiteSubject)
            .ToListAsync();

        var prereqMap = allPrereqs
            .GroupBy(sp => sp.SubjectID)
            .ToDictionary(g => g.Key, g => g.ToList());

        return subjects.Select(s => new SubjectDto
        {
            SubjectID = s.SubjectID,
            SubjectCode = s.SubjectCode,
            SubjectTitle = s.SubjectTitle,
            LecUnits = s.LecUnits,
            LabUnits = s.LabUnits,
            LecHours = s.LecHours,
            LabHours = s.LabHours,
            ProgramID = s.ProgramID,
            ProgramCode = s.Program?.ProgramCode,
            CurriculumID = s.CurriculumID,
            CurriculumName = curriculumNames.GetValueOrDefault(s.CurriculumID),
            YearLevel = s.YearLevel,
            DefaultSemester = s.DefaultSemester,
            StandingYear = s.StandingYear,
            IsMinor = s.IsMinor,
            Prerequisites = prereqMap.TryGetValue(s.SubjectID, out var prereqs)
                ? prereqs.Select(sp => new PrerequisiteDto
                {
                    PrerequisiteID = sp.PrerequisiteID,
                    SubjectID = sp.SubjectID,
                    PrerequisiteSubjectID = sp.PrerequisiteSubjectID,
                    PrerequisiteSubjectCode = sp.PrerequisiteSubject?.SubjectCode,
                    PrerequisiteSubjectTitle = sp.PrerequisiteSubject?.SubjectTitle,
                    RequisiteType = sp.RequisiteType
                }).ToList()
                : new List<PrerequisiteDto>()
        }).ToList();
    }

    public async Task<SubjectDto?> GetByIdAsync(Guid subjectId)
    {
        var subject = await _subjectRepository.GetByIdAsync(subjectId);
        if (subject == null)
        {
            return null;
        }

        var prereqs = await _prerequisiteRepository.GetBySubjectIdAsync(subjectId);

        return new SubjectDto
        {
            SubjectID = subject.SubjectID,
            SubjectCode = subject.SubjectCode,
            SubjectTitle = subject.SubjectTitle,
            LecUnits = subject.LecUnits,
            LabUnits = subject.LabUnits,
            LecHours = subject.LecHours,
            LabHours = subject.LabHours,
            ProgramID = subject.ProgramID,
            ProgramCode = subject.Program?.ProgramCode,
            CurriculumID = subject.CurriculumID,
            CurriculumName = (await CurriculumNamesAsync([subject.CurriculumID])).GetValueOrDefault(subject.CurriculumID),
            YearLevel = subject.YearLevel,
            DefaultSemester = subject.DefaultSemester,
            StandingYear = subject.StandingYear,
            IsMinor = subject.IsMinor,
            Prerequisites = prereqs.Select(sp => new PrerequisiteDto
            {
                PrerequisiteID = sp.PrerequisiteID,
                SubjectID = sp.SubjectID,
                PrerequisiteSubjectID = sp.PrerequisiteSubjectID,
                PrerequisiteSubjectCode = sp.PrerequisiteSubject?.SubjectCode,
                PrerequisiteSubjectTitle = sp.PrerequisiteSubject?.SubjectTitle,
                RequisiteType = sp.RequisiteType
            }).ToList()
        };
    }

    public async Task<SubjectDto> UpdateAsync(Guid subjectId, CreateSubjectDto dto)
    {
        var subject = await _subjectRepository.GetByIdAsync(subjectId);
        if (subject == null)
        {
            throw new KeyNotFoundException($"Subject with ID '{subjectId}' was not found.");
        }

        var program = await _programRepository.GetByIdAsync(dto.ProgramID);
        if (program == null)
        {
            throw new KeyNotFoundException($"AcademicProgram with ID '{dto.ProgramID}' was not found.");
        }

        if (dto.StandingYear.HasValue && (dto.StandingYear.Value < 1 || dto.StandingYear.Value > 4))
        {
            throw new ArgumentException("StandingYear must be between 1 and 4.", nameof(dto.StandingYear));
        }

        await CheckUnitsAndHoursAsync(dto);

        var normalizedCode = NormalizeSubjectCode(dto.SubjectCode);
        if (string.IsNullOrWhiteSpace(normalizedCode))
        {
            throw new ArgumentException("SubjectCode cannot be empty.", nameof(dto.SubjectCode));
        }

        // Same program keeps its curriculum unless another is given; a new program means its newest curriculum.
        var curriculum = await ResolveCurriculumAsync(dto.ProgramID,
            dto.CurriculumID ?? (subject.ProgramID == dto.ProgramID && subject.CurriculumID != Guid.Empty ? subject.CurriculumID : null));
        var duplicateExists = await _context.Subjects
            .AnyAsync(s => s.SubjectID != subjectId && s.CurriculumID == curriculum.CurriculumID && s.SubjectCode == normalizedCode);
        if (duplicateExists)
        {
            throw new DuplicateSubjectCodeException(normalizedCode, program.ProgramCode);
        }

        subject.SubjectCode = normalizedCode;
        subject.SubjectTitle = dto.SubjectTitle;
        subject.LecUnits = dto.LecUnits;
        subject.LabUnits = dto.LabUnits;
        subject.LecHours = dto.LecHours;
        subject.LabHours = dto.LabHours;
        subject.ProgramID = dto.ProgramID;
        subject.CurriculumID = curriculum.CurriculumID;
        subject.YearLevel = dto.YearLevel;
        subject.DefaultSemester = dto.DefaultSemester;
        subject.StandingYear = dto.StandingYear;
        if (dto.IsMinor.HasValue)
        {
            subject.IsMinor = dto.IsMinor.Value;
        }

        await _subjectRepository.UpdateAsync(subject);

        var prereqs = await _prerequisiteRepository.GetBySubjectIdAsync(subjectId);

        return new SubjectDto
        {
            SubjectID = subject.SubjectID,
            SubjectCode = subject.SubjectCode,
            SubjectTitle = subject.SubjectTitle,
            LecUnits = subject.LecUnits,
            LabUnits = subject.LabUnits,
            LecHours = subject.LecHours,
            LabHours = subject.LabHours,
            ProgramID = subject.ProgramID,
            ProgramCode = program.ProgramCode,
            CurriculumID = subject.CurriculumID,
            CurriculumName = curriculum.Name,
            YearLevel = subject.YearLevel,
            DefaultSemester = subject.DefaultSemester,
            StandingYear = subject.StandingYear,
            IsMinor = subject.IsMinor,
            Prerequisites = prereqs.Select(sp => new PrerequisiteDto
            {
                PrerequisiteID = sp.PrerequisiteID,
                SubjectID = sp.SubjectID,
                PrerequisiteSubjectID = sp.PrerequisiteSubjectID,
                PrerequisiteSubjectCode = sp.PrerequisiteSubject?.SubjectCode,
                PrerequisiteSubjectTitle = sp.PrerequisiteSubject?.SubjectTitle,
                RequisiteType = sp.RequisiteType
            }).ToList()
        };
    }

    public async Task DeleteAsync(Guid subjectId)
    {
        var subject = await _subjectRepository.GetByIdAsync(subjectId);
        if (subject == null)
        {
            throw new KeyNotFoundException($"Subject with ID '{subjectId}' was not found.");
        }

        bool hasClasses = await _context.Classes.AnyAsync(c => c.SubjectID == subjectId);
        if (hasClasses)
        {
            throw new InvalidOperationException($"Cannot delete Subject '{subject.SubjectCode}' because it is referenced by existing classes.");
        }

        bool hasStudyLoads = await _context.StudyLoads.AnyAsync(sl => sl.Class != null && sl.Class.SubjectID == subjectId);
        if (hasStudyLoads)
        {
            throw new InvalidOperationException($"Cannot delete Subject '{subject.SubjectCode}' because it is referenced by existing study loads.");
        }

        if (await _context.CreditedSubjects.AnyAsync(c => c.SubjectID == subjectId))
        {
            throw new InvalidOperationException($"Cannot delete Subject '{subject.SubjectCode}' because it is credited to students.");
        }

        bool isPrerequisiteOrHasPrerequisites = await _context.SubjectPrerequisites
            .AnyAsync(sp => sp.SubjectID == subjectId || sp.PrerequisiteSubjectID == subjectId);
        if (isPrerequisiteOrHasPrerequisites)
        {
            throw new InvalidOperationException($"Cannot delete Subject '{subject.SubjectCode}' because it is linked in prerequisite relationships.");
        }

        await _subjectRepository.DeleteAsync(subjectId);
    }

    public async Task<PrerequisiteDto> AddPrerequisiteAsync(CreatePrerequisiteDto dto)
    {
        // ── 1. Self-link guard (applies to both types) ────────────────────────
        if (dto.SubjectID == dto.PrerequisiteSubjectID)
        {
            throw new InvalidOperationException("A subject cannot be linked to itself.");
        }

        var subject = await _subjectRepository.GetByIdAsync(dto.SubjectID);
        if (subject == null)
        {
            throw new KeyNotFoundException($"Target subject with ID '{dto.SubjectID}' was not found.");
        }

        var prereqSubject = await _subjectRepository.GetByIdAsync(dto.PrerequisiteSubjectID);
        if (prereqSubject == null)
        {
            throw new KeyNotFoundException($"Prerequisite subject with ID '{dto.PrerequisiteSubjectID}' was not found.");
        }

        if (subject.CurriculumID != prereqSubject.CurriculumID)
        {
            throw new InvalidOperationException(
                $"'{subject.SubjectCode}' and '{prereqSubject.SubjectCode}' are in different curricula. Link subjects of the same curriculum.");
        }

        // ── 2. Exact-duplicate guard: same pair AND same type ─────────────────
        bool exactDuplicate = await _context.SubjectPrerequisites
            .AnyAsync(sp =>
                sp.SubjectID == dto.SubjectID &&
                sp.PrerequisiteSubjectID == dto.PrerequisiteSubjectID &&
                sp.RequisiteType == dto.RequisiteType);
        if (exactDuplicate)
        {
            var typeLabel = dto.RequisiteType == RequisiteTypeConstants.Prerequisite
                ? "prerequisite"
                : "corequisite";
            throw new InvalidOperationException(
                $"A {typeLabel} relationship already exists between '{subject.SubjectCode}' and '{prereqSubject.SubjectCode}'.");
        }

        // ── 3. Pair-conflict guard: same pair but opposite type ───────────────
        bool oppositeExists = await _context.SubjectPrerequisites
            .AnyAsync(sp =>
                sp.SubjectID == dto.SubjectID &&
                sp.PrerequisiteSubjectID == dto.PrerequisiteSubjectID &&
                sp.RequisiteType != dto.RequisiteType);
        if (oppositeExists)
        {
            var existingTypeLabel = dto.RequisiteType == RequisiteTypeConstants.Prerequisite
                ? "corequisite"
                : "prerequisite";
            var newTypeLabel = dto.RequisiteType == RequisiteTypeConstants.Prerequisite
                ? "prerequisite"
                : "corequisite";
            throw new InvalidOperationException(
                $"Cannot add '{subject.SubjectCode}' → '{prereqSubject.SubjectCode}' as a {newTypeLabel}: " +
                $"that pair already exists as a {existingTypeLabel}. Remove the existing row first.");
        }

        // ── 4. Circular-link guard: only for prerequisites (type 0) ──────────
        //    Mutual corequisites (A coreq B and B coreq A) are explicitly allowed.
        if (dto.RequisiteType == RequisiteTypeConstants.Prerequisite)
        {
            bool circular = await IsReachableViaPrerequisitesAsync(dto.PrerequisiteSubjectID, dto.SubjectID);
            if (circular)
            {
                throw new InvalidOperationException(
                    $"Circular prerequisite detected: '{prereqSubject.SubjectCode}' already requires '{subject.SubjectCode}' directly or indirectly.");
            }
        }

        var prerequisite = new SubjectPrerequisite
        {
            PrerequisiteID = Guid.NewGuid(),
            SubjectID = dto.SubjectID,
            PrerequisiteSubjectID = dto.PrerequisiteSubjectID,
            RequisiteType = dto.RequisiteType
        };

        await _prerequisiteRepository.AddAsync(prerequisite);

        return new PrerequisiteDto
        {
            PrerequisiteID = prerequisite.PrerequisiteID,
            SubjectID = prerequisite.SubjectID,
            PrerequisiteSubjectID = prerequisite.PrerequisiteSubjectID,
            PrerequisiteSubjectCode = prereqSubject.SubjectCode,
            PrerequisiteSubjectTitle = prereqSubject.SubjectTitle,
            RequisiteType = prerequisite.RequisiteType
        };
    }

    public async Task RemovePrerequisiteAsync(Guid prerequisiteId)
    {
        var prerequisite = await _prerequisiteRepository.GetByIdAsync(prerequisiteId);
        if (prerequisite == null)
        {
            throw new KeyNotFoundException($"Prerequisite with ID '{prerequisiteId}' was not found.");
        }

        await _prerequisiteRepository.DeleteAsync(prerequisiteId);
    }

    public async Task<List<PrerequisiteDto>> GetPrerequisitesForSubjectAsync(Guid subjectId)
    {
        var subject = await _subjectRepository.GetByIdAsync(subjectId);
        if (subject == null)
        {
            throw new KeyNotFoundException($"Subject with ID '{subjectId}' was not found.");
        }

        var prereqs = await _prerequisiteRepository.GetBySubjectIdAsync(subjectId);
        return prereqs.Select(sp => new PrerequisiteDto
        {
            PrerequisiteID = sp.PrerequisiteID,
            SubjectID = sp.SubjectID,
            PrerequisiteSubjectID = sp.PrerequisiteSubjectID,
            PrerequisiteSubjectCode = sp.PrerequisiteSubject?.SubjectCode,
            PrerequisiteSubjectTitle = sp.PrerequisiteSubject?.SubjectTitle,
            RequisiteType = sp.RequisiteType
        }).ToList();
    }

    /// <summary>
    /// BFS that only follows RequisiteType == Prerequisite (type 0) edges.
    /// Returns true if <paramref name="targetSubjectId"/> is reachable from
    /// <paramref name="startSubjectId"/> through the prerequisite graph.
    /// </summary>
    private async Task<bool> IsReachableViaPrerequisitesAsync(Guid startSubjectId, Guid targetSubjectId)
    {
        var visited = new HashSet<Guid>();
        var queue = new Queue<Guid>();

        queue.Enqueue(startSubjectId);
        visited.Add(startSubjectId);

        while (queue.Count > 0)
        {
            var current = queue.Dequeue();

            if (current == targetSubjectId)
            {
                return true;
            }

            var prereqsOfCurrent = await _context.SubjectPrerequisites
                .Where(sp => sp.SubjectID == current && sp.RequisiteType == RequisiteTypeConstants.Prerequisite)
                .Select(sp => sp.PrerequisiteSubjectID)
                .ToListAsync();

            foreach (var next in prereqsOfCurrent)
            {
                if (visited.Add(next))
                {
                    queue.Enqueue(next);
                }
            }
        }

        return false;
    }
}
