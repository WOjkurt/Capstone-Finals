using Api.Auth;
using Api.Common;
using Api.Domain.Enrollment;
using Api.Domain.IdentityAccess;
using Api.DTOs.StudyLoad;
using Api.Repositories;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using Moq;
using Xunit;

namespace Api.Tests;

/// <summary>
/// A student cannot be in two classes at once, however the subjects get onto the load. Adding one
/// subject always checked; adding several at once and finalizing did not (defense, 2026-12-12).
/// </summary>
public class StudentScheduleConflictTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly StudyLoadService _service;
    private readonly Guid _student = Guid.NewGuid();
    private readonly Guid _registrar = Guid.NewGuid();
    private readonly Guid _term = Guid.NewGuid();

    public StudentScheduleConflictTests()
    {
        _context = new TestAppDbContext(new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase("Clash_" + Guid.NewGuid()).Options);
        var clearance = new Mock<IGradeClearanceService>();
        clearance.Setup(c => c.IsClearedAsync(It.IsAny<Guid>(), It.IsAny<Guid>())).ReturnsAsync(true);
        _service = new StudyLoadService(_context, new StudyLoadRepository(_context), clearance.Object, NullLogger<StudyLoadService>.Instance);

        _context.Users.Add(new User { UserID = _student, Email = "ana@dbtc-cebu.edu.ph", FirebaseUID = "ana", Role = 5, IsActive = true });
        _context.AcademicTerms.Add(new AcademicTerm { TermID = _term, SchoolYear = "2026-2027", Semester = 1, IsActive = true });
        _context.SaveChanges();
    }

    public void Dispose() => _context.Dispose();

    private async Task<Guid> ClassAsync(string code, string days, string start, string end)
    {
        var subject = new Subject { SubjectID = Guid.NewGuid(), SubjectCode = code, SubjectTitle = code, LecUnits = 3, ProgramID = 1 };
        var cls = new Class { ClassID = Guid.NewGuid(), SubjectID = subject.SubjectID, TermID = _term, ClassName = "BSIT 1A" };
        _context.AddRange(subject, cls, new ClassSchedule
        {
            ScheduleID = Guid.NewGuid(), ClassID = cls.ClassID, DaysOfWeek = days,
            StartTime = TimeOnly.Parse(start), EndTime = TimeOnly.Parse(end), Room = "R" + code
        });
        await _context.SaveChangesAsync();
        return cls.ClassID;
    }

    private async Task<Guid> LoadAsync(Guid classId, int status, bool forced = false)
    {
        var load = new StudyLoad
        {
            StudyLoadID = Guid.NewGuid(), UserID = _student, ClassID = classId, LoadStatus = status,
            IsForced = forced, ForcedReason = forced ? "Approved by the College Head" : null, CreatedAt = DateTime.UtcNow
        };
        _context.StudyLoads.Add(load);
        await _context.SaveChangesAsync();
        return load.StudyLoadID;
    }

    private Task<List<EnrollBatchResponseDto>> BatchAsync(params Guid[] classes) => _service.EnrollBatchAsync(
        new EnrollBatchRequestDto { UserId = _student, TermId = _term, ClassIds = classes.ToList() }, _registrar, RoleUtils.Registrar);

    private Task<FinalizeStudyLoadsResponseDto> FinalizeAsync() => _service.FinalizeBatchAsync(
        new FinalizeStudyLoadsRequestDto { UserId = _student, TermId = _term }, _registrar, RoleUtils.Registrar);

    // ── Adding several at once ────────────────────────────────────────────────

    [Theory]
    [InlineData(StudyLoadStatus.Enrolled)]
    [InlineData(StudyLoadStatus.Pending)]
    public async Task Batch_RefusesAClassThatClashesWithTheLoad_AndSavesTheRest(int status)
    {
        await LoadAsync(await ClassAsync("IT 101", "M/W/F", "08:00", "09:00"), status);
        var clash = await ClassAsync("IT 102", "W", "08:30", "10:00");
        var fine = await ClassAsync("IT 103", "T/TH", "08:00", "09:00");

        var results = await BatchAsync(clash, fine);

        var refused = results.Single(r => r.ClassId == clash);
        Assert.False(refused.Enrolled);
        Assert.Equal("Schedule conflict with IT 101 (M/W/F 8:00 AM-9:00 AM)", Assert.Single(refused.Reasons));
        Assert.Equal(EnrollmentRuleCodes.ScheduleConflict, Assert.Single(refused.Findings).Code);
        Assert.True(results.Single(r => r.ClassId == fine).Enrolled);
        Assert.False(await _context.StudyLoads.AnyAsync(l => l.ClassID == clash));
    }

    [Fact]
    public async Task Batch_RefusesTheSecondOfTwoThatClashWithEachOther()
    {
        var first = await ClassAsync("IT 101", "T/TH", "13:00", "14:30");
        var second = await ClassAsync("IT 102", "TH", "14:00", "15:00");

        var results = await BatchAsync(first, second);

        Assert.True(results.Single(r => r.ClassId == first).Enrolled);
        Assert.Contains("Schedule conflict with IT 101", Assert.Single(results.Single(r => r.ClassId == second).Reasons));
    }

    [Fact]
    public async Task Batch_AllowsBackToBackClasses_AndADroppedSubjectsOldTime()
    {
        await LoadAsync(await ClassAsync("IT 100", "M/W/F", "09:00", "10:00"), StudyLoadStatus.Dropped);
        var first = await ClassAsync("IT 101", "M/W/F", "08:00", "09:00");
        var next = await ClassAsync("IT 102", "M/W/F", "09:00", "10:00");

        Assert.All(await BatchAsync(first, next), r => Assert.True(r.Enrolled));
    }

    // ── Finalizing ────────────────────────────────────────────────────────────

    [Fact]
    public async Task Finalize_RefusesTwoPendingLoadsThatClash_NamesItOnce_AndChangesNothing()
    {
        await LoadAsync(await ClassAsync("IT 101", "M/W/F", "08:00", "09:00"), StudyLoadStatus.Pending);
        await LoadAsync(await ClassAsync("IT 102", "F", "08:00", "11:00"), StudyLoadStatus.Pending);

        var result = await FinalizeAsync();

        Assert.False(result.Success);
        Assert.Equal(EnrollmentRuleCodes.ScheduleConflict, Assert.Single(result.Findings).Code);
        Assert.All(await _context.StudyLoads.AsNoTracking().ToListAsync(), l => Assert.Equal(StudyLoadStatus.Pending, l.LoadStatus));
    }

    [Fact]
    public async Task Finalize_RefusesAPendingLoadThatClashesWithAnEnrolledOne()
    {
        await LoadAsync(await ClassAsync("IT 101", "S", "08:00", "12:00"), StudyLoadStatus.Enrolled);
        await LoadAsync(await ClassAsync("IT 102", "S", "11:00", "13:00"), StudyLoadStatus.Pending);

        var finding = Assert.Single((await FinalizeAsync()).Findings);
        Assert.Contains("Schedule conflict with IT 101", finding.Message);
        Assert.Equal("IT 102", finding.SubjectCode);
    }

    [Fact]
    public async Task Finalize_AcceptsAClashThatWasForcedWithAReason()
    {
        await LoadAsync(await ClassAsync("IT 101", "M/W/F", "08:00", "09:00"), StudyLoadStatus.Pending);
        await LoadAsync(await ClassAsync("IT 102", "M", "08:00", "09:00"), StudyLoadStatus.Pending, forced: true);

        Assert.True((await FinalizeAsync()).Success);
    }

    [Fact]
    public async Task Finalize_StillWorks_WhenNothingClashes()
    {
        await LoadAsync(await ClassAsync("IT 101", "M/W/F", "08:00", "09:00"), StudyLoadStatus.Pending);
        await LoadAsync(await ClassAsync("IT 102", "T/TH", "08:00", "09:00"), StudyLoadStatus.Pending);

        Assert.Equal(2, (await FinalizeAsync()).FinalizedLoads.Count);
    }

    // ── Reading the days ──────────────────────────────────────────────────────

    [Theory]
    [InlineData("M/W/F", "F,M,W")]
    [InlineData("MWF", "F,M,W")]
    [InlineData("TTH", "T,TH")]
    [InlineData("t/th", "T,TH")]
    [InlineData("M, W", "M,W")]
    [InlineData("SU", "SU")]
    [InlineData("TBA", "TBA")]
    [InlineData("", "")]
    public void Days_AreReadHoweverTheyAreWritten(string written, string days) =>
        Assert.Equal(days, string.Join(",", ClassDays.Parse(written).Order(StringComparer.Ordinal)));
}
