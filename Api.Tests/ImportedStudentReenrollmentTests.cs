using Api.Auth;
using Api.Domain.Enrollment;
using Api.Domain.Grading;
using Api.Domain.IdentityAccess;
using Api.DTOs.Enrollment;
using Api.DTOs.Reenrollment;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Api.Tests;

/// <summary>
/// Re-enrollment for a student the office imported rather than enrolled.
///
/// <para>
/// On the live server, 0 of 279 student accounts have an enrollment form on file: every one was
/// loaded from the Registrar's spreadsheets, and none ever filled this system's form in. Until
/// now the status said "We don't have your enrollment form on file. Please see the Registrar."
/// to all of them, which made online re-enrollment unusable for the whole student body -- a
/// feature with policies, tests and a deployment behind it that not one student could reach.
/// </para>
/// <para>
/// They fill it in themselves now. The office keeps what it already holds; the student supplies
/// what nobody ever collected.
/// </para>
/// </summary>
public class ImportedStudentReenrollmentTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly ReenrollmentService _service;
    private readonly Guid _imported = Guid.NewGuid();
    private readonly Guid _noLrn = Guid.NewGuid();
    private readonly AcademicTerm _first = new() { TermID = Guid.NewGuid(), SchoolYear = "2026-2027", Semester = 1 };
    private readonly AcademicTerm _second = new()
    {
        TermID = Guid.NewGuid(), SchoolYear = "2026-2027", Semester = 2,
        EnrollmentOpensOn = new DateOnly(2026, 11, 17), EnrollmentClosesOn = new DateOnly(2026, 11, 28),
    };
    private static readonly DateOnly Open = new(2026, 11, 20);

    public ImportedStudentReenrollmentTests()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(databaseName: Guid.NewGuid().ToString()).Options;
        _context = new TestAppDbContext(options);
        _service = new ReenrollmentService(_context);

        _context.AcademicPrograms.Add(new AcademicProgram
        {
            ProgramID = 1, ProgramCode = "BSIT", ProgramName = "BS Information Technology"
        });
        _context.AcademicTerms.AddRange(_first, _second);
        var subject = new Subject
        {
            SubjectID = Guid.NewGuid(), SubjectCode = "IT 101", SubjectTitle = "Intro",
            LecUnits = 3, ProgramID = 1, YearLevel = 1, DefaultSemester = 1
        };
        _context.Subjects.Add(subject);
        var cls = new Class
        {
            ClassID = Guid.NewGuid(), SubjectID = subject.SubjectID, TermID = _first.TermID, ClassName = "BSIT 1A"
        };
        _context.Classes.Add(cls);

        // Exactly what an import leaves behind: a name, a course, a year level, grades --
        // and no enrollment form anywhere.
        AddImported(_imported, "Kurt", "Rizal", lrn: "123456789012", cls.ClassID);
        AddImported(_noLrn, "Mira", "Lim", lrn: null, cls.ClassID);
        _context.SaveChanges();
    }

    private void AddImported(Guid id, string first, string last, string? lrn, Guid classId)
    {
        _context.Users.Add(new User
        {
            UserID = id, FirebaseUID = "fb" + id, Email = $"{first.ToLower()}@dbtc-cebu.edu.ph",
            Role = RoleUtils.Student, IsActive = true
        });
        _context.UserDetails.Add(new UserDetails
        {
            UserDetailID = Guid.NewGuid(), UserID = id, Firstname = first, Lastname = last,
            ProgramID = 1, YearLevel = 2, LRN = lrn,
        });
        _context.StudyLoads.Add(new StudyLoad
        {
            StudyLoadID = Guid.NewGuid(), UserID = id, ClassID = classId,
            LoadStatus = StudyLoadStatus.Enrolled, CreatedAt = DateTime.UtcNow
        });
        _context.GradeClearances.Add(new GradeClearance
        {
            ClearanceID = Guid.NewGuid(), UserID = id, TermID = _first.TermID, IsCleared = true
        });
    }

    public void Dispose()
    {
        _context.Database.EnsureDeleted();
        _context.Dispose();
    }

    // ── The door opens ────────────────────────────────────────────────────────

    [Fact]
    public async Task AnImportedStudentIsNoLongerTurnedAway()
    {
        var status = await _service.GetStatusAsync(_imported, Open);

        Assert.Equal(ReenrollmentStates.Ready, status.State);
        Assert.True(status.IsFirstForm);
        Assert.DoesNotContain(status.Reasons, r => r.Contains("enrollment form on file"));
        // There is no previous term to have filled it from, and saying so would be a lie.
        Assert.Null(status.FilledFromTerm);
    }

    [Fact]
    public async Task TheFormArrivesWithWhatTheRecordHolds_AndNothingInvented()
    {
        var form = (await _service.GetStatusAsync(_imported, Open)).Form!;

        Assert.Equal("Kurt", form.FirstName);
        Assert.Equal("Rizal", form.LastName);
        Assert.Equal("123456789012", form.LRN);
        Assert.Equal(2, form.YearLevel);

        // Nobody ever collected these, so they are empty rather than guessed at.
        Assert.Equal(string.Empty, form.Sex);
        Assert.Equal(string.Empty, form.PlaceOfBirth);
        Assert.Equal(string.Empty, form.MobileNumber);
        Assert.Equal(string.Empty, form.LastSchoolAttended);
    }

    // ── What stays the office's ───────────────────────────────────────────────

    [Fact]
    public async Task OnlyWhatTheRecordHoldsIsLocked()
    {
        var status = await _service.GetStatusAsync(_imported, Open);

        Assert.Contains(nameof(EnrollmentFormDto.FirstName), status.LockedFields);
        Assert.Contains(nameof(EnrollmentFormDto.LastName), status.LockedFields);
        Assert.Contains(nameof(EnrollmentFormDto.LRN), status.LockedFields);

        // Locked and empty is a box the student may not type in and nobody can fill -- which is
        // the whole reason this path was unusable.
        foreach (var open in new[]
                 {
                     nameof(EnrollmentFormDto.Sex), nameof(EnrollmentFormDto.DateOfBirth),
                     nameof(EnrollmentFormDto.PlaceOfBirth), nameof(EnrollmentFormDto.MiddleName),
                     nameof(EnrollmentFormDto.LastSchoolAttended), nameof(EnrollmentFormDto.SchoolAddress),
                 })
        {
            Assert.DoesNotContain(open, status.LockedFields);
        }
    }

    [Fact]
    public async Task AStudentImportedWithoutAnLrnMaySupplyOne()
    {
        var status = await _service.GetStatusAsync(_noLrn, Open);

        // Locking a field the office does not have would mean this student could never give it.
        Assert.DoesNotContain(nameof(EnrollmentFormDto.LRN), status.LockedFields);
        Assert.Contains(nameof(EnrollmentFormDto.FirstName), status.LockedFields);
    }

    [Fact]
    public async Task AStudentWithAFormOnFileIsUnchanged()
    {
        // The old rule still applies where there IS something to protect: all fifteen locked,
        // including the ones legitimately empty on a real record.
        var withForm = Guid.NewGuid();
        AddImported(withForm, "Ana", "Cruz", "999999999999", _context.Classes.First().ClassID);
        var response = new EnrollmentResponse
        {
            ResponseID = Guid.NewGuid(), Timestamp = DateTime.UtcNow.AddMonths(-5),
            EmailAddress = "ana@gmail.com", IsProcessed = true
        };
        var app = new EnrollmentApplication
        {
            ApplicationID = Guid.NewGuid(), ResponseID = response.ResponseID, ProgramID = 1,
            TermID = _first.TermID, Status = EnrollmentApplicationStatus.Active,
            StudentUserID = withForm, CreatedAt = DateTime.UtcNow.AddMonths(-5),
        };
        _context.EnrollmentResponses.Add(response);
        _context.EnrollmentApplications.Add(app);
        _context.EnrollmentForms.Add(new EnrollmentForm
        {
            EnrollmentID = Guid.NewGuid(), ApplicationID = app.ApplicationID,
            FirstName = "Ana", MiddleName = "Santos", LastName = "Cruz", Suffix = "",
            DateOfBirth = new DateOnly(2006, 3, 14), PlaceOfBirth = "Cebu City", Sex = "Female",
            CivilStatus = "Single", Nationality = "Filipino", MobileNumber = "09171111111",
            Barangay = "Pardo", CityMunicipality = "Cebu City", Province = "Cebu", ZipCode = "6000",
            LastSchoolAttended = "Abellana NHS", SchoolAddress = "Cebu City",
            YearGraduated = new DateOnly(2025, 3, 1), PreviousCollege = "", PreviousCourse = "", YearLevel = 1,
        });
        await _context.SaveChangesAsync();

        var status = await _service.GetStatusAsync(withForm, Open);

        Assert.False(status.IsFirstForm);
        Assert.Equal(ReenrollmentService.LockedFields.Length, status.LockedFields.Count);
        Assert.Contains(nameof(EnrollmentFormDto.Suffix), status.LockedFields);   // empty, still locked
        Assert.Equal("2026-2027 (1st Sem)", status.FilledFromTerm);
    }

    // ── Sending it ────────────────────────────────────────────────────────────

    private async Task<SubmitReenrollmentDto> Filled(Guid student)
    {
        var status = await _service.GetStatusAsync(student, Open);
        var form = status.Form!;
        form.Sex = "Male";
        form.DateOfBirth = new DateOnly(2004, 7, 2);
        form.PlaceOfBirth = "Cebu City";
        form.CivilStatus = "Single";
        form.Nationality = "Filipino";
        form.MobileNumber = "09171234567";
        form.Barangay = "Inayawan";
        form.CityMunicipality = "Cebu City";
        form.Province = "Cebu";
        form.ZipCode = "6000";
        form.LastSchoolAttended = "Abellana NHS";
        form.SchoolAddress = "Cebu City";
        return new SubmitReenrollmentDto
        {
            TermId = status.TermId!.Value, YearLevel = 2, Form = form,
            Contacts = status.Contacts, Confirmed = true,
        };
    }

    [Fact]
    public async Task WhatTheStudentFillsInIsKept()
    {
        await _service.SubmitAsync(_imported, await Filled(_imported), Open);

        var saved = await _context.EnrollmentForms.AsNoTracking()
            .OrderByDescending(f => f.EnrollmentID)
            .FirstAsync(f => f.FirstName == "Kurt");

        // The old code put the record's value back over every locked field. With nothing on
        // record, that would have written blanks over everything they had just typed.
        Assert.Equal("Male", saved.Sex);
        Assert.Equal(new DateOnly(2004, 7, 2), saved.DateOfBirth);
        Assert.Equal("Abellana NHS", saved.LastSchoolAttended);
        Assert.Equal("09171234567", saved.MobileNumber);
    }

    [Fact]
    public async Task TheNameAndLrnStillComeFromTheRecord()
    {
        var dto = await Filled(_imported);
        // A tampered payload: the student may not rename themselves on the way through.
        dto.Form.FirstName = "Somebody";
        dto.Form.LastName = "Else";
        dto.Form.LRN = "000000000000";

        await _service.SubmitAsync(_imported, dto, Open);

        var saved = await _context.EnrollmentForms.AsNoTracking().OrderByDescending(f => f.EnrollmentID).FirstAsync();
        Assert.Equal("Kurt", saved.FirstName);
        Assert.Equal("Rizal", saved.LastName);
        Assert.Equal("123456789012", saved.LRN);
    }

    [Fact]
    public async Task AFirstFormReportsNothingAsChanged()
    {
        await _service.SubmitAsync(_imported, await Filled(_imported), Open);

        var app = await _context.EnrollmentApplications.AsNoTracking()
            .OrderByDescending(a => a.CreatedAt)
            .FirstAsync(a => a.StudentUserID == _imported);

        // Comparing a first form against an empty seed would tell the Registrar that every
        // answer "changed", which says nothing and buries the real edits on other students.
        Assert.True(string.IsNullOrEmpty(app.ChangedFields));
        Assert.True(app.IsReturning);
        Assert.Equal(EnrollmentApplicationStatus.Pending, app.Status);
    }

    [Fact]
    public async Task SendingItTwiceIsStillRefused()
    {
        await _service.SubmitAsync(_imported, await Filled(_imported), Open);

        var again = await _service.GetStatusAsync(_imported, Open);
        Assert.Equal(ReenrollmentStates.Submitted, again.State);
    }
}
