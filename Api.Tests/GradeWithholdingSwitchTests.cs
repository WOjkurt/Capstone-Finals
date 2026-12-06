using Api.Auth;
using Api.Domain.Enrollment;
using Api.Domain.Grading;
using Api.Domain.IdentityAccess;
using Api.DTOs.Grading;
using Api.DTOs.Setup;
using Api.Repositories;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Moq;
using Xunit;

namespace Api.Tests;

/// <summary>
/// The switch behind withholding a student's grades over an unpaid balance.
///
/// <para>
/// Hiding somebody's results until they pay is a school policy with real consequences for them,
/// and it went live on 2026-11-23 inferred from a design conversation rather than written down
/// by anyone who can decide it. These tests fix what the switch does, and -- the part that
/// matters most -- that it is ON unless somebody deliberately turns it off.
/// </para>
/// </summary>
public class GradeWithholdingSwitchTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly GradeService _grades;
    private readonly SchoolSettingsService _settings;

    private readonly Guid _student = Guid.NewGuid();
    private readonly Guid _registrar = Guid.NewGuid();
    private readonly Guid _termId = Guid.NewGuid();
    private Guid _studyLoadId;

    public GradeWithholdingSwitchTests()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase("Withhold_" + Guid.NewGuid()).Options;
        _context = new TestAppDbContext(options);

        _context.AcademicPrograms.Add(new AcademicProgram { ProgramID = 1, ProgramCode = "BSIT", ProgramName = "BS IT" });
        _context.AcademicTerms.Add(new AcademicTerm
        {
            TermID = _termId,
            SchoolYear = "2026-2027",
            Semester = 1,
            IsActive = true,
            // Released, so that the term-wide gate is out of the way and these tests are only
            // about the money one. Three separate things can hide a mark; this file is about
            // exactly one of them.
            GradesReleasedAt = DateTime.UtcNow,
        });

        _context.Users.Add(new User { UserID = _student, FirebaseUID = "fb-s", Email = "s@dbtc-cebu.edu.ph", Role = RoleUtils.Student, IsActive = true });
        _context.UserDetails.Add(new UserDetails { UserDetailID = Guid.NewGuid(), UserID = _student, Firstname = "Ana", Lastname = "Cruz", ProgramID = 1 });
        _context.Users.Add(new User { UserID = _registrar, FirebaseUID = "fb-r", Email = "r@dbtc-cebu.edu.ph", Role = RoleUtils.Registrar, IsActive = true });
        _context.UserDetails.Add(new UserDetails { UserDetailID = Guid.NewGuid(), UserID = _registrar, Firstname = "Rita", Lastname = "Reg" });

        var subjectId = Guid.NewGuid();
        var classId = Guid.NewGuid();
        _studyLoadId = Guid.NewGuid();
        _context.Subjects.Add(new Subject
        { SubjectID = subjectId, SubjectCode = "IT 101", SubjectTitle = "Intro", LecUnits = 3, ProgramID = 1, YearLevel = 1, DefaultSemester = 1 });
        _context.Classes.Add(new Class
        { ClassID = classId, SubjectID = subjectId, TermID = _termId, ClassName = "BSIT 1A", CreatedAt = DateTime.UtcNow });
        _context.StudyLoads.Add(new StudyLoad
        { StudyLoadID = _studyLoadId, UserID = _student, ClassID = classId, LoadStatus = StudyLoadStatus.Enrolled });
        _context.Grades.Add(new Grade
        {
            GradeID = Guid.NewGuid(),
            StudyLoadID = _studyLoadId,
            FinalGrade = 1.5m,
            Remarks = 1,
            SubmittedByUserID = _registrar,
            DateSubmitted = DateTime.UtcNow,
        });
        _context.SaveChanges();

        var clearance = new Mock<IGradeClearanceService>();
        clearance.Setup(c => c.IsClearedAsync(It.IsAny<Guid>(), It.IsAny<Guid>())).ReturnsAsync(true);
        _grades = new GradeService(_context, new GradeRepository(_context), clearance.Object,
            new Mock<IProgramScopingService>().Object);
        _settings = new SchoolSettingsService(_context);
    }

    public void Dispose() => _context.Dispose();

    private void Hold() => _context.EnrollmentHolds.Add(new EnrollmentHold
    {
        HoldID = Guid.NewGuid(),
        UserID = _student,
        Reason = EnrollmentHoldReasons.UnpaidBalance,
        AddedByUserID = _registrar,
        AddedAt = DateTime.UtcNow,
    });

    /// What the student's own grades screen asks for. The list path, not the single-study-load
    /// one, because the list is what they actually open -- and both gates are enforced on both,
    /// which is the point of there being two tests files' worth of them.
    private Task<List<GradeResponseDto>> ReadOwnGrades() =>
        _grades.GetByStudentIdAsync(_student, _termId, _student, RoleUtils.Student);

    // ── The default ──────────────────────────────────────────────────────────

    [Fact]
    public async Task WithNoSettingsRowAtAll_TheHoldStillWithholds()
    {
        // A school that has never opened the screen has not chosen anything, and the answer
        // then must be what the system has always done -- not "off because the row is missing".
        Hold();
        await _context.SaveChangesAsync();

        Assert.Empty(await ReadOwnGrades());
    }

    [Fact]
    public async Task ANewSettingsRowHasItOn()
    {
        Assert.True(new SchoolSettings().WithholdGradesOnUnpaidBalance);
        Assert.True((await _settings.GetGradeWithholdingAsync()).WithholdOnUnpaidBalance);
    }

    // ── The switch ───────────────────────────────────────────────────────────

    [Fact]
    public async Task TurnedOff_AHeldStudentSeesTheirGrade()
    {
        Hold();
        await _context.SaveChangesAsync();
        await _settings.SaveGradeWithholdingAsync(
            new SaveGradeWithholdingDto { WithholdOnUnpaidBalance = false }, _registrar);

        var grades = await ReadOwnGrades();

        Assert.Single(grades);
        Assert.Equal(1.5m, grades[0].FinalGrade);
    }

    [Fact]
    public async Task TurnedBackOn_TheyAreWithheldAgain()
    {
        Hold();
        await _context.SaveChangesAsync();
        await _settings.SaveGradeWithholdingAsync(
            new SaveGradeWithholdingDto { WithholdOnUnpaidBalance = false }, _registrar);
        Assert.Single(await ReadOwnGrades());

        await _settings.SaveGradeWithholdingAsync(
            new SaveGradeWithholdingDto { WithholdOnUnpaidBalance = true }, _registrar);

        Assert.Empty(await ReadOwnGrades());
    }

    [Fact]
    public async Task WithTheSwitchOn_AStudentWithNoHoldIsUnaffected()
    {
        // The switch is about the hold, not about grades in general.
        Assert.Single(await ReadOwnGrades());
    }

    [Fact]
    public async Task TurningItOffIsRecordedAgainstWhoeverDidIt()
    {
        var saved = await _settings.SaveGradeWithholdingAsync(
            new SaveGradeWithholdingDto { WithholdOnUnpaidBalance = false }, _registrar);

        Assert.False(saved.WithholdOnUnpaidBalance);
        Assert.Equal("Rita Reg", saved.UpdatedBy);
        Assert.NotNull(saved.UpdatedAt);
    }

    [Fact]
    public async Task TheSwitchDoesNotTouchTheRegistrarsOwnClearance()
    {
        // Two gates, one switch. Turning the money one off must not open the Registrar's.
        var clearance = new Mock<IGradeClearanceService>();
        clearance.Setup(c => c.IsClearedAsync(It.IsAny<Guid>(), It.IsAny<Guid>())).ReturnsAsync(false);
        var grades = new GradeService(_context, new GradeRepository(_context), clearance.Object,
            new Mock<IProgramScopingService>().Object);

        await _settings.SaveGradeWithholdingAsync(
            new SaveGradeWithholdingDto { WithholdOnUnpaidBalance = false }, _registrar);

        // Not cleared by the Registrar, so still nothing -- the money switch did not open it.
        Assert.Empty(await grades.GetByStudentIdAsync(_student, _termId, _student, RoleUtils.Student));
    }

    // ── Who submitted it ─────────────────────────────────────────────────────

    [Fact]
    public async Task AStudentWhoCannotSeeTheSubmittersAccount_StillSeesTheGrade()
    {
        // On the live database a student's row-level security shows them their own Users row
        // and nobody else's, so the Registrar who imported every grade is invisible to them.
        // The grade query used to load the submitter through a required relationship -- an inner
        // join -- and every grade was joined away: seven terms released and cleared, and an
        // empty My Grades. A submitter with no Users row is what that security makes of it.
        var grade = await _context.Grades.SingleAsync(g => g.StudyLoadID == _studyLoadId);
        grade.SubmittedByUserID = Guid.NewGuid();
        await _context.SaveChangesAsync();
        _context.ChangeTracker.Clear();

        var grades = await ReadOwnGrades();

        Assert.Single(grades);
        Assert.Equal(1.5m, grades[0].FinalGrade);
        Assert.Single(await _grades.GetByStudentIdAsync(_student, null, _student, RoleUtils.Student));
    }
}
