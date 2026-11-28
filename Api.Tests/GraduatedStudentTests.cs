using Api.Auth;
using Api.Common;
using Api.Domain.Enrollment;
using Api.Domain.Grading;
using Api.Domain.IdentityAccess;
using Api.DTOs.Reenrollment;
using Api.Repositories;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Api.Tests;

/// <summary>
/// Finishing a course had no effect on anything. There was no graduated state in the system at
/// all -- every "graduated" in the code meant the school the student came FROM -- so somebody who
/// completed their program stayed a current student for ever: promoted to a sixth year at the end
/// of the year, listed as a candidate to graduate again next time, and able to enrol online.
///
/// <para>
/// Marking a student graduated deliberately does NOT disable their account. They still sign in
/// for their grades and to ask for documents; what ends is being somebody the school is still
/// teaching.
/// </para>
/// </summary>
public class GraduatedStudentTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly StudentRecordService _records;
    private readonly ReenrollmentService _reenrollment;
    private readonly Guid _ana = Guid.NewGuid();
    private readonly Guid _ben = Guid.NewGuid();
    private readonly Guid _registrar = Guid.NewGuid();
    private readonly AcademicTerm _first = new() { TermID = Guid.NewGuid(), SchoolYear = "2026-2027", Semester = 1 };
    private readonly AcademicTerm _second = new()
    {
        TermID = Guid.NewGuid(), SchoolYear = "2026-2027", Semester = 2,
        EnrollmentOpensOn = new DateOnly(2026, 11, 17), EnrollmentClosesOn = new DateOnly(2026, 11, 28),
    };
    private static readonly DateOnly Open = new(2026, 11, 20);
    private Guid _classId;

    public GraduatedStudentTests()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(databaseName: Guid.NewGuid().ToString())
            .Options;
        _context = new TestAppDbContext(options);
        _records = new StudentRecordService(_context);
        _reenrollment = new ReenrollmentService(_context);

        _context.AcademicPrograms.Add(new AcademicProgram { ProgramID = 1, ProgramCode = "BSIT", ProgramName = "BS Information Technology" });
        _context.AcademicTerms.AddRange(_first, _second);
        _context.Users.Add(new User { UserID = _registrar, FirebaseUID = "fb-r", Email = "r@dbtc-cebu.edu.ph", Role = RoleUtils.Registrar, IsActive = true });
        _context.UserDetails.Add(new UserDetails { UserDetailID = Guid.NewGuid(), UserID = _registrar, Firstname = "Rita", Lastname = "Reg" });

        var subject = new Subject { SubjectID = Guid.NewGuid(), SubjectCode = "IT 401", SubjectTitle = "Capstone", LecUnits = 3, ProgramID = 1, YearLevel = 4, DefaultSemester = 1 };
        _context.Subjects.Add(subject);
        var cls = new Class { ClassID = Guid.NewGuid(), SubjectID = subject.SubjectID, TermID = _first.TermID, ClassName = "BSIT 4A" };
        _context.Classes.Add(cls);
        _classId = cls.ClassID;

        AddStudent(_ana, "Ana");
        AddStudent(_ben, "Ben");
        _context.SaveChanges();
    }

    /// <summary>A fourth year who has been enrolled, so they are a plausible graduate.</summary>
    private void AddStudent(Guid id, string first)
    {
        _context.Users.Add(new User { UserID = id, FirebaseUID = "fb" + id, Email = first.ToLower() + "@dbtc-cebu.edu.ph", Role = RoleUtils.Student, IsActive = true });
        _context.UserDetails.Add(new UserDetails
        {
            UserDetailID = Guid.NewGuid(), UserID = id, Firstname = first, Lastname = "Cruz",
            ProgramID = 1, YearLevel = 4, IsRegular = false, IrregularSince = DateTime.UtcNow.AddYears(-1),
        });
        var response = new EnrollmentResponse { ResponseID = Guid.NewGuid(), Timestamp = DateTime.UtcNow.AddYears(-4), EmailAddress = first + "@gmail.com", IsProcessed = true };
        var app = new EnrollmentApplication
        {
            ApplicationID = Guid.NewGuid(), ResponseID = response.ResponseID, ProgramID = 1, TermID = _first.TermID,
            Status = EnrollmentApplicationStatus.Active, StudentUserID = id, CreatedAt = DateTime.UtcNow.AddYears(-4),
        };
        var form = new EnrollmentForm
        {
            EnrollmentID = Guid.NewGuid(), ApplicationID = app.ApplicationID,
            FirstName = first, MiddleName = "", LastName = "Cruz", Suffix = "",
            DateOfBirth = new DateOnly(2004, 3, 14), PlaceOfBirth = "Cebu City", Sex = "Female", CivilStatus = "Single",
            Nationality = "Filipino", MobileNumber = "09171111111", Barangay = "Pardo", CityMunicipality = "Cebu City",
            Province = "Cebu", ZipCode = "6000", LastSchoolAttended = "Abellana NHS", SchoolAddress = "",
            YearGraduated = new DateOnly(2022, 3, 1), PreviousCollege = "", PreviousCourse = "", YearLevel = 4,
        };
        _context.EnrollmentResponses.Add(response);
        _context.EnrollmentApplications.Add(app);
        _context.EnrollmentForms.Add(form);
        _context.StudyLoads.Add(new StudyLoad { StudyLoadID = Guid.NewGuid(), UserID = id, ClassID = _classId, LoadStatus = StudyLoadStatus.Enrolled, CreatedAt = DateTime.UtcNow });
        _context.GradeClearances.Add(new GradeClearance { ClearanceID = Guid.NewGuid(), UserID = id, TermID = _first.TermID, IsCleared = true });
    }

    public void Dispose()
    {
        _context.Database.EnsureDeleted();
        _context.Dispose();
    }

    private Task<Api.DTOs.Records.GraduationDto> Graduate(Guid id, DateOnly? on) =>
        _records.SetGraduatedAsync(id, on ?? new DateOnly(2026, 6, 1), _registrar);

    // ── Marking it ───────────────────────────────────────────────────────────

    [Fact]
    public async Task MarkingAStudentGraduated_RecordsTheDayAndWhoDidIt()
    {
        var result = await Graduate(_ana, new DateOnly(2026, 6, 1));

        Assert.True(result.HasGraduated);
        Assert.Equal(new DateOnly(2026, 6, 1), result.GraduatedOn);
        Assert.Equal("Rita Reg", result.MarkedByName);
        Assert.Equal("Ana Cruz", result.FullName);
    }

    /// <summary>The account stays usable: a graduate still needs their grades and their documents.</summary>
    [Fact]
    public async Task Graduating_DoesNotDisableTheAccount()
    {
        await Graduate(_ana, null);

        var user = await _context.Users.AsNoTracking().SingleAsync(u => u.UserID == _ana);
        Assert.True(user.IsActive);
    }

    [Fact]
    public async Task TheMarkCanBeTakenBackOff_WhenItWasTheWrongStudent()
    {
        await Graduate(_ana, null);

        var undone = await _records.SetGraduatedAsync(_ana, null, _registrar);

        Assert.False(undone.HasGraduated);
        Assert.Null(undone.GraduatedOn);
        Assert.Null(undone.MarkedByName);
    }

    [Fact]
    public async Task AGraduationDateInTheFuture_IsRefused()
    {
        var ex = await Assert.ThrowsAsync<InvalidOperationException>(
            () => _records.SetGraduatedAsync(_ana, SchoolClock.Today().AddDays(1), _registrar));

        Assert.Contains("future", ex.Message);
        Assert.False((await _records.GetGraduationAsync(_ana)).HasGraduated);
    }

    /// <summary>
    /// Nearly always the wrong person picked out of a search: somebody who has never been
    /// enrolled in a single subject cannot have finished a course.
    /// </summary>
    [Fact]
    public async Task AStudentWhoWasNeverEnrolled_CannotHaveGraduated()
    {
        var stranger = Guid.NewGuid();
        _context.Users.Add(new User { UserID = stranger, FirebaseUID = "fb-x", Email = "x@dbtc-cebu.edu.ph", Role = RoleUtils.Student, IsActive = true });
        _context.UserDetails.Add(new UserDetails { UserDetailID = Guid.NewGuid(), UserID = stranger, Firstname = "New", Lastname = "Student", ProgramID = 1, YearLevel = 1 });
        await _context.SaveChangesAsync();

        var ex = await Assert.ThrowsAsync<InvalidOperationException>(
            () => _records.SetGraduatedAsync(stranger, new DateOnly(2026, 6, 1), _registrar));

        Assert.Contains("never been enrolled", ex.Message);
    }

    [Fact]
    public async Task MarkingSomebodyWhoIsNotAStudent_IsRefused()
        => await Assert.ThrowsAsync<KeyNotFoundException>(
            () => _records.SetGraduatedAsync(_registrar, new DateOnly(2026, 6, 1), _registrar));

    // ── What it stops ────────────────────────────────────────────────────────

    /// <summary>
    /// The one that matters most: before this, a graduate could enrol again, and nothing in the
    /// eligibility checks would have said a word about it.
    /// </summary>
    [Fact]
    public async Task AGraduate_CannotEnrolOnline_AndIsToldWhy()
    {
        Assert.Equal(ReenrollmentStates.Ready, (await _reenrollment.GetStatusAsync(_ana, Open)).State);

        await Graduate(_ana, new DateOnly(2026, 6, 1));

        var status = await _reenrollment.GetStatusAsync(_ana, Open);
        Assert.Equal(ReenrollmentStates.NotEligible, status.State);
        Assert.Contains(status.Reasons, r => r.Contains("graduated on June 1, 2026"));
    }

    [Fact]
    public async Task AGraduate_CannotBeSubmittedThroughTheService_Either()
    {
        var ready = await _reenrollment.GetStatusAsync(_ana, Open);
        var dto = new SubmitReenrollmentDto
        {
            TermId = ready.TermId!.Value, YearLevel = 4, Form = ready.Form!, Contacts = ready.Contacts, Confirmed = true,
        };
        await Graduate(_ana, new DateOnly(2026, 6, 1));

        var ex = await Assert.ThrowsAsync<InvalidOperationException>(() => _reenrollment.SubmitAsync(_ana, dto, Open));

        Assert.Contains("graduated", ex.Message);
    }

    /// <summary>A graduate is finished, not behind: they are not promoted to a fifth or sixth year.</summary>
    [Fact]
    public async Task AGraduate_IsNotOfferedAYearLevelPromotion()
    {
        var clearance = new Moq.Mock<IGradeClearanceService>();
        var loads = new StudyLoadService(_context, new StudyLoadRepository(_context), clearance.Object,
            NullLogger<StudyLoadService>.Instance);
        Assert.Equal(2, (await loads.GetYearLevelSuggestionsAsync(1, null)).Count);

        await Graduate(_ana, null);

        var suggestions = await loads.GetYearLevelSuggestionsAsync(1, null);
        Assert.Single(suggestions);
        Assert.DoesNotContain(suggestions, s => s.UserId == _ana);
    }

    /// <summary>
    /// Otherwise the same finished students head the candidate list every year and the real
    /// candidates sit underneath them.
    /// </summary>
    [Fact]
    public async Task AGraduate_IsNoLongerACandidateToGraduate()
    {
        var before = await _records.GetGraduationCandidatesAsync(1);
        Assert.Contains(before.Rows, c => c.UserId == _ana);

        await Graduate(_ana, null);

        var after = await _records.GetGraduationCandidatesAsync(1);
        Assert.DoesNotContain(after.Rows, c => c.UserId == _ana);
        Assert.Contains(after.Rows, c => c.UserId == _ben);
    }

    /// <summary>Chasing a graduate to take six units of back majors helps nobody.</summary>
    [Fact]
    public async Task AGraduate_DropsOffTheIrregularList()
    {
        Assert.Equal(2, (await _records.GetIrregularStudentsAsync()).Count);

        await Graduate(_ana, null);

        var irregular = await _records.GetIrregularStudentsAsync();
        Assert.Single(irregular);
        Assert.DoesNotContain(irregular, s => s.UserId == _ana);
    }

    // ── Leaving before finishing ─────────────────────────────────────────────
    //
    // The other way of ceasing to be a student. Everything that ignores a graduate has to ignore
    // somebody who left as well, which is why both are asked through one expression.

    private Task<Api.DTOs.Records.DepartureDto> Leave(Guid id, string reason = StudentDeparture.Transferred, string? to = "University of San Carlos") =>
        _records.SetDepartureAsync(id, new Api.DTOs.Records.SetDepartureDto
        {
            LeftOn = new DateOnly(2026, 10, 15), Reason = reason, LeftFor = to,
        }, _registrar);

    [Fact]
    public async Task MarkingAStudentAsLeft_RecordsWhenWhyAndWhereTo()
    {
        var result = await Leave(_ana);

        Assert.True(result.HasLeft);
        Assert.Equal(new DateOnly(2026, 10, 15), result.LeftOn);
        Assert.Equal(StudentDeparture.Transferred, result.Reason);
        Assert.Equal("Transferred to another school", result.ReasonLabel);
        Assert.Equal("University of San Carlos", result.LeftFor);
        Assert.Equal("Rita Reg", result.MarkedByName);
    }

    [Fact]
    public async Task ALeaverCannotEnrolOnline_AndIsToldWhy()
    {
        await Leave(_ana);

        var status = await _reenrollment.GetStatusAsync(_ana, Open);
        Assert.Equal(ReenrollmentStates.NotEligible, status.State);
        Assert.Contains(status.Reasons, r => r.Contains("left DBTC on October 15, 2026"));
    }

    [Fact]
    public async Task ALeaver_IsNotPromoted_NotACandidate_AndNotChasedAsIrregular()
    {
        var clearance = new Moq.Mock<IGradeClearanceService>();
        var loads = new StudyLoadService(_context, new StudyLoadRepository(_context), clearance.Object,
            NullLogger<StudyLoadService>.Instance);

        await Leave(_ana);

        Assert.DoesNotContain(await loads.GetYearLevelSuggestionsAsync(1, null), s => s.UserId == _ana);
        Assert.DoesNotContain((await _records.GetGraduationCandidatesAsync(1)).Rows, c => c.UserId == _ana);
        Assert.DoesNotContain(await _records.GetIrregularStudentsAsync(), s => s.UserId == _ana);
    }

    [Fact]
    public async Task Leaving_DoesNotDisableTheAccount()
    {
        await Leave(_ana);

        Assert.True((await _context.Users.AsNoTracking().SingleAsync(u => u.UserID == _ana)).IsActive);
    }

    [Fact]
    public async Task TheLeavingMarkCanBeTakenBackOff()
    {
        await Leave(_ana);

        var undone = await _records.SetDepartureAsync(_ana, new Api.DTOs.Records.SetDepartureDto { LeftOn = null }, _registrar);

        Assert.False(undone.HasLeft);
        Assert.Null(undone.Reason);
        Assert.Null(undone.LeftFor);
        Assert.Equal(ReenrollmentStates.Ready, (await _reenrollment.GetStatusAsync(_ana, Open)).State);
    }

    /// <summary>
    /// Graduating and leaving are different endings. Holding both would make every "is this
    /// person still a student" answer ambiguous, and the certificates contradict each other.
    /// </summary>
    [Fact]
    public async Task AGraduateCannotAlsoBeMarkedAsHavingLeft()
    {
        await Graduate(_ana, null);

        var ex = await Assert.ThrowsAsync<InvalidOperationException>(() => Leave(_ana));

        Assert.Contains("graduated", ex.Message);
    }

    [Fact]
    public async Task ALeavingDateInTheFuture_IsRefused()
    {
        var ex = await Assert.ThrowsAsync<InvalidOperationException>(
            () => _records.SetDepartureAsync(_ana, new Api.DTOs.Records.SetDepartureDto
            {
                LeftOn = SchoolClock.Today().AddDays(1), Reason = StudentDeparture.Transferred,
            }, _registrar));

        Assert.Contains("future", ex.Message);
    }

    [Fact]
    public async Task LeavingWithoutSayingWhy_IsRefused()
    {
        var ex = await Assert.ThrowsAsync<InvalidOperationException>(
            () => _records.SetDepartureAsync(_ana, new Api.DTOs.Records.SetDepartureDto
            {
                LeftOn = new DateOnly(2026, 10, 15), Reason = "Vanished",
            }, _registrar));

        Assert.Contains("transferred", ex.Message);
    }

    /// <summary>
    /// What an Honorable Dismissal asserts: the span they were here, and that nothing stands
    /// against them. Reported, never used to refuse -- the office knows about accountabilities
    /// the system never sees.
    /// </summary>
    [Fact]
    public async Task TheDepartureCarriesWhatTheCertificateHasToState()
    {
        _context.EnrollmentHolds.Add(new EnrollmentHold
        {
            HoldID = Guid.NewGuid(), UserID = _ana, Reason = EnrollmentHoldReasons.UnpaidBalance,
            AddedByUserID = _registrar, AddedAt = DateTime.UtcNow,
        });
        await _context.SaveChangesAsync();

        var d = await _records.GetDepartureAsync(_ana);

        Assert.Equal("2026-2027 (1st Sem)", d.FirstTermLabel);
        Assert.Equal("2026-2027 (1st Sem)", d.LastTermLabel);
        Assert.Contains("Unpaid balance", d.OpenHolds);
        // Cleared for that term in the fixture, so nothing outstanding there.
        Assert.Empty(d.UnclearedTerms);
    }

    [Fact]
    public async Task AnOpenHoldDoesNotStopTheRegistrarMarkingThemGone()
    {
        _context.EnrollmentHolds.Add(new EnrollmentHold
        {
            HoldID = Guid.NewGuid(), UserID = _ana, Reason = EnrollmentHoldReasons.UnpaidBalance,
            AddedByUserID = _registrar, AddedAt = DateTime.UtcNow,
        });
        await _context.SaveChangesAsync();

        var result = await Leave(_ana);

        Assert.True(result.HasLeft);
        Assert.Contains("Unpaid balance", result.OpenHolds);
    }

    /// <summary>Everybody else carries on exactly as before.</summary>
    [Fact]
    public async Task MarkingOneStudent_LeavesTheRestAlone()
    {
        await Graduate(_ana, null);

        Assert.Equal(ReenrollmentStates.Ready, (await _reenrollment.GetStatusAsync(_ben, Open)).State);
        Assert.False((await _records.GetGraduationAsync(_ben)).HasGraduated);
    }
}
