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
/// "What year was I in that term?" -- the label students asked for on My Schedule and My Grades.
///
/// The system never recorded it before, so there are two answers: the one stamped on the
/// enrollment from now on, and the one read off the subjects for every term already on file.
/// These tests pin both, and pin which of them wins.
/// </summary>
public class TermYearLevelTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly TermYearLevelService _service;
    private readonly Guid _student = Guid.NewGuid();
    private readonly Guid _term = Guid.NewGuid();
    private readonly Dictionary<string, Subject> _subjects = new();

    public TermYearLevelTests()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(databaseName: Guid.NewGuid().ToString())
            .Options;
        _context = new TestAppDbContext(options);
        _service = new TermYearLevelService(_context);

        _context.AcademicTerms.Add(new AcademicTerm { TermID = _term, SchoolYear = "2024-2025", Semester = 1 });
        _context.Users.Add(new User { UserID = _student, FirebaseUID = "fb", Email = "s@x.com", Role = RoleUtils.Student, IsActive = true });
        _context.SaveChanges();
    }

    public void Dispose()
    {
        _context.Database.EnsureDeleted();
        _context.Dispose();
    }

    private Subject Subject(string code, int? yearLevel, decimal lec = 3, decimal lab = 0)
    {
        var s = new Subject
        {
            SubjectID = Guid.NewGuid(), SubjectCode = code, SubjectTitle = code,
            LecUnits = lec, LabUnits = lab, ProgramID = 1, YearLevel = yearLevel ?? 0,
        };
        if (yearLevel == null) s.YearLevel = 0;
        _context.Subjects.Add(s);
        _subjects[code] = s;
        return s;
    }

    private void Take(string code, int? stampedYearLevel = null, Guid? termId = null)
    {
        var cls = new Class
        {
            ClassID = Guid.NewGuid(), SubjectID = _subjects[code].SubjectID,
            TermID = termId ?? _term, ClassName = code + " A", CreatedAt = DateTime.UtcNow,
        };
        _context.Classes.Add(cls);
        _context.StudyLoads.Add(new StudyLoad
        {
            StudyLoadID = Guid.NewGuid(), UserID = _student, ClassID = cls.ClassID,
            LoadStatus = StudyLoadStatus.Enrolled, CreatedAt = DateTime.UtcNow,
            YearLevel = stampedYearLevel,
        });
        _context.SaveChanges();
    }

    // ── The derivation on its own ───────────────────────────────────────────

    [Fact]
    public void Units_decide_not_subject_count()
    {
        // Four 1-unit back subjects against one 6-unit block: counting subjects would call this
        // a first year, which is the error weighting exists to prevent.
        var level = TermYearLevel.FromSubjects(new (int?, decimal)[]
        {
            (1, 1m), (1, 1m), (1, 1m), (1, 1m), (3, 6m),
        });
        Assert.Equal(3, level);
    }

    [Fact]
    public void A_tie_goes_to_the_higher_year()
    {
        // Back subjects come from years already passed, so the higher year present is the better
        // guess at where the student actually stands.
        var level = TermYearLevel.FromSubjects(new (int?, decimal)[] { (2, 6m), (4, 6m) });
        Assert.Equal(4, level);
    }

    [Fact]
    public void Nothing_to_go_on_gives_null_not_a_guess()
    {
        Assert.Null(TermYearLevel.FromSubjects(new (int?, decimal)[] { (null, 3m), (null, 3m) }));
        Assert.Null(TermYearLevel.FromSubjects(Array.Empty<(int?, decimal)>()));
    }

    [Fact]
    public void A_subject_with_no_units_still_counts_as_evidence()
    {
        // Zero units is a data gap, not a statement that the subject does not matter.
        Assert.Equal(2, TermYearLevel.FromSubjects(new (int?, decimal)[] { (2, 0m) }));
    }

    // ── Stamped versus derived ──────────────────────────────────────────────

    [Fact]
    public async Task A_stamped_year_level_is_used_as_recorded()
    {
        Subject("IT 101", yearLevel: 1);
        Take("IT 101", stampedYearLevel: 3);

        var map = await _service.GetByTermAsync(_student);

        // The subject says first year; the enrollment says the student was in third. A student
        // retaking a first year subject is the ordinary case, and the record beats the inference.
        Assert.Equal(3, map[_term]);
    }

    [Fact]
    public async Task Without_a_stamp_the_subjects_answer()
    {
        Subject("IT 201", yearLevel: 2);
        Subject("IT 202", yearLevel: 2);
        Take("IT 201");
        Take("IT 202");

        var map = await _service.GetByTermAsync(_student);

        Assert.Equal(2, map[_term]);
    }

    [Fact]
    public async Task One_stamped_load_settles_the_whole_term()
    {
        // Mixing the two within a term would make the label depend on which row was read first.
        Subject("IT 101", yearLevel: 1);
        Subject("IT 102", yearLevel: 1);
        Take("IT 101", stampedYearLevel: 4);
        Take("IT 102");

        var map = await _service.GetByTermAsync(_student);

        Assert.Equal(4, map[_term]);
    }

    [Fact]
    public async Task A_term_with_nothing_to_go_on_is_absent_rather_than_zero()
    {
        // An imported record whose subjects carry no curriculum year. The term must not appear
        // with a 0, which would print as "Year 0" on the student's screen.
        Subject("OLD 1", yearLevel: null);
        Take("OLD 1");

        var map = await _service.GetByTermAsync(_student);

        Assert.False(map.ContainsKey(_term));
    }

    [Fact]
    public async Task Each_term_is_answered_separately()
    {
        var second = Guid.NewGuid();
        _context.AcademicTerms.Add(new AcademicTerm { TermID = second, SchoolYear = "2025-2026", Semester = 1 });
        _context.SaveChanges();

        Subject("IT 101", yearLevel: 1);
        Subject("IT 301", yearLevel: 3);
        Take("IT 101");
        Take("IT 301", termId: second);

        var map = await _service.GetByTermAsync(_student);

        Assert.Equal(1, map[_term]);
        Assert.Equal(3, map[second]);
    }

    [Fact]
    public async Task Another_students_enrollments_are_not_counted()
    {
        var other = Guid.NewGuid();
        _context.Users.Add(new User { UserID = other, FirebaseUID = "fb2", Email = "o@x.com", Role = RoleUtils.Student, IsActive = true });
        _context.SaveChanges();

        Subject("IT 401", yearLevel: 4);
        var cls = new Class
        {
            ClassID = Guid.NewGuid(), SubjectID = _subjects["IT 401"].SubjectID,
            TermID = _term, ClassName = "IT 401 A", CreatedAt = DateTime.UtcNow,
        };
        _context.Classes.Add(cls);
        _context.StudyLoads.Add(new StudyLoad
        {
            StudyLoadID = Guid.NewGuid(), UserID = other, ClassID = cls.ClassID,
            LoadStatus = StudyLoadStatus.Enrolled, CreatedAt = DateTime.UtcNow, YearLevel = 4,
        });
        _context.SaveChanges();

        var map = await _service.GetByTermAsync(_student);

        Assert.Empty(map);
    }

    // ── Stamping it as the enrollment is made ─────────────────────────

    [Fact]
    public async Task Enrolling_a_student_records_the_year_level_they_were_in()
    {
        // From here on the year level is a record, not an inference. Promoting the student
        // afterwards must not relabel the term they have just enrolled in.
        _context.AcademicPrograms.Add(new AcademicProgram
        {
            ProgramID = 1, ProgramCode = "BSIT", ProgramName = "Information Technology",
        });
        _context.UserDetails.Add(new UserDetails
        {
            UserDetailID = Guid.NewGuid(), UserID = _student,
            Firstname = "Ana", Lastname = "Cruz", ProgramID = 1, YearLevel = 2,
        });
        Subject("IT 201", yearLevel: 2);
        var cls = new Class
        {
            ClassID = Guid.NewGuid(), SubjectID = _subjects["IT 201"].SubjectID,
            TermID = _term, ClassName = "BSIT 2A", CreatedAt = DateTime.UtcNow,
        };
        _context.Classes.Add(cls);
        await _context.SaveChangesAsync();

        var service = new StudyLoadService(
            _context,
            new StudyLoadRepository(_context),
            new Mock<IGradeClearanceService>().Object,
            NullLogger<StudyLoadService>.Instance);

        await service.EnrollSingleAsync(
            new EnrollSingleRequestDto { UserId = _student, ClassId = cls.ClassID },
            createdByUserId: Guid.NewGuid(),
            callerRole: RoleUtils.Registrar);

        var saved = await _context.StudyLoads.AsNoTracking()
            .SingleAsync(sl => sl.UserID == _student);
        Assert.Equal(2, saved.YearLevel);

        // And promoting them does not reach back into it.
        var details = await _context.UserDetails.SingleAsync(u => u.UserID == _student);
        details.YearLevel = 3;
        await _context.SaveChangesAsync();

        var map = await _service.GetByTermAsync(_student);
        Assert.Equal(2, map[_term]);
    }

    [Fact]
    public async Task A_student_with_no_year_level_on_file_is_stamped_null_not_first_year()
    {
        _context.AcademicPrograms.Add(new AcademicProgram
        {
            ProgramID = 1, ProgramCode = "BSIT", ProgramName = "Information Technology",
        });
        _context.UserDetails.Add(new UserDetails
        {
            UserDetailID = Guid.NewGuid(), UserID = _student,
            Firstname = "Ana", Lastname = "Cruz", ProgramID = 1, YearLevel = null,
        });
        Subject("IT 101", yearLevel: 1);
        var cls = new Class
        {
            ClassID = Guid.NewGuid(), SubjectID = _subjects["IT 101"].SubjectID,
            TermID = _term, ClassName = "BSIT 1A", CreatedAt = DateTime.UtcNow,
        };
        _context.Classes.Add(cls);
        await _context.SaveChangesAsync();

        var service = new StudyLoadService(
            _context,
            new StudyLoadRepository(_context),
            new Mock<IGradeClearanceService>().Object,
            NullLogger<StudyLoadService>.Instance);

        await service.EnrollSingleAsync(
            new EnrollSingleRequestDto { UserId = _student, ClassId = cls.ClassID },
            createdByUserId: Guid.NewGuid(),
            callerRole: RoleUtils.Registrar);

        var saved = await _context.StudyLoads.AsNoTracking()
            .SingleAsync(sl => sl.UserID == _student);
        Assert.Null(saved.YearLevel);

        // Nothing was stamped, so the subjects answer instead -- and they say first year.
        var map = await _service.GetByTermAsync(_student);
        Assert.Equal(1, map[_term]);
    }

    [Fact]
    public async Task A_term_the_student_is_enrolled_in_but_not_graded_still_answers()
    {
        // The whole reason this reads enrollments and not marks: the term a student is currently
        // in has no grades, and it is the term My Schedule opens on.
        Subject("IT 301", yearLevel: 3);
        Take("IT 301");

        var map = await _service.GetByTermAsync(_student);

        Assert.Empty(_context.Grades);
        Assert.Equal(3, map[_term]);
    }
}
