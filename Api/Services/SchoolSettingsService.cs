using Api.Common;
using Api.Domain.Enrollment;
using Api.DTOs.Setup;
using Microsoft.EntityFrameworkCore;

namespace Api.Services;

public interface ISchoolSettingsService
{
    Task<UnitLimitSettingsDto> GetUnitLimitsAsync();
    Task<UnitLimitSettingsDto> SaveUnitLimitsAsync(SaveUnitLimitSettingsDto dto, Guid updatedBy);
    Task<GradingSystemDto> GetGradingSystemAsync();
    Task<GradingSystemDto> SaveGradingSystemAsync(SaveGradingSystemDto dto, Guid updatedBy);
    Task<DeansListRulesDto> GetDeansListRulesAsync();
    Task<DeansListRulesDto> SaveDeansListRulesAsync(SaveDeansListRulesDto dto, Guid updatedBy);
    Task<GradeWithholdingDto> GetGradeWithholdingAsync();
    Task<GradeWithholdingDto> SaveGradeWithholdingAsync(SaveGradeWithholdingDto dto, Guid updatedBy);
}

/// <summary>School-wide settings the Registrar can change, such as the summer unit limits.</summary>
public class SchoolSettingsService : ISchoolSettingsService
{
    private const decimal HighestLimit = 30m;

    /// <summary>The highest the one-subject hours limit may be set to. A subject that ran longer
    /// than this in a week would be most of a working week on its own.</summary>
    private const decimal HighestSubjectHours = 40m;

    /// <summary>DBTC's Dean's list rules (Registrar, 2026-11-13): past dean's listers never went over 1.7,
    /// and no subject grade went below 2.3.</summary>
    public const decimal DefaultDeansListMaxGwa = 1.7m;
    public const decimal DefaultDeansListWorstGrade = 2.3m;

    private readonly AppDbContext _context;

    public SchoolSettingsService(AppDbContext context)
    {
        _context = context;
    }

    public async Task<UnitLimitSettingsDto> GetUnitLimitsAsync()
    {
        var saved = await _context.SchoolSettings.AsNoTracking().FirstOrDefaultAsync();
        if (saved == null)
        {
            return new UnitLimitSettingsDto
            {
                SummerMaxUnits = StudyLoadService.SummerMaxUnits,
                GraduatingSummerMaxUnits = StudyLoadService.GraduatingSummerMaxUnits,
                MaxSubjectUnits = SubjectService.DefaultMaxSubjectUnits,
                MaxSubjectHours = SubjectService.DefaultMaxSubjectHours,
                SubjectLimitsAreDefault = true
            };
        }
        var who = saved.UpdatedByUserID == null ? null : await _context.UserDetails.AsNoTracking()
            .Where(u => u.UserID == saved.UpdatedByUserID)
            .Select(u => u.Firstname + " " + u.Lastname)
            .FirstOrDefaultAsync();
        return new UnitLimitSettingsDto
        {
            SummerMaxUnits = saved.SummerMaxUnits,
            GraduatingSummerMaxUnits = saved.GraduatingSummerMaxUnits,
            MaxSubjectUnits = saved.MaxSubjectUnits ?? SubjectService.DefaultMaxSubjectUnits,
            MaxSubjectHours = saved.MaxSubjectHours ?? SubjectService.DefaultMaxSubjectHours,
            SubjectLimitsAreDefault = saved.MaxSubjectUnits == null && saved.MaxSubjectHours == null,
            UpdatedBy = who,
            UpdatedAt = saved.UpdatedAt
        };
    }

    public async Task<GradingSystemDto> GetGradingSystemAsync()
    {
        var saved = await _context.SchoolSettings.AsNoTracking().FirstOrDefaultAsync();
        var passing = saved?.PassingGrade ?? GradeScale.PassingMax;
        var dto = new GradingSystemDto
        {
            MinGrade = GradeScale.Min,
            MaxGrade = GradeScale.Max,
            PassingGrade = passing,
            IsDefault = saved?.PassingGrade == null,
            Steps = GradeScale.Description,
            Passing = GradeScale.DescribePassing(passing),
        };
        if (saved?.PassingGrade != null)
        {
            dto.UpdatedAt = saved.UpdatedAt;
            dto.UpdatedBy = saved.UpdatedByUserID == null ? null : await _context.UserDetails.AsNoTracking()
                .Where(u => u.UserID == saved.UpdatedByUserID)
                .Select(u => u.Firstname + " " + u.Lastname)
                .FirstOrDefaultAsync();
        }
        return dto;
    }

    public async Task<GradingSystemDto> SaveGradingSystemAsync(SaveGradingSystemDto dto, Guid updatedBy)
    {
        // It has to be a mark the scale can actually produce, and it cannot be the top of the
        // scale: a passing mark of 5.0 would mean nobody can fail, which is not a grading system.
        if (!GradeScale.IsValid(dto.PassingGrade) || dto.PassingGrade >= GradeScale.Max)
        {
            throw new InvalidOperationException(
                $"The passing mark must be a grade on the scale and below {GradeScale.Max:0.0}. {GradeScale.Description}");
        }
        var saved = await _context.SchoolSettings.FirstOrDefaultAsync();
        if (saved == null)
        {
            saved = new SchoolSettings
            {
                SummerMaxUnits = StudyLoadService.SummerMaxUnits,
                GraduatingSummerMaxUnits = StudyLoadService.GraduatingSummerMaxUnits,
            };
            _context.SchoolSettings.Add(saved);
        }
        saved.PassingGrade = dto.PassingGrade;
        saved.UpdatedByUserID = updatedBy;
        saved.UpdatedAt = DateTime.UtcNow;
        await _context.SaveChangesAsync();
        return await GetGradingSystemAsync();
    }

