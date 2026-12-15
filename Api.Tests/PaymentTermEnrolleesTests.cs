using Api.Auth;
using Api.Data;
using Api.Domain.Enrollment;
using Api.Domain.IdentityAccess;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Api.Tests;

/// <summary>
/// The Accounting Office's "New enrollees" list: this term's enrollees and whether their
/// enrollment fee is ticked.
///
/// <para>
/// Kurt, 13 Dec: he enrolled a new applicant and Accounting could not see them. The office could
/// only search the whole student body, fifty at a time, and a new applicant has no account to
/// find until the Registrar links one. This list starts from the term's applications instead.
/// </para>
/// </summary>
public class PaymentTermEnrolleesTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly PaymentStatusService _service;
    private readonly Guid _termId = Guid.NewGuid();
    private readonly Guid _otherTermId = Guid.NewGuid();

    public PaymentTermEnrolleesTests()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(databaseName: Guid.NewGuid().ToString())
            .Options;
        _context = new TestAppDbContext(options);
        _service = new PaymentStatusService(_context);

        _context.AcademicTerms.Add(new AcademicTerm
        {
            TermID = _termId, SchoolYear = "2026-2027", Semester = 2, IsActive = true
        });
        _context.AcademicTerms.Add(new AcademicTerm
        {
            TermID = _otherTermId, SchoolYear = "2026-2027", Semester = 1, IsActive = false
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

    private Guid SeedStudent(string lastname, int yearLevel = 1)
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
            ProgramID = 1,
            YearLevel = yearLevel,
            StudentID = $"ID-{lastname}",
        });
        _context.SaveChanges();
        return id;
    }

    private Guid SeedApplication(Guid? student, int status, Guid? term = null, int program = 1, bool returning = false,
        string? lastname = null)
    {
        var id = Guid.NewGuid();
        _context.EnrollmentApplications.Add(new EnrollmentApplication
        {
            ApplicationID = id,
            ApplicantFirstname = lastname == null ? null : "Ana",
            ApplicantLastname = lastname,
            ResponseID = Guid.NewGuid(),
            ProgramID = program,
            TermID = term ?? _termId,
            Status = status,
            StudentUserID = student,
            IsReturning = returning,
            CreatedAt = DateTime.UtcNow,
        });
        _context.SaveChanges();
        return id;
    }

    private void TickFee(Guid student, Guid? term = null)
    {
        _context.PaymentStatuses.Add(new PaymentStatus
        {
            PaymentStatusID = Guid.NewGuid(),
            UserID = student,
            TermID = term ?? _termId,
            EnrollmentFeePaid = true,
            RecordedByUserID = Guid.NewGuid(),
            RecordedAt = DateTime.UtcNow,
        });
        _context.SaveChanges();
    }

    [Fact]
    public async Task ALinkedNewEnrollee_IsListedWaitingForTheFee()
    {
        var student = SeedStudent("Reyes");
        SeedApplication(student, EnrollmentApplicationStatus.Active, program: 2);

        var result = await _service.GetEnrolleesAsync(_termId);

        var row = Assert.Single(result.Enrollees);
        Assert.Equal(student, row.UserID);
        Assert.Equal("Reyes", row.Lastname);
        Assert.Equal("ID-Reyes", row.StudentID);
        Assert.Equal("BSME", row.ProgramCode);   // the program they applied to
        Assert.False(row.IsReturning);
        Assert.False(row.EnrollmentFeePaid);
        Assert.Equal("Waiting for the fee", row.StageLabel);
    }

    [Fact]
    public async Task OnceTheFeeIsTicked_TheRowSaysSo()
    {
        var student = SeedStudent("Paid");
        SeedApplication(student, EnrollmentApplicationStatus.Active);
        TickFee(student);

        var row = Assert.Single((await _service.GetEnrolleesAsync(_termId)).Enrollees);

        Assert.True(row.EnrollmentFeePaid);
        Assert.Equal("Ready for the Registrar to confirm", row.StageLabel);
    }

    /// <summary>
    /// The exact case from 13 Dec: applied, no account yet. They are listed, because their fee has
    /// to be recorded before the Registrar approves them and an account exists.
    /// </summary>
    [Fact]
    public async Task AnApplicantWithNoAccount_IsListed_AndTheirFeeCanBeTickedAndUnticked()
    {
        var id = SeedApplication(null, EnrollmentApplicationStatus.Pending, lastname: "Newcomer");

        var row = Assert.Single((await _service.GetEnrolleesAsync(_termId)).Enrollees);
        Assert.Null(row.UserID);
        Assert.Equal(("Ana", "Newcomer", "BSIT"), (row.Firstname, row.Lastname, row.ProgramCode));
        Assert.Equal((false, "Waiting for the fee"), (row.EnrollmentFeePaid, row.StageLabel));

        var clerk = Guid.NewGuid();
        Assert.Equal("Newcomer, Ana", await _service.SaveApplicationFeeAsync(id, true, clerk));
        await _service.SaveApplicationFeeAsync(id, true, Guid.NewGuid());   // twice changes nothing
        Assert.Equal(clerk, Assert.Single(_context.ApplicationFees).RecordedByUserID);
        row = Assert.Single((await _service.GetEnrolleesAsync(_termId)).Enrollees);
        Assert.Equal((true, "Ready for the Registrar to approve"), (row.EnrollmentFeePaid, row.StageLabel));

        await _service.SaveApplicationFeeAsync(id, false, clerk);
        Assert.False(Assert.Single((await _service.GetEnrolleesAsync(_termId)).Enrollees).EnrollmentFeePaid);
    }

    [Fact]
    public async Task AnApplicationFee_IsRefused_OnceThereIsAnAccount_OrTheApplicationIsClosed()
    {
        var linked = SeedApplication(SeedStudent("Linked"), EnrollmentApplicationStatus.Active);
        var rejected = SeedApplication(null, EnrollmentApplicationStatus.Rejected, lastname: "Rejected");

        await Assert.ThrowsAsync<InvalidOperationException>(() => _service.SaveApplicationFeeAsync(linked, true, Guid.NewGuid()));
        await Assert.ThrowsAsync<InvalidOperationException>(() => _service.SaveApplicationFeeAsync(rejected, true, Guid.NewGuid()));
        await Assert.ThrowsAsync<KeyNotFoundException>(() => _service.SaveApplicationFeeAsync(Guid.NewGuid(), true, Guid.NewGuid()));
        Assert.Empty(_context.ApplicationFees);
    }

    [Fact]
    public async Task AReturningStudent_IsListedFromThePendingStage()
    {
        var student = SeedStudent("Back", yearLevel: 3);
        SeedApplication(student, EnrollmentApplicationStatus.Pending, returning: true);

        var row = Assert.Single((await _service.GetEnrolleesAsync(_termId)).Enrollees);

        Assert.True(row.IsReturning);
        Assert.Equal(3, row.YearLevel);
        Assert.Equal("Waiting for the fee", row.StageLabel);
    }

    [Fact]
    public async Task RejectedAndWithdrawn_AreLeftOut()
    {
        SeedApplication(SeedStudent("Rejected"), EnrollmentApplicationStatus.Rejected, returning: true);
        SeedApplication(SeedStudent("Withdrawn"), EnrollmentApplicationStatus.Withdrawn);
        SeedApplication(null, EnrollmentApplicationStatus.Rejected);

        var result = await _service.GetEnrolleesAsync(_termId);

        Assert.Empty(result.Enrollees);
    }

    [Fact]
    public async Task AnotherTermsEnrollees_AndAnotherTermsFee_DoNotLeakIn()
    {
        var thisTerm = SeedStudent("Now");
        var lastTerm = SeedStudent("Before");
        SeedApplication(thisTerm, EnrollmentApplicationStatus.Active);
        SeedApplication(lastTerm, EnrollmentApplicationStatus.Confirmed, term: _otherTermId);
        TickFee(thisTerm, _otherTermId);

        var row = Assert.Single((await _service.GetEnrolleesAsync(_termId)).Enrollees);

        Assert.Equal(thisTerm, row.UserID);
        Assert.False(row.EnrollmentFeePaid, "last term's fee is not this term's");
    }

    [Fact]
    public async Task AConfirmedStudent_ReadsAsEnrolled_AndTheListIsAlphabetical()
    {
        var b = SeedStudent("Bautista");
        var a = SeedStudent("Abella");
        SeedApplication(b, EnrollmentApplicationStatus.Confirmed);
        SeedApplication(a, EnrollmentApplicationStatus.Active);
        TickFee(b);

        var rows = (await _service.GetEnrolleesAsync(_termId)).Enrollees;

        Assert.Equal(["Abella", "Bautista"], rows.Select(r => r.Lastname));
        Assert.Equal("Enrolled", rows[1].StageLabel);
    }

    [Fact]
    public async Task AnUnknownTerm_IsNotFound() =>
        await Assert.ThrowsAsync<KeyNotFoundException>(() => _service.GetEnrolleesAsync(Guid.NewGuid()));
}
