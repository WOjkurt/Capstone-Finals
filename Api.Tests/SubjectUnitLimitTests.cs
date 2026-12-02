using Api.Domain.Enrollment;
using Api.DTOs.Setup;
using Api.Repositories;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Api.Tests;

/// <summary>
/// How big one subject may be. The Registrar sets the ceiling in Setup → Unit limits; the floor
/// is fixed at zero and is not hers to move, because a negative subject SUBTRACTS from a study
/// load total and would let a student past the unit cap in their own favour.
/// </summary>
public class SubjectUnitLimitTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly SubjectService _subjects;
    private readonly SchoolSettingsService _settings;
    private readonly Guid _registrarId = Guid.NewGuid();

    public SubjectUnitLimitTests()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(databaseName: Guid.NewGuid().ToString())
            .Options;
        _context = new TestAppDbContext(options);
        _subjects = new SubjectService(
            _context,
            new SubjectRepository(_context),
            new SubjectPrerequisiteRepository(_context),
            new AcademicProgramRepository(_context));
        _settings = new SchoolSettingsService(_context);

        _context.AcademicPrograms.Add(new AcademicProgram
        {
            ProgramID = 1, ProgramCode = "BSIT", ProgramName = "BS Information Technology"
        });
        _context.SaveChanges();
    }

    public void Dispose()
    {
        _context.Database.EnsureDeleted();
        _context.Dispose();
    }

    private static CreateSubjectDto Dto(
        string code, decimal lecUnits = 3, decimal labUnits = 0, decimal lecHours = 3, decimal labHours = 0) =>
        new()
        {
            SubjectCode = code,
            SubjectTitle = code,
            ProgramID = 1,
            YearLevel = 1,
            DefaultSemester = 1,
            LecUnits = lecUnits,
            LabUnits = labUnits,
            LecHours = lecHours,
            LabHours = labHours,
        };

    /// <summary>A save that keeps the summer limits as they are and sets the two subject limits.</summary>
    private static SaveUnitLimitSettingsDto Limits(decimal? units, decimal? hours) =>
        new()
        {
            SummerMaxUnits = 9,
            GraduatingSummerMaxUnits = 12,
            MaxSubjectUnits = units,
            MaxSubjectHours = hours,
        };

    // ── The default ceiling ───────────────────────────────────────────────────

    [Fact]
    public async Task WithNoSettingSaved_TheDefaultCeilingApplies()
    {
        var limits = await _settings.GetUnitLimitsAsync();
        Assert.Equal(SubjectService.DefaultMaxSubjectUnits, limits.MaxSubjectUnits);
        Assert.Equal(SubjectService.DefaultMaxSubjectHours, limits.MaxSubjectHours);
        Assert.True(limits.SubjectLimitsAreDefault);

        // Right at the ceiling is allowed; a tenth over is not.
        var ok = await _subjects.CreateAsync(Dto("IT 101", lecUnits: 9, labUnits: 3));
        Assert.Equal(12m, ok.LecUnits + ok.LabUnits);

        var ex = await Assert.ThrowsAsync<ArgumentException>(
            () => _subjects.CreateAsync(Dto("IT 102", lecUnits: 9, labUnits: 3.1m)));
        Assert.Contains("12.1 units", ex.Message);
        Assert.Contains("over the limit of 12", ex.Message);
        Assert.Contains("Setup → Unit limits", ex.Message);
        Assert.Equal(1, await _context.Subjects.CountAsync());
    }

    [Fact]
    public async Task TheAbsurdValueTheFormUsedToAccept_IsRefused()
    {
        var ex = await Assert.ThrowsAsync<ArgumentException>(
            () => _subjects.CreateAsync(Dto("IT 103", lecUnits: 999)));
        Assert.Contains("over the limit", ex.Message);
        Assert.Empty(_context.Subjects);
    }

    // ── The floor, which is not a setting ─────────────────────────────────────

    [Theory]
    [InlineData(-3, 0, 3, 0)]
    [InlineData(0, -1, 3, 0)]
    [InlineData(3, 0, -3, 0)]
    [InlineData(3, 0, 3, -0.5)]
    public async Task NegativeUnitsOrHours_AreRefused(double lecUnits, double labUnits, double lecHours, double labHours)
    {
        var ex = await Assert.ThrowsAsync<ArgumentException>(
            () => _subjects.CreateAsync(Dto("IT 104",
                (decimal)lecUnits, (decimal)labUnits, (decimal)lecHours, (decimal)labHours)));
        Assert.Contains("cannot be negative", ex.Message);
        Assert.Empty(_context.Subjects);
    }

    [Fact]
    public async Task ANegativeSubjectCannotBeUsedToShrinkALoad_EvenWhenTheRegistrarRaisesTheCeiling()
    {
        // The ceiling is hers; the floor is not. Raising one does not open the other.
        await _settings.SaveUnitLimitsAsync(Limits(30, 40), _registrarId);

        var ex = await Assert.ThrowsAsync<ArgumentException>(
            () => _subjects.CreateAsync(Dto("IT 105", lecUnits: -6)));
        Assert.Contains("cannot be negative", ex.Message);
    }

    [Fact]
    public async Task ZeroIsAllowed_BecauseALectureOnlySubjectHasNoLaboratory()
    {
        var s = await _subjects.CreateAsync(Dto("IT 106", lecUnits: 3, labUnits: 0, lecHours: 3, labHours: 0));
        Assert.Equal(0m, s.LabUnits);

        // And a subject carrying nothing at all is strange, but it is the office's business.
        var none = await _subjects.CreateAsync(Dto("SEM 1", lecUnits: 0, labUnits: 0, lecHours: 0, labHours: 0));
        Assert.Equal(0m, none.LecUnits);
    }

    // ── The ceiling is the Registrar's ────────────────────────────────────────

    [Fact]
    public async Task WhenSheLowersTheCeiling_TheNewLimitIsEnforcedAndNamed()
    {
        var saved = await _settings.SaveUnitLimitsAsync(Limits(6, 8), _registrarId);
        Assert.Equal((6m, 8m), (saved.MaxSubjectUnits, saved.MaxSubjectHours));
        Assert.False(saved.SubjectLimitsAreDefault);

        var ok = await _subjects.CreateAsync(Dto("IT 107", lecUnits: 6, labUnits: 0, lecHours: 6, labHours: 0));
        Assert.NotNull(ok);

        var units = await Assert.ThrowsAsync<ArgumentException>(
            () => _subjects.CreateAsync(Dto("IT 108", lecUnits: 6, labUnits: 3)));
        Assert.Contains("over the limit of 6", units.Message);

        var hours = await Assert.ThrowsAsync<ArgumentException>(
            () => _subjects.CreateAsync(Dto("IT 109", lecUnits: 3, lecHours: 6, labHours: 6)));
        Assert.Contains("12 hours a week", hours.Message);
        Assert.Contains("over the limit of 8", hours.Message);
    }

    [Fact]
    public async Task EditingASubjectIsCheckedTheSameWayAsCreatingOne()
    {
        var subject = await _subjects.CreateAsync(Dto("IT 110", lecUnits: 3));
        await _settings.SaveUnitLimitsAsync(Limits(6, 8), _registrarId);

        var ex = await Assert.ThrowsAsync<ArgumentException>(
            () => _subjects.UpdateAsync(subject.SubjectID, Dto("IT 110", lecUnits: 20)));
        Assert.Contains("over the limit of 6", ex.Message);

        var negative = await Assert.ThrowsAsync<ArgumentException>(
            () => _subjects.UpdateAsync(subject.SubjectID, Dto("IT 110", lecUnits: -1)));
        Assert.Contains("cannot be negative", negative.Message);

        // Unchanged on disk after both refusals.
        var onDisk = await _context.Subjects.AsNoTracking().FirstAsync(s => s.SubjectID == subject.SubjectID);
        Assert.Equal(3m, onDisk.LecUnits);
    }

    [Fact]
    public async Task SubjectsAlreadyOnACurriculum_AreLeftAloneWhenSheLowersTheCeiling()
    {
        var big = await _subjects.CreateAsync(Dto("OJT 101", lecUnits: 9, labUnits: 3));
        await _settings.SaveUnitLimitsAsync(Limits(3, 3), _registrarId);

        // Forward-looking only, like the passing grade: what is on record stays on record.
        var onDisk = await _context.Subjects.AsNoTracking().FirstAsync(s => s.SubjectID == big.SubjectID);
        Assert.Equal(12m, onDisk.LecUnits + onDisk.LabUnits);
    }

    // ── What the setting itself may be ────────────────────────────────────────

    [Theory]
    [InlineData(0, 24)]
    [InlineData(-1, 24)]
    [InlineData(31, 24)]
    [InlineData(12, 0)]
    [InlineData(12, 41)]
    public async Task ANonsensicalLimitIsRefused(double units, double hours)
    {
        await Assert.ThrowsAsync<InvalidOperationException>(
            () => _settings.SaveUnitLimitsAsync(Limits((decimal)units, (decimal)hours), _registrarId));
    }

    [Fact]
    public async Task AClientThatDoesNotKnowAboutTheseFields_LeavesThemAlone()
    {
        // The screen shipped before these two settings did. A client that sends neither must not
        // be read as sending zero, which would cap every subject at no units and stop the office
        // saving any subject at all.
        await _settings.SaveUnitLimitsAsync(Limits(6, 8), _registrarId);

        await _settings.SaveUnitLimitsAsync(
            new SaveUnitLimitSettingsDto { SummerMaxUnits = 10, GraduatingSummerMaxUnits = 14 }, _registrarId);

        var after = await _settings.GetUnitLimitsAsync();
        Assert.Equal((6m, 8m), (after.MaxSubjectUnits, after.MaxSubjectHours));
        Assert.Equal((10m, 14m), (after.SummerMaxUnits, after.GraduatingSummerMaxUnits));
        Assert.Equal(1, await _context.SchoolSettings.CountAsync());

        // And a 6-unit ceiling is still being enforced afterwards.
        var ex = await Assert.ThrowsAsync<ArgumentException>(() => _subjects.CreateAsync(Dto("IT 111", lecUnits: 7)));
        Assert.Contains("over the limit of 6", ex.Message);
    }

    [Fact]
    public async Task SavingOnlyTheSubjectLimits_LeavesTheSummerLimitsAlone()
    {
        await _settings.SaveUnitLimitsAsync(Limits(6, 8), _registrarId);
        var after = await _settings.GetUnitLimitsAsync();
        Assert.Equal((9m, 12m), (after.SummerMaxUnits, after.GraduatingSummerMaxUnits));
    }
}
