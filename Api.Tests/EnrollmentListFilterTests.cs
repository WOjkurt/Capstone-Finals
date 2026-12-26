using Api.Domain.Enrollment;
using Api.DTOs.Enrollment;
using Api.Repositories;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Api.Tests;

/// <summary>
/// Narrowing the Enrollment list the way the office already narrows the system they use today:
/// school year, semester, grade level, student type, paid or not, department, and the dates a
/// record was confirmed between.
/// </summary>
public class EnrollmentListFilterTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly EnrollmentService _service;
    private readonly Guid _registrar = Guid.NewGuid();
    private readonly Guid _firstSem = Guid.NewGuid();
    private readonly Guid _secondSem = Guid.NewGuid();
    private readonly Guid _oldYear = Guid.NewGuid();

    public EnrollmentListFilterTests()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase("Filters_" + Guid.NewGuid()).Options;
        _context = new TestAppDbContext(options);

        var config = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["Auth:AllowedEmailDomain"] = "@dbtc-cebu.edu.ph" })
            .Build();

        _service = new EnrollmentService(
            _context,
            new EnrollmentResponseRepository(_context),
            new EnrollmentApplicationRepository(_context),
            new EnrollmentFormRepository(_context),
            new ContactRepository(_context),
            new UserDetailsRepository(_context),
            new UserRepository(_context),
            NullLogger<EnrollmentService>.Instance,
            config,
            new FakeMailer(),
            new FakeActivityLog().Service);

        _context.AcademicPrograms.AddRange(
            new AcademicProgram { ProgramID = 1, ProgramCode = "BSIT", ProgramName = "BS Information Technology" },
            new AcademicProgram { ProgramID = 2, ProgramCode = "BSME", ProgramName = "BS Mechanical Engineering" });
        _context.AcademicTerms.AddRange(
            new AcademicTerm { TermID = _firstSem, SchoolYear = "2026-2027", Semester = 1 },
            new AcademicTerm { TermID = _secondSem, SchoolYear = "2026-2027", Semester = 2 },
            new AcademicTerm { TermID = _oldYear, SchoolYear = "2025-2026", Semester = 2 });
        _context.SaveChanges();
    }

    public void Dispose() => _context.Dispose();

    /// <summary>One row on the list, with everything the filters look at.</summary>
    private async Task<Guid> RowAsync(
        string lastName,
        Guid termId,
        int programId = 1,
        int yearLevel = 1,
        bool returning = false,
        int status = EnrollmentApplicationStatus.Active,
        Guid? studentId = null,
        DateTime? confirmedAt = null)
    {
        var responseId = Guid.NewGuid();
        var applicationId = Guid.NewGuid();
        _context.EnrollmentResponses.Add(new EnrollmentResponse
        {
            ResponseID = responseId, EmailAddress = $"{lastName}@example.com",
            IsProcessed = true, Timestamp = DateTime.UtcNow
        });
        _context.EnrollmentApplications.Add(new EnrollmentApplication
        {
            ApplicationID = applicationId,
            ResponseID = responseId,
            ProgramID = programId,
            TermID = termId,
            Status = confirmedAt == null ? status : EnrollmentApplicationStatus.Confirmed,
            IsReturning = returning,
            StudentUserID = studentId,
            CreatedAt = DateTime.UtcNow,
            ConfirmedAt = confirmedAt,
            ConfirmedByUserID = confirmedAt == null ? null : _registrar,
        });
        _context.EnrollmentForms.Add(new EnrollmentForm
        {
            EnrollmentID = Guid.NewGuid(), ApplicationID = applicationId,
            FirstName = "Ana", MiddleName = "Santos", LastName = lastName, Suffix = "",
            DateOfBirth = new DateOnly(2005, 3, 14), PlaceOfBirth = "Cebu City", Sex = "Female",
            CivilStatus = "Single", Nationality = "Filipino", MobileNumber = "09171234567",
            Barangay = "Pardo", CityMunicipality = "Cebu City", Province = "Cebu", ZipCode = "6000",
            LastSchoolAttended = "Abellana NHS", SchoolAddress = "Cebu City",
            YearGraduated = new DateOnly(2024, 3, 1), PreviousCollege = "", PreviousCourse = "",
            AcademicYear = "2026-2027", YearLevel = yearLevel,
        });
        await _context.SaveChangesAsync();
        return applicationId;
    }

    private async Task<List<string>> NamesAsync(EnrollmentListFilterDto filter)
    {
        var rows = await _service.GetApplicationsAsync(filter);
        return rows.Select(r => r.Form?.LastName ?? "?").OrderBy(n => n).ToList();
    }

    // ── One filter at a time ──────────────────────────────────────────────────

    [Fact]
    public async Task AnEmptyFilterIsTheWholeList()
    {
        await RowAsync("Cruz", _firstSem);
        await RowAsync("Dela", _oldYear);

        Assert.Equal(new[] { "Cruz", "Dela" }, await NamesAsync(new EnrollmentListFilterDto()));
        Assert.True(new EnrollmentListFilterDto().IsEmpty);
    }

    // ── One student's own history ─────────────────────────────────────────────

    [Fact]
    public async Task ByStudentGivesThatStudentsEnrollmentsOnly()
    {
        var ana = Guid.NewGuid();
        var other = Guid.NewGuid();
        await RowAsync("Cruz", _oldYear, studentId: ana, confirmedAt: DateTime.UtcNow.AddYears(-1));
        await RowAsync("Cruz", _firstSem, studentId: ana, returning: true);
        await RowAsync("Santos", _firstSem, studentId: other);

        var rows = await _service.GetApplicationsAsync(new EnrollmentListFilterDto { StudentUserID = ana });

        Assert.Equal(2, rows.Count);
        Assert.All(rows, r => Assert.Equal(ana, r.StudentUserID));
    }

    [Fact]
    public async Task ByStudentLeavesOutFormsWithNoAccountYet()
    {
        var ana = Guid.NewGuid();
        await RowAsync("Cruz", _firstSem, studentId: ana);
        // A new applicant: the form exists, the login does not. It belongs to the Enrollment
        // list, not to anybody's history.
        await RowAsync("Dela", _firstSem);

        var rows = await _service.GetApplicationsAsync(new EnrollmentListFilterDto { StudentUserID = ana });

        Assert.Equal(new[] { "Cruz" }, rows.Select(r => r.Form?.LastName).ToArray());
    }

    [Fact]
    public async Task AnEmptyStudentIdMatchesNobodyRatherThanEverybody()
    {
        await RowAsync("Cruz", _firstSem, studentId: Guid.NewGuid());
        await RowAsync("Dela", _firstSem);

        var rows = await _service.GetApplicationsAsync(
            new EnrollmentListFilterDto { StudentUserID = Guid.Empty });

        Assert.Empty(rows);
    }

    [Fact]
    public async Task AStudentFilterCombinesWithTheOthers()
    {
        var ana = Guid.NewGuid();
        await RowAsync("Cruz", _oldYear, studentId: ana);
        await RowAsync("Cruz", _firstSem, studentId: ana);

        var rows = await _service.GetApplicationsAsync(
            new EnrollmentListFilterDto { StudentUserID = ana, SchoolYear = "2025-2026" });

        Assert.Single(rows);
        Assert.Equal(_oldYear, rows[0].TermID);
    }

    [Fact]
    public async Task AStudentFilterIsNotAnEmptyFilter()
    {
        Assert.False(new EnrollmentListFilterDto { StudentUserID = Guid.NewGuid() }.IsEmpty);
    }

    [Fact]
    public async Task BySchoolYearAndSemester()
    {
        await RowAsync("Cruz", _firstSem);     // 2026-2027, first
        await RowAsync("Santos", _secondSem);  // 2026-2027, second
        await RowAsync("Reyes", _oldYear);     // 2025-2026, second

        Assert.Equal(new[] { "Cruz", "Santos" },
            await NamesAsync(new EnrollmentListFilterDto { SchoolYear = "2026-2027" }));
        Assert.Equal(new[] { "Reyes", "Santos" },
            await NamesAsync(new EnrollmentListFilterDto { Semester = 2 }));
        // Together they narrow to the one term.
        Assert.Equal(new[] { "Santos" },
            await NamesAsync(new EnrollmentListFilterDto { SchoolYear = "2026-2027", Semester = 2 }));
    }

    [Fact]
    public async Task ByGradeLevelStudentTypeAndDepartment()
    {
        await RowAsync("Cruz", _firstSem, programId: 1, yearLevel: 1, returning: false);
        await RowAsync("Santos", _firstSem, programId: 1, yearLevel: 3, returning: true);
        await RowAsync("Reyes", _firstSem, programId: 2, yearLevel: 3, returning: true);

        Assert.Equal(new[] { "Reyes", "Santos" }, await NamesAsync(new EnrollmentListFilterDto { YearLevel = 3 }));
        Assert.Equal(new[] { "Cruz" }, await NamesAsync(new EnrollmentListFilterDto { IsReturning = false }));
        Assert.Equal(new[] { "Reyes" }, await NamesAsync(new EnrollmentListFilterDto { ProgramID = 2 }));
    }

    [Fact]
    public async Task ByName()
    {
        await RowAsync("Batusbatusan", _firstSem);
        await RowAsync("Gamboa", _firstSem);

        Assert.Equal(new[] { "Gamboa" }, await NamesAsync(new EnrollmentListFilterDto { Search = "gamb" }));
        // The first name is searched too, and both rows share it.
        Assert.Equal(2, (await _service.GetApplicationsAsync(new EnrollmentListFilterDto { Search = "ANA" })).Count);
    }

    // ── Paid and not paid ─────────────────────────────────────────────────────

    private void Fee(Guid student, Guid term, bool paid = true) => _context.PaymentStatuses.Add(new PaymentStatus
    {
        PaymentStatusID = Guid.NewGuid(), UserID = student, TermID = term, EnrollmentFeePaid = paid,
        RecordedByUserID = _registrar, RecordedAt = DateTime.UtcNow,
    });

    private void Hold(Guid student) => _context.EnrollmentHolds.Add(new EnrollmentHold
    {
        HoldID = Guid.NewGuid(), UserID = student, Reason = EnrollmentHoldReasons.UnpaidBalance,
        AddedByUserID = _registrar, AddedAt = DateTime.UtcNow,
    });

    [Fact]
    public async Task PaidMeansTheSameInTheFilterAsInTheColumn()
    {
        var paid = Guid.NewGuid();
        var unticked = Guid.NewGuid();
        var paidButHeld = Guid.NewGuid();
        var paidLastYear = Guid.NewGuid();
        await RowAsync("Paid", _firstSem, studentId: paid);
        await RowAsync("Unticked", _firstSem, studentId: unticked);
        await RowAsync("NoRecord", _firstSem, studentId: Guid.NewGuid());
        await RowAsync("PaidButHeld", _firstSem, studentId: paidButHeld);
        await RowAsync("PaidLastYear", _firstSem, studentId: paidLastYear);
        Fee(paid, _firstSem);
        Fee(unticked, _firstSem, paid: false);
        Fee(paidButHeld, _firstSem);
        Hold(paidButHeld);
        Fee(paidLastYear, _oldYear);
        // Two applicants with no account yet; Accounting has ticked one of them.
        var applicant = await RowAsync("ApplicantPaid", _firstSem, status: EnrollmentApplicationStatus.Pending);
        await RowAsync("ApplicantUnpaid", _firstSem, status: EnrollmentApplicationStatus.Pending);
        _context.ApplicationFees.Add(new ApplicationFee
        {
            ApplicationID = applicant, RecordedByUserID = _registrar, RecordedAt = DateTime.UtcNow
        });
        await _context.SaveChangesAsync();

        Assert.Equal(new[] { "ApplicantPaid", "Paid", "PaidButHeld" },
            await NamesAsync(new EnrollmentListFilterDto { EnrollmentFeePaid = true }));
        Assert.Equal(new[] { "ApplicantUnpaid", "NoRecord", "PaidLastYear", "Unticked" },
            await NamesAsync(new EnrollmentListFilterDto { EnrollmentFeePaid = false }));

        // Every row the filter returns says the same thing in its own Paid column.
        foreach (var wanted in new[] { true, false })
        {
            var rows = await _service.GetApplicationsAsync(new EnrollmentListFilterDto { EnrollmentFeePaid = wanted });
            Assert.All(rows, r => Assert.Equal(wanted, r.EnrollmentFeePaid));
        }
    }

    [Fact]
    public async Task AccountingsHoldIsStillOnTheRow()
    {
        var held = Guid.NewGuid();
        await RowAsync("Held", _firstSem, studentId: held);
        await RowAsync("Clear", _firstSem, studentId: Guid.NewGuid());
        Hold(held);
        await _context.SaveChangesAsync();

        var all = await _service.GetApplicationsAsync(new EnrollmentListFilterDto());
        Assert.True(all.Single(r => r.Form!.LastName == "Held").HasUnpaidBalance);
        Assert.False(all.Single(r => r.Form!.LastName == "Clear").HasUnpaidBalance);
    }

    // ── Dates confirmed between ───────────────────────────────────────────────

    [Fact]
    public async Task ByTheDatesItWasConfirmedBetween()
    {
        await RowAsync("Early", _firstSem, confirmedAt: new DateTime(2026, 11, 19, 8, 0, 0, DateTimeKind.Utc));
        await RowAsync("Late", _firstSem, confirmedAt: new DateTime(2026, 11, 25, 8, 30, 0, DateTimeKind.Utc));
        await RowAsync("NotYet", _firstSem);

        Assert.Equal(new[] { "Late" }, await NamesAsync(new EnrollmentListFilterDto
        {
            ConfirmedFrom = new DateTime(2026, 11, 20, 0, 0, 0, DateTimeKind.Utc)
        }));

        // The "to" day is included whole: a record confirmed at 16:30 on the 25th is within
        // "to the 25th", which is what she means when she picks a date rather than a time.
        Assert.Equal(new[] { "Early", "Late" }, await NamesAsync(new EnrollmentListFilterDto
        {
            ConfirmedTo = new DateTime(2026, 11, 25, 0, 0, 0, DateTimeKind.Utc)
        }));

        // An unconfirmed record has no date, so it is in neither range.
        Assert.DoesNotContain("NotYet", await NamesAsync(new EnrollmentListFilterDto
        {
            ConfirmedFrom = new DateTime(2026, 1, 1, 0, 0, 0, DateTimeKind.Utc)
        }));
    }

    [Fact]
    public async Task ADayIsADayAtTheSchool_NotInUtc()
    {
        // 7:00 in the morning on 20 November in Cebu is still the 19th in UTC.
        await RowAsync("Morning", _firstSem, confirmedAt: new DateTime(2026, 11, 19, 23, 0, 0, DateTimeKind.Utc));
        // 1:00 in the morning on the 21st in Cebu is still the 20th in UTC.
        await RowAsync("NextDay", _firstSem, confirmedAt: new DateTime(2026, 11, 20, 17, 0, 0, DateTimeKind.Utc));

        Assert.Equal(new[] { "Morning" }, await NamesAsync(new EnrollmentListFilterDto
        {
            ConfirmedFrom = new DateTime(2026, 11, 20), ConfirmedTo = new DateTime(2026, 11, 20),
        }));
    }

    // ── Together, and the order ───────────────────────────────────────────────

    [Fact]
    public async Task FiltersNarrowTogetherRatherThanWidening()
    {
        await RowAsync("Match", _secondSem, programId: 1, yearLevel: 3, returning: true);
        await RowAsync("WrongYear", _secondSem, programId: 1, yearLevel: 2, returning: true);
        await RowAsync("WrongProgram", _secondSem, programId: 2, yearLevel: 3, returning: true);
        await RowAsync("WrongTerm", _firstSem, programId: 1, yearLevel: 3, returning: true);
        await RowAsync("WrongType", _secondSem, programId: 1, yearLevel: 3, returning: false);

        Assert.Equal(new[] { "Match" }, await NamesAsync(new EnrollmentListFilterDto
        {
            SchoolYear = "2026-2027", Semester = 2, ProgramID = 1, YearLevel = 3, IsReturning = true
        }));
    }

    [Fact]
    public async Task TheNewestIsFirst_ByTheDayItWasConfirmed()
    {
        await RowAsync("Older", _firstSem, confirmedAt: new DateTime(2026, 11, 19, 8, 0, 0, DateTimeKind.Utc));
        await RowAsync("Newer", _firstSem, confirmedAt: new DateTime(2026, 11, 25, 8, 0, 0, DateTimeKind.Utc));

        var rows = await _service.GetApplicationsAsync(new EnrollmentListFilterDto());
        Assert.Equal("Newer", rows.First().Form!.LastName);
    }

    [Fact]
    public async Task TheStatusFilterReachesTheNewStatuses()
    {
        var id = await RowAsync("Confirmed", _firstSem, confirmedAt: DateTime.UtcNow);
        await RowAsync("StillActive", _firstSem);

        Assert.Equal(new[] { "Confirmed" }, await NamesAsync(new EnrollmentListFilterDto
        {
            Status = EnrollmentApplicationStatus.Confirmed
        }));

        await _service.WithdrawEnrollmentAsync(id, "changed her mind", _registrar);
        Assert.Equal(new[] { "Confirmed" }, await NamesAsync(new EnrollmentListFilterDto
        {
            Status = EnrollmentApplicationStatus.Withdrawn
        }));
    }
}
