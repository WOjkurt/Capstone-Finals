using Api.Auth;
using Api.Data;
using Api.Domain.Enrollment;
using Api.Domain.IdentityAccess;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Api.Tests;

/// <summary>
/// The term report behind the Student accounts CSV and printed list.
///
/// Built from the students, not from the payment rows that happen to exist: the office's real
/// question is who has NOT settled, and a report assembled from PaymentStatuses alone can only
/// answer the easy half of it.
/// </summary>
public class PaymentTermReportTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly PaymentStatusService _service;
    private readonly Guid _termId = Guid.NewGuid();
    private readonly Guid _otherTermId = Guid.NewGuid();

    public PaymentTermReportTests()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(databaseName: Guid.NewGuid().ToString())
            .Options;
        _context = new TestAppDbContext(options);
        _service = new PaymentStatusService(_context);

        _context.AcademicTerms.Add(new AcademicTerm
        {
            TermID = _termId, SchoolYear = "2026-2027", Semester = 1, IsActive = true
        });
        _context.AcademicTerms.Add(new AcademicTerm
        {
            TermID = _otherTermId, SchoolYear = "2026-2027", Semester = 2, IsActive = false
        });
        _context.AcademicPrograms.Add(new AcademicProgram
        {
            ProgramID = 1, ProgramCode = "BSIT", ProgramName = "Information Technology"
        });
        _context.AcademicPrograms.Add(new AcademicProgram
        {
            ProgramID = 2, ProgramCode = "BSME", ProgramName = "Mechanical Engineering"
        });
        _context.SaveChanges();
    }

    public void Dispose() => _context.Dispose();

    private Guid SeedStudent(string lastname, int? programId = 1, int? yearLevel = 1)
    {
        var id = Guid.NewGuid();
        _context.Users.Add(new User
        {
            UserID = id,
            Email = $"{lastname.ToLowerInvariant()}@dbtc-cebu.edu.ph",
            FirebaseUID = $"fb-{id:N}",
            Role = RoleUtils.Student,
            IsActive = true
        });
        _context.UserDetails.Add(new UserDetails
        {
            UserDetailID = Guid.NewGuid(),
            UserID = id,
            Firstname = "Test",
            Lastname = lastname,
            ProgramID = programId,
            YearLevel = yearLevel,
            StudentID = $"ID-{lastname}",
        });
        _context.SaveChanges();
        return id;
    }

    private void SeedPayment(Guid studentId, Guid termId, bool feePaid = true, string? plan = null)
    {
        _context.PaymentStatuses.Add(new PaymentStatus
        {
            PaymentStatusID = Guid.NewGuid(),
            UserID = studentId,
            TermID = termId,
            EnrollmentFeePaid = feePaid,
            Plan = plan,
            RecordedByUserID = Guid.NewGuid(),
            RecordedAt = DateTime.UtcNow,
        });
        _context.SaveChanges();
    }

    [Fact]
    public async Task AStudentWithNothingRecorded_IsStillOnTheReport()
    {
        var settled = SeedStudent("Settled");
        var nothing = SeedStudent("Nothing");
        SeedPayment(settled, _termId);

        var rows = await _service.GetByTermAsync(_termId, null, null);

        Assert.Equal(2, rows.Count);
        Assert.NotNull(rows.Single(r => r.UserID == settled).Status);
        Assert.Null(rows.Single(r => r.UserID == nothing).Status);
    }

    [Fact]
    public async Task AnotherTermsRecord_DoesNotLeakIn()
    {
        var student = SeedStudent("Only");
        SeedPayment(student, _otherTermId);

        var rows = await _service.GetByTermAsync(_termId, null, null);

        Assert.Null(rows.Single().Status);
    }

    [Fact]
    public async Task TheRowCarriesTheStudentsOwnDetails()
    {
        SeedStudent("Cruz", programId: 2, yearLevel: 3);

        var row = (await _service.GetByTermAsync(_termId, null, null)).Single();

        Assert.Equal("Cruz, Test", row.StudentName);
        Assert.Equal("ID-Cruz", row.StudentID);
        Assert.Equal("BSME", row.ProgramCode);
        Assert.Equal(3, row.YearLevel);
    }

    [Fact]
    public async Task StaffAreNeverOnTheReport()
    {
        SeedStudent("Student");
        var staffId = Guid.NewGuid();
        _context.Users.Add(new User
        {
            UserID = staffId,
            Email = "cashier@dbtc-cebu.edu.ph",
            FirebaseUID = $"fb-{staffId:N}",
            Role = RoleUtils.Accounting,
            IsActive = true
        });
        _context.UserDetails.Add(new UserDetails
        {
            UserDetailID = Guid.NewGuid(), UserID = staffId,
            Firstname = "Ana", Lastname = "Cashier"
        });
        _context.SaveChanges();

        var rows = await _service.GetByTermAsync(_termId, null, null);

        Assert.Single(rows);
        Assert.DoesNotContain(rows, r => r.UserID == staffId);
    }

    [Fact]
    public async Task ProgramAndYearNarrowTheReport()
    {
        SeedStudent("Wanted", programId: 1, yearLevel: 2);
        SeedStudent("WrongProgram", programId: 2, yearLevel: 2);
        SeedStudent("WrongYear", programId: 1, yearLevel: 4);

        var rows = await _service.GetByTermAsync(_termId, programId: 1, yearLevel: 2);

        Assert.Single(rows);
        Assert.Equal("Wanted, Test", rows.Single().StudentName);
    }

    [Fact]
    public async Task RowsAreOrderedByName_SoThePrintedListIsScannable()
    {
        SeedStudent("Zamora");
        SeedStudent("Abad");
        SeedStudent("Mendoza");

        var rows = await _service.GetByTermAsync(_termId, null, null);

        Assert.Equal(
            new[] { "Abad, Test", "Mendoza, Test", "Zamora, Test" },
            rows.Select(r => r.StudentName).ToArray());
    }

    [Fact]
    public async Task TheTermLabelIsOnTheRecordedRow()
    {
        var student = SeedStudent("Labelled");
        SeedPayment(student, _termId, plan: PaymentPlans.FullSemester);

        var row = (await _service.GetByTermAsync(_termId, null, null)).Single();

        Assert.NotNull(row.Status);
        Assert.False(string.IsNullOrWhiteSpace(row.Status!.TermLabel));
        Assert.Equal(PaymentPlans.FullSemester, row.Status.Plan);
    }

    [Fact]
    public async Task AnUnknownTerm_IsNotFound()
    {
        await Assert.ThrowsAsync<KeyNotFoundException>(
            () => _service.GetByTermAsync(Guid.NewGuid(), null, null));
    }
}
