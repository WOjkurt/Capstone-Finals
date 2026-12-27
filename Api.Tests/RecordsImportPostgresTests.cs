using Api.Auth;
using Api.Domain.Enrollment;
using Api.Domain.Grading;
using Api.Domain.IdentityAccess;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Api.Tests;

/// <summary>One grades file against a student's existing records, on a real database (foreign keys, unique grades).</summary>
public class RecordsImportPostgresTests
{
    private static AppDbContext Open() =>
        new(new DbContextOptionsBuilder<AppDbContext>().UseNpgsql(Environment.GetEnvironmentVariable("TEST_POSTGRES")).Options);

    [PostgresFact]
    public async Task AFile_FillsTheEnrolledRecord_DropsWhatIsDropped_AndKeepsNotCleared()
    {
        Guid registrar = Guid.NewGuid(), student = Guid.NewGuid(), term = Guid.NewGuid(), rejected = Guid.NewGuid(), enrolled = Guid.NewGuid(), leaving = Guid.NewGuid();
        // The importer reads real program codes, so the program is shared; the rest is this test's own.
        var studentId = Random.Shared.Next(90_000_000, 99_999_999).ToString();
        var year = 3000 + Random.Shared.Next(0, 6000);
        await using (var db = Open())
        {
            var program = await db.AcademicPrograms.FirstOrDefaultAsync(p => p.ProgramCode == "BSIT");
            if (program == null) db.Add(program = new AcademicProgram { ProgramCode = "BSIT", ProgramName = "BS IT" });
            db.Users.Add(new User { UserID = registrar, FirebaseUID = registrar.ToString("N"), Email = $"{registrar:N}@example.com", Role = RoleUtils.Registrar });
            db.Users.Add(new User { UserID = student, FirebaseUID = student.ToString("N"), Email = $"{student:N}@example.com", Role = RoleUtils.Student, IsActive = true });
            db.AcademicTerms.Add(new AcademicTerm { TermID = term, SchoolYear = $"{year}-{year + 1}", Semester = 1 });
            await db.SaveChangesAsync();
            var curriculum = new Curriculum { CurriculumID = Guid.NewGuid(), ProgramID = program.ProgramID, Name = "T", EffectiveFromYear = year };
            db.Add(curriculum);
            db.UserDetails.Add(new UserDetails
            {
                UserDetailID = Guid.NewGuid(), UserID = student, Firstname = "Ana", Lastname = "Cruz", StudentID = studentId,
                ProgramID = program.ProgramID, CurriculumID = curriculum.CurriculumID, YearLevel = 1,
            });
            void Load(Guid id, Subject subject, string section, int status)
            {
                var cls = new Class { ClassID = Guid.NewGuid(), SubjectID = subject.SubjectID, TermID = term, ClassName = section };
                db.AddRange(cls, new StudyLoad { StudyLoadID = id, UserID = student, ClassID = cls.ClassID, LoadStatus = status, CreatedAt = DateTime.UtcNow });
            }
            Subject Subject(string code) => new()
            {
                SubjectID = Guid.NewGuid(), SubjectCode = code, SubjectTitle = code, LecUnits = 3, ProgramID = program.ProgramID,
                CurriculumID = curriculum.CurriculumID, YearLevel = 1, DefaultSemester = 1,
            };
            Subject one = Subject("PG 1"), two = Subject("PG 2");
            db.AddRange(one, two);
            Load(rejected, one, "A", StudyLoadStatus.Rejected);
            Load(enrolled, one, "B", StudyLoadStatus.Enrolled);
            Load(leaving, two, "A", StudyLoadStatus.Enrolled);
            db.GradeClearances.Add(new GradeClearance { ClearanceID = Guid.NewGuid(), UserID = student, TermID = term, IsCleared = false, ClearedByUserID = registrar, ClearedAt = DateTime.UtcNow });
            await db.SaveChangesAsync();
        }

        string[] Row(string code, string mg, string fg) => new[] { studentId, "BSIT", code, mg, fg };
        async Task<Api.DTOs.Records.RecordsImportResultDto> Import()
        {
            await using var db = Open();
            var file = RecordsImportTests.Workbook(($"1ST SEM_{year}-{year + 1}", new[]
            {
                new[] { "STUDENT NO.", "COURSE", "SUBJECTS", "MG", "FG" },
                Row("PG 1", "2.2999999999999998", ""), Row("PG 1", "", "1.5"), Row("PG 2", "", "W"),
            }));
            return await new RecordsImportService(db).ImportAsync(file, null, [$"{year}-{year + 1}"], false, true, registrar, onlyExistingStudents: true);
        }

        var r = await Import();
        Assert.Equal((1, 1, 0), (r.GradesPassed, r.Dropped, r.TotalProblems));
        await using (var db = Open())
        {
            var grade = await db.Grades.SingleAsync(g => g.StudyLoad!.UserID == student);
            Assert.Equal((enrolled, 2.3m, 1.5m), (grade.StudyLoadID, grade.MidtermGrade, grade.FinalGrade));
            Assert.Equal(StudyLoadStatus.Withdrawn, (await db.StudyLoads.SingleAsync(l => l.StudyLoadID == leaving)).LoadStatus);
            Assert.Equal(StudyLoadChangeKinds.Withdrawn, (await db.StudyLoadChanges.SingleAsync(c => c.UserID == student)).Kind);
            Assert.False((await db.GradeClearances.SingleAsync(c => c.UserID == student)).IsCleared);
        }

        var again = await Import();
        Assert.Equal((0, 0), (again.GradesPassed + again.GradesFailed, again.Dropped));
    }
}
