using Api.Auth;
using Api.Constants;
using Api.Domain.Enrollment;
using Api.Domain.IdentityAccess;
using Api.DTOs.Class;
using Api.DTOs.StudyLoad;
using Api.Repositories;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using Moq;
using Xunit;

namespace Api.Tests;

/// <summary>
/// Every way a subject gets onto a study load, or changes on it, makes the same checks. Each test
/// is one of the gaps found on 21 Dec: Force approving what nobody was shown, Re-enroll checking
/// nothing, Finalize taking a subject twice, adding one subject ignoring the unit limit, a class
/// of another term, corequisites, and moving a class onto its students' other classes.
/// </summary>
public class StudyLoadSafeguardTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly StudyLoadService _service;
    private readonly Guid _student = Guid.NewGuid();
    private readonly Guid _registrar = Guid.NewGuid();
    private readonly Guid _term = Guid.NewGuid();
    private readonly Guid _otherTerm = Guid.NewGuid();

    public StudyLoadSafeguardTests()
    {
        _context = new TestAppDbContext(new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase("Safeguards_" + Guid.NewGuid()).Options);
        var clearance = new Mock<IGradeClearanceService>();
        clearance.Setup(c => c.IsClearedAsync(It.IsAny<Guid>(), It.IsAny<Guid>())).ReturnsAsync(true);
        _service = new StudyLoadService(_context, new StudyLoadRepository(_context), clearance.Object, NullLogger<StudyLoadService>.Instance);

        _context.Users.Add(new User { UserID = _student, Email = "ana@dbtc-cebu.edu.ph", FirebaseUID = "ana", Role = 5, IsActive = true });
        _context.AcademicTerms.AddRange(
            new AcademicTerm { TermID = _term, SchoolYear = "2026-2027", Semester = 1, IsActive = true },
            new AcademicTerm { TermID = _otherTerm, SchoolYear = "2026-2027", Semester = 2 });
        _context.SaveChanges();
    }

    public void Dispose() => _context.Dispose();

    private async Task<Subject> SubjectAsync(string code, decimal units = 3, int yearLevel = 1)
    {
        var subject = new Subject
        {
            SubjectID = Guid.NewGuid(), SubjectCode = code, SubjectTitle = code + " title", LecUnits = units,
            ProgramID = 1, YearLevel = yearLevel, DefaultSemester = 1
        };
        _context.Subjects.Add(subject);
        await _context.SaveChangesAsync();
        return subject;
    }

    private async Task<Guid> ClassAsync(Subject subject, string days, string start, string end, Guid? term = null, string section = "BSIT 1A")
    {
        var cls = new Class { ClassID = Guid.NewGuid(), SubjectID = subject.SubjectID, TermID = term ?? _term, ClassName = section };
        _context.AddRange(cls, new ClassSchedule
        {
            ScheduleID = Guid.NewGuid(), ClassID = cls.ClassID, DaysOfWeek = days,
            StartTime = TimeOnly.Parse(start), EndTime = TimeOnly.Parse(end), Room = "R" + subject.SubjectCode
        });
        await _context.SaveChangesAsync();
        return cls.ClassID;
    }

    private async Task<Guid> ClassAsync(string code, string days, string start, string end) =>
        await ClassAsync(await SubjectAsync(code), days, start, end);

    private async Task<Guid> LoadAsync(Guid classId, int status, Guid? student = null)
    {
        var load = new StudyLoad { StudyLoadID = Guid.NewGuid(), UserID = student ?? _student, ClassID = classId, LoadStatus = status, CreatedAt = DateTime.UtcNow };
        _context.StudyLoads.Add(load);
        await _context.SaveChangesAsync();
        return load.StudyLoadID;
    }

    private async Task PrerequisiteAsync(Subject subject, Subject requires, int type = RequisiteTypeConstants.Prerequisite)
    {
        _context.SubjectPrerequisites.Add(new SubjectPrerequisite
        {
            PrerequisiteID = Guid.NewGuid(), SubjectID = subject.SubjectID, PrerequisiteSubjectID = requires.SubjectID, RequisiteType = type
        });
        await _context.SaveChangesAsync();
    }

    private Task<EnrollSingleResponseDto> ForceAsync(Guid classId, params string[] acknowledged) => _service.EnrollSingleAsync(
        new EnrollSingleRequestDto
        {
            UserId = _student, ClassId = classId, Force = true, ForceReason = "Approved by the College Head", AsPending = true,
            AcknowledgedCodes = acknowledged.ToList()
        }, _registrar, RoleUtils.Registrar);

    private async Task<int> StatusOf(Guid loadId) => (await _context.StudyLoads.AsNoTracking().SingleAsync(l => l.StudyLoadID == loadId)).LoadStatus;

    // ── B1: Force approves only what the window showed ────────────────────────

    [Fact]
    public async Task ForcingAMissingPrerequisite_DoesNotApproveAClashNobodyWasShown()
    {
        var basics = await SubjectAsync("IT 101");
        var advanced = await SubjectAsync("IT 201");
        await PrerequisiteAsync(advanced, basics);
        await LoadAsync(await ClassAsync("GE 101", "M/W/F", "09:00", "10:00"), StudyLoadStatus.Pending);
        var cls = await ClassAsync(advanced, "M", "09:00", "10:30");

        var first = await ForceAsync(cls, EnrollmentRuleCodes.PrerequisiteNotTaken);

        Assert.False(first.Success);
        Assert.Contains(first.Findings, f => f.Code == EnrollmentRuleCodes.ScheduleConflict);
        Assert.Contains(first.Warnings, w => w.StartsWith("Not forced yet"));
        Assert.False(await _context.StudyLoads.AnyAsync(l => l.ClassID == cls));

        // Shown both, forced both.
        var second = await ForceAsync(cls, EnrollmentRuleCodes.PrerequisiteNotTaken, EnrollmentRuleCodes.ScheduleConflict);
        Assert.True(second.Success);
    }

    [Fact]
    public async Task TheSameSubjectTwiceInATerm_CannotBeForced()
    {
        var subject = await SubjectAsync("IT 101");
        await LoadAsync(await ClassAsync(subject, "M", "08:00", "09:00"), StudyLoadStatus.Enrolled);
        var otherSection = await ClassAsync(subject, "T", "08:00", "09:00", section: "BSIT 1B");

        var result = await ForceAsync(otherSection, EnrollmentRuleCodes.SameSubjectThisTerm);

        Assert.False(result.Success);
        Assert.False(Assert.Single(result.Findings).CanForce);
    }

    // ── B2: Re-enroll makes the checks adding does ────────────────────────────

    [Fact]
    public async Task ReEnrolling_ASubjectAlreadyTakenInAnotherSection_IsRefused()
    {
        var subject = await SubjectAsync("IT 101");
        var dropped = await LoadAsync(await ClassAsync(subject, "M", "08:00", "09:00"), StudyLoadStatus.Dropped);
        await LoadAsync(await ClassAsync(subject, "T", "08:00", "09:00", section: "BSIT 1B"), StudyLoadStatus.Enrolled);

        var error = await Assert.ThrowsAsync<InvalidOperationException>(() => _service.UpdateStatusAsync(dropped, StudyLoadStatus.Enrolled));

        Assert.Contains("already on the student's load", error.Message);
        Assert.Equal(StudyLoadStatus.Dropped, await StatusOf(dropped));
    }

    [Fact]
    public async Task ReEnrolling_IntoAClash_IsRefused_AndOtherwiseWorks()
    {
        var dropped = await LoadAsync(await ClassAsync("IT 101", "M/W/F", "08:00", "09:00"), StudyLoadStatus.Dropped);
        var since = await LoadAsync(await ClassAsync("IT 102", "W", "08:30", "09:30"), StudyLoadStatus.Enrolled);

        var error = await Assert.ThrowsAsync<InvalidOperationException>(() => _service.UpdateStatusAsync(dropped, StudyLoadStatus.Enrolled));
        Assert.Contains("Schedule conflict with IT 102", error.Message);
        Assert.Equal(StudyLoadStatus.Dropped, await StatusOf(dropped));

        await _service.UpdateStatusAsync(since, StudyLoadStatus.Dropped);
        await _service.UpdateStatusAsync(dropped, StudyLoadStatus.Enrolled);
        Assert.Equal(StudyLoadStatus.Enrolled, await StatusOf(dropped));
    }

    [Theory]
    [InlineData(StudyLoadStatus.Pending)]
    [InlineData(StudyLoadStatus.Rejected)]
    public async Task PendingOrRejected_CannotBeMadeEnrolledThroughTheStatusEndpoint(int status)
    {
        var load = await LoadAsync(await ClassAsync("IT 101", "M", "08:00", "09:00"), status);

        await Assert.ThrowsAsync<InvalidOperationException>(() => _service.UpdateStatusAsync(load, StudyLoadStatus.Enrolled));
        Assert.Equal(status, await StatusOf(load));
    }

    // ── B3: Finalize does not take one subject twice ──────────────────────────

    [Fact]
    public async Task Finalize_RefusesTwoPendingSectionsOfOneSubject()
    {
        var subject = await SubjectAsync("IT 101");
        await LoadAsync(await ClassAsync(subject, "M", "08:00", "09:00"), StudyLoadStatus.Pending);
        await LoadAsync(await ClassAsync(subject, "T", "08:00", "09:00", section: "BSIT 1B"), StudyLoadStatus.Pending);

        var result = await _service.FinalizeBatchAsync(new FinalizeStudyLoadsRequestDto { UserId = _student, TermId = _term }, _registrar, RoleUtils.Registrar);

        Assert.False(result.Success);
        var finding = Assert.Single(result.Findings);
        Assert.Equal(EnrollmentRuleCodes.SameSubjectThisTerm, finding.Code);
        Assert.Contains("BSIT 1A", finding.Message);
        Assert.All(await _context.StudyLoads.AsNoTracking().ToListAsync(), l => Assert.Equal(StudyLoadStatus.Pending, l.LoadStatus));
    }

    // ── B4: adding one subject checks the unit limit ──────────────────────────

    [Fact]
    public async Task AddingOneSubjectOverTheLimit_IsRefused_AndForcingRecordsTheOverloadApproval()
    {
        _context.UserDetails.Add(new UserDetails { UserDetailID = Guid.NewGuid(), UserID = _student, Firstname = "Ana", Lastname = "Cruz", ProgramID = 1, YearLevel = 1 });
        await SubjectAsync("IT 401", yearLevel: 4);   // so she is not graduating
        var regular = await ClassAsync(await SubjectAsync("IT 101", units: 6), "M", "08:00", "09:00");
        var extra = await ClassAsync(await SubjectAsync("IT 102", units: 3, yearLevel: 2), "T", "08:00", "09:00");
        await LoadAsync(regular, StudyLoadStatus.Enrolled);   // the curriculum load: 6 units

        var refused = await _service.EnrollSingleAsync(new EnrollSingleRequestDto { UserId = _student, ClassId = extra, AsPending = true }, _registrar, RoleUtils.Registrar);
        Assert.False(refused.Success);
        Assert.Equal(EnrollmentRuleCodes.UnitLimit, Assert.Single(refused.Findings).Code);

        Assert.True((await ForceAsync(extra, EnrollmentRuleCodes.UnitLimit)).Success);
        var approval = await _context.OverloadApprovals.SingleAsync(o => o.UserID == _student && o.TermID == _term);
        Assert.Equal(9m, approval.Units);
        Assert.Equal("Approved by the College Head", approval.Reason);
    }

    // ── B6: a class of another term is not saved under this one ───────────────

    [Fact]
    public async Task SavingAClassOfAnotherTerm_IsRefused()
    {
        var elsewhere = await ClassAsync(await SubjectAsync("IT 101"), "M", "08:00", "09:00", term: _otherTerm);

        var error = await Assert.ThrowsAsync<InvalidOperationException>(() => _service.EnrollBatchAsync(
            new EnrollBatchRequestDto { UserId = _student, TermId = _term, ClassIds = { elsewhere } }, _registrar, RoleUtils.Registrar));

        Assert.Contains("another term", error.Message);
        Assert.False(await _context.StudyLoads.AnyAsync());
    }

    // ── Q7: corequisites ──────────────────────────────────────────────────────

    [Fact]
    public async Task Batch_RefusesASubjectWithoutItsCorequisite_ButTakesThePairTogether()
    {
        var lab = await SubjectAsync("PHYS 1L");
        var lecture = await SubjectAsync("PHYS 1");
        await PrerequisiteAsync(lecture, lab, RequisiteTypeConstants.Corequisite);
        var lectureClass = await ClassAsync(lecture, "M", "08:00", "09:00");
        var labClass = await ClassAsync(lab, "T", "08:00", "11:00");

        var alone = Assert.Single(await _service.EnrollBatchAsync(
            new EnrollBatchRequestDto { UserId = _student, TermId = _term, ClassIds = { lectureClass } }, _registrar, RoleUtils.Registrar));
        Assert.False(alone.Enrolled);
        Assert.Equal(EnrollmentRuleCodes.CorequisiteMissing, Assert.Single(alone.Findings).Code);

        var pair = await _service.EnrollBatchAsync(
            new EnrollBatchRequestDto { UserId = _student, TermId = _term, ClassIds = { lectureClass, labClass } }, _registrar, RoleUtils.Registrar);
        Assert.All(pair, r => Assert.True(r.Enrolled));
    }

    // ── K5: a pending subject is not called enrolled ──────────────────────────

    [Fact]
    public async Task ProposedBlock_TellsPendingFromEnrolled()
    {
        _context.UserDetails.Add(new UserDetails { UserDetailID = Guid.NewGuid(), UserID = _student, Firstname = "Ana", Lastname = "Cruz", ProgramID = 1, YearLevel = 1 });
        var pending = await SubjectAsync("IT 101");
        var enrolled = await SubjectAsync("IT 102");
        await LoadAsync(await ClassAsync(pending, "M", "08:00", "09:00"), StudyLoadStatus.Pending);
        await LoadAsync(await ClassAsync(enrolled, "T", "08:00", "09:00"), StudyLoadStatus.Enrolled);

        var block = await _service.GetProposedBlockAsync(_student, _term);

        var p = block.Single(b => b.SubjectCode == "IT 101");
        var e = block.Single(b => b.SubjectCode == "IT 102");
        Assert.True(p.AlreadyEnrolledThisTerm && p.PendingThisTerm);
        Assert.True(e.AlreadyEnrolledThisTerm && !e.PendingThisTerm);
    }

    // ── Q8: moving a class checks the students already in it ──────────────────

    [Fact]
    public async Task MovingAClass_OntoItsStudentsOtherClass_IsRefused_AndNamesThem()
    {
        _context.UserDetails.Add(new UserDetails { UserDetailID = Guid.NewGuid(), UserID = _student, Firstname = "Ana", Lastname = "Cruz" });
        var moving = await ClassAsync("IT 101", "M/W/F", "08:00", "09:00");
        var other = await ClassAsync("IT 102", "T/TH", "13:00", "14:30");
        await LoadAsync(moving, StudyLoadStatus.Enrolled);
        await LoadAsync(other, StudyLoadStatus.Pending);
        var schedules = new ClassScheduleService(_context, new ClassScheduleRepository(_context), new ClassRepository(_context));
        var scheduleId = (await _context.ClassSchedules.SingleAsync(s => s.ClassID == moving)).ScheduleID;

        var error = await Assert.ThrowsAsync<InvalidOperationException>(() => schedules.UpdateAsync(scheduleId, new CreateClassScheduleDto
        {
            ClassID = moving, DaysOfWeek = "TH", StartTime = new TimeOnly(14, 0), EndTime = new TimeOnly(15, 0), Room = "RIT 101"
        }));
        Assert.Contains("Ana Cruz (IT 102 T/TH 1:00 PM-2:30 PM)", error.Message);

        // A time that is free for her saves.
        await schedules.UpdateAsync(scheduleId, new CreateClassScheduleDto
        {
            ClassID = moving, DaysOfWeek = "TH", StartTime = new TimeOnly(15, 0), EndTime = new TimeOnly(16, 0), Room = "RIT 101"
        });
    }
}
