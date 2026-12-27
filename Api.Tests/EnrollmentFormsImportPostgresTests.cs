using Api.Auth;
using Api.Domain.Enrollment;
using Api.Domain.IdentityAccess;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Api.Tests;

/// <summary>
/// Importing the Google Form's answers for students who already have an application in the term.
/// Only a real database has the "one application per student per term" rule that used to fail the
/// whole file.
/// </summary>
public class EnrollmentFormsImportPostgresTests
{
    private readonly string _tag = string.Concat(Guid.NewGuid().ToString("N").Where(char.IsAsciiLetter)) + "x";
    private readonly Guid _enrolled = Guid.NewGuid(), _other = Guid.NewGuid(), _term = Guid.NewGuid(), _registrar = Guid.NewGuid();

    private static AppDbContext Open() =>
        new(new DbContextOptionsBuilder<AppDbContext>().UseNpgsql(Environment.GetEnvironmentVariable("TEST_POSTGRES")).Options);

    private async Task Seed(bool alreadyApplied)
    {
        await using var db = Open();
        var program = new AcademicProgram { ProgramCode = "F" + Random.Shared.Next(1, 999999), ProgramName = "Forms" };
        db.Add(program);
        var year = 3000 + Random.Shared.Next(0, 6000);
        db.AcademicTerms.Add(new AcademicTerm { TermID = _term, SchoolYear = $"{year}-{year + 1}", Semester = 1 });
        db.Users.Add(new User { UserID = _registrar, FirebaseUID = _registrar.ToString("N"), Email = $"reg.{_tag}@example.com", Role = RoleUtils.Registrar });
        await db.SaveChangesAsync();
        var curriculum = new Curriculum { CurriculumID = Guid.NewGuid(), ProgramID = program.ProgramID, Name = "F", EffectiveFromYear = 2025 };
        var subject = new Subject { SubjectID = Guid.NewGuid(), SubjectCode = "F 1", SubjectTitle = "F 1", LecUnits = 3, ProgramID = program.ProgramID, CurriculumID = curriculum.CurriculumID, YearLevel = 1, DefaultSemester = 1 };
        var section = new Class { ClassID = Guid.NewGuid(), SubjectID = subject.SubjectID, TermID = _term, ClassName = "A" };
        db.AddRange(curriculum, subject, section);
        foreach (var (id, name) in new[] { (_enrolled, "ana"), (_other, "ben") })
        {
            db.Users.Add(new User { UserID = id, FirebaseUID = id.ToString("N"), Email = $"{name}.{_tag}@example.com", Role = RoleUtils.Student, IsActive = true });
            db.UserDetails.Add(new UserDetails { UserDetailID = Guid.NewGuid(), UserID = id, Firstname = name, Lastname = _tag, ProgramID = program.ProgramID, YearLevel = 1 });
            db.StudyLoads.Add(new StudyLoad { StudyLoadID = Guid.NewGuid(), UserID = id, ClassID = section.ClassID, LoadStatus = StudyLoadStatus.Enrolled, CreatedAt = DateTime.UtcNow });
        }
        if (alreadyApplied)
        {
            var response = new EnrollmentResponse { ResponseID = Guid.NewGuid(), EmailAddress = $"ana.{_tag}@example.com", IsProcessed = true, Timestamp = DateTime.UtcNow };
            db.EnrollmentResponses.Add(response);
            db.EnrollmentApplications.Add(new EnrollmentApplication
            {
                ApplicationID = Guid.NewGuid(), ResponseID = response.ResponseID, ProgramID = program.ProgramID, TermID = _term,
                StudentUserID = _enrolled, Status = EnrollmentApplicationStatus.Active, IsReturning = true, CreatedAt = DateTime.UtcNow,
            });
        }
        await db.SaveChangesAsync();
    }

    private async Task<Api.DTOs.Enrollment.EnrollmentFormsImportResultDto> Import(params (string Name, string Timestamp, string Father)[] answers)
    {
        await using var db = Open();
        var rows = new List<string[]> { new[] { "Timestamp", "Email Address", "First Name", "Last Name", "Date of Birth", "Year of Last School Attended", "First Name 2", "Last Name 2" } };
        rows.AddRange(answers.Select(a => new[] { a.Timestamp, $"{a.Name}.{_tag}@example.com", a.Name, _tag, "37987", "2022", a.Father, _tag }));
        return await new EnrollmentFormsImportService(db).ImportAsync(RecordsImportTests.Workbook(("Form Responses 1", rows.ToArray())), false, _registrar);
    }

    [PostgresFact]
    public async Task OneStudentAlreadyEnrolled_DoesNotStopTheOthers()
    {
        await Seed(alreadyApplied: true);
        var r = await Import(("ana", "46000.5", "Juan"), ("ben", "46000.6", "Jose"));
        Assert.Equal((1, 1), (r.Forms, r.TotalProblems));

        await using var db = Open();
        Assert.Equal(1, await db.EnrollmentForms.CountAsync(f => f.Application!.StudentUserID == _other));
        Assert.Equal(1, await db.EnrollmentApplications.CountAsync(a => a.StudentUserID == _enrolled));
    }

    [PostgresFact]
    public async Task ANewerAnswer_ReplacesTheOneImportedBefore()
    {
        await Seed(alreadyApplied: false);
        await Import(("ana", "46000.5", "First"));
        var r = await Import(("ana", "46000.5", "First"), ("ana", "46010.5", "Newer"));
        Assert.Equal((1, 0), (r.Forms, r.TotalProblems));
        Assert.Equal(1, (await Import(("ana", "46010.5", "Newer"))).AlreadyImported);

        await using var db = Open();
        var form = await db.EnrollmentForms.SingleAsync(f => f.Application!.StudentUserID == _enrolled);
        Assert.Equal("Newer", (await db.Contacts.SingleAsync(c => c.EnrollmentID == form.EnrollmentID)).FirstName);
    }
}