    public async Task<DeansListRulesDto> GetDeansListRulesAsync()
    {
        var saved = await _context.SchoolSettings.AsNoTracking().FirstOrDefaultAsync();
        var dto = new DeansListRulesDto
        {
            MaxGwa = saved?.DeansListMaxGwa ?? DefaultDeansListMaxGwa,
            WorstGrade = saved?.DeansListWorstGrade ?? DefaultDeansListWorstGrade,
        };
        if (saved?.DeansListMaxGwa != null)
        {
            dto.UpdatedAt = saved.UpdatedAt;
            dto.UpdatedBy = saved.UpdatedByUserID == null ? null : await _context.UserDetails.AsNoTracking()
                .Where(u => u.UserID == saved.UpdatedByUserID)
                .Select(u => u.Firstname + " " + u.Lastname)
                .FirstOrDefaultAsync();
        }
        return dto;
    }

    public async Task<GradeWithholdingDto> GetGradeWithholdingAsync()
    {
        var saved = await _context.SchoolSettings.AsNoTracking().FirstOrDefaultAsync();
        return new GradeWithholdingDto
        {
            // No row yet means the school has never chosen, and the answer then is what the
            // system has always done.
            WithholdOnUnpaidBalance = saved?.WithholdGradesOnUnpaidBalance ?? true,
            UpdatedAt = saved?.UpdatedAt,
            UpdatedBy = saved?.UpdatedByUserID == null
                ? null
                : await _context.UserDetails.AsNoTracking()
                    .Where(u => u.UserID == saved.UpdatedByUserID)
                    .Select(u => u.Firstname + " " + u.Lastname)
                    .FirstOrDefaultAsync(),
        };
    }

    public async Task<GradeWithholdingDto> SaveGradeWithholdingAsync(SaveGradeWithholdingDto dto, Guid updatedBy)
    {
        var saved = await _context.SchoolSettings.FirstOrDefaultAsync();
        if (saved == null)
        {
            saved = new SchoolSettings
            {
                SummerMaxUnits = StudyLoadService.SummerMaxUnits,
                GraduatingSummerMaxUnits = StudyLoadService.GraduatingSummerMaxUnits,
            };
            _context.SchoolSettings.Add(saved);
        }
        saved.WithholdGradesOnUnpaidBalance = dto.WithholdOnUnpaidBalance;
        saved.UpdatedByUserID = updatedBy;
        saved.UpdatedAt = DateTime.UtcNow;
        await _context.SaveChangesAsync();
        return await GetGradeWithholdingAsync();
    }

    public async Task<DeansListRulesDto> SaveDeansListRulesAsync(SaveDeansListRulesDto dto, Guid updatedBy)
    {
        if (dto.MaxGwa is < 1m or > 3m || dto.WorstGrade is < 1m or > 3m)
        {
            throw new InvalidOperationException("Enter grades between 1.0 and 3.0.");
        }
        if (dto.WorstGrade < dto.MaxGwa)
        {
            throw new InvalidOperationException("The lowest allowed grade can't be better than the GWA cutoff.");
        }
        var saved = await _context.SchoolSettings.FirstOrDefaultAsync();
        if (saved == null)
        {
            saved = new SchoolSettings
            {
                SummerMaxUnits = StudyLoadService.SummerMaxUnits,
                GraduatingSummerMaxUnits = StudyLoadService.GraduatingSummerMaxUnits,
            };
            _context.SchoolSettings.Add(saved);
        }
        saved.DeansListMaxGwa = dto.MaxGwa;
        saved.DeansListWorstGrade = dto.WorstGrade;
        saved.UpdatedByUserID = updatedBy;
        saved.UpdatedAt = DateTime.UtcNow;
        await _context.SaveChangesAsync();
        return await GetDeansListRulesAsync();
    }

    public async Task<UnitLimitSettingsDto> SaveUnitLimitsAsync(SaveUnitLimitSettingsDto dto, Guid updatedBy)
    {
        if (dto.SummerMaxUnits <= 0 || dto.GraduatingSummerMaxUnits <= 0 ||
            dto.SummerMaxUnits > HighestLimit || dto.GraduatingSummerMaxUnits > HighestLimit)
        {
            throw new InvalidOperationException($"Enter a limit between 1 and {HighestLimit:0} units.");
        }
        if (dto.GraduatingSummerMaxUnits < dto.SummerMaxUnits)
        {
            throw new InvalidOperationException("The limit for graduating students cannot be lower than the regular summer limit.");
        }
        if (dto.MaxSubjectUnits is <= 0 or > HighestLimit)
        {
            throw new InvalidOperationException($"Enter a subject unit limit between 1 and {HighestLimit:0}.");
        }
        if (dto.MaxSubjectHours is <= 0 or > HighestSubjectHours)
        {
            throw new InvalidOperationException($"Enter a subject hours limit between 1 and {HighestSubjectHours:0}.");
        }

        var saved = await _context.SchoolSettings.FirstOrDefaultAsync();
        if (saved == null)
        {
            saved = new SchoolSettings();
            _context.SchoolSettings.Add(saved);
        }
        saved.SummerMaxUnits = dto.SummerMaxUnits;
        saved.GraduatingSummerMaxUnits = dto.GraduatingSummerMaxUnits;
        // Null means the client did not send it, so keep what is stored. See SaveUnitLimitSettingsDto.
        saved.MaxSubjectUnits = dto.MaxSubjectUnits ?? saved.MaxSubjectUnits;
        saved.MaxSubjectHours = dto.MaxSubjectHours ?? saved.MaxSubjectHours;
        saved.UpdatedByUserID = updatedBy;
        saved.UpdatedAt = DateTime.UtcNow;
        await _context.SaveChangesAsync();
        return await GetUnitLimitsAsync();
    }
}
