using Api.Domain.Enrollment;
using Api.DTOs.Enrollment;
using Api.Services;
using Api.Services.Mail;
using Microsoft.EntityFrameworkCore;
using Moq;
using Xunit;

namespace Api.Tests;

/// <summary>
/// Kurt, 2026-12-11: the page told applicants "we do not send a confirmation email" and to quote a
/// reference the office could not look up. Now the reference is emailed the moment they apply,
/// and nothing about the email can undo the application.
/// </summary>
public class ApplicationReceivedEmailTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly Mock<IEnrollmentService> _enrollment = new();
    private readonly Guid _responseId = Guid.Parse("7bc95cd0-0000-4000-8000-000000000001");
    private static readonly DateOnly Today = new(2026, 11, 20);

    public ApplicationReceivedEmailTests()
    {
        _context = new TestAppDbContext(new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(Guid.NewGuid().ToString()).Options);
        _context.AcademicTerms.Add(new AcademicTerm
        {
            TermID = Guid.NewGuid(), SchoolYear = "2026-2027", Semester = 2,
            EnrollmentOpensOn = new DateOnly(2026, 11, 17), EnrollmentClosesOn = new DateOnly(2026, 11, 28),
        });
        _context.AcademicPrograms.Add(new AcademicProgram { ProgramID = 2, ProgramCode = "BSIT", ProgramName = "BS Information Technology" });
        _context.SaveChanges();
        _enrollment.Setup(e => e.CreateResponseAsync(It.IsAny<CreateEnrollmentResponseDto>())).ReturnsAsync(_responseId);
    }

    public void Dispose() => _context.Dispose();

    private static CreateEnrollmentResponseDto Application() => new()
    {
        EmailAddress = "  Ana.Cruz@Example.com ",
        Form = new ResponseFormDataDto
        {
            FirstName = "Ana", LastName = "Cruz", StudentType = 1, IncomingCourse = "BSIT",
            MobileNumber = "09171234567", DateOfBirth = "2005-03-14", YearGraduated = "2024",
            Sex = "Female", CivilStatus = "Single", Nationality = "Filipino", LastSchoolAttended = "Abellana National School",
            Barangay = "Pardo", CityOfMunicipality = "Cebu City", Province = "Cebu", ZipCode = "6000",
        },
    };

    [Fact]
    public async Task Applying_EmailsTheReferenceToTheAddressGiven()
    {
        var mailer = new FakeMailer();
        var receipt = await new PublicEnrollmentService(_context, _enrollment.Object, mailer).SubmitAsync(Application(), Today);

        Assert.True(receipt.Emailed);
        var sent = Assert.Single(mailer.Messages);
        Assert.Equal("ana.cruz@example.com", sent.To);
        Assert.Equal("We received your DBTC-Cebu application", sent.Subject);
        Assert.Contains("Hello Ana,", sent.Body);
        Assert.Contains("7BC95CD0", sent.Body);
        Assert.Contains("2026-2027 (2nd Sem)", sent.Body);
        Assert.DoesNotContain("accepted", sent.Body, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public async Task AMailServerThatRefuses_StillLeavesTheApplicationSent()
    {
        var mailer = new FakeMailer { Fails = true };
        var receipt = await new PublicEnrollmentService(_context, _enrollment.Object, mailer).SubmitAsync(Application(), Today);

        Assert.False(receipt.Emailed);
        Assert.Equal("7BC95CD0", receipt.Reference);
        _enrollment.Verify(e => e.CreateResponseAsync(It.IsAny<CreateEnrollmentResponseDto>()), Times.Once);
    }

    [Fact]
    public async Task AMailServerThatThrows_StillLeavesTheApplicationSent()
    {
        var mailer = new Mock<ISchoolMailer>();
        mailer.Setup(m => m.SendAsync(It.IsAny<string>(), It.IsAny<string>(), It.IsAny<string>(), It.IsAny<CancellationToken>()))
            .ThrowsAsync(new InvalidOperationException("SMTP down"));

        var receipt = await new PublicEnrollmentService(_context, _enrollment.Object, mailer.Object).SubmitAsync(Application(), Today);

        Assert.False(receipt.Emailed);
        Assert.Equal("7BC95CD0", receipt.Reference);
    }

    [Fact]
    public async Task ARefusedApplication_SendsNothing()
    {
        var mailer = new FakeMailer();
        var bad = Application();
        bad.Form!.FirstName = "";
        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            new PublicEnrollmentService(_context, _enrollment.Object, mailer).SubmitAsync(bad, Today));
        Assert.Empty(mailer.Messages);
    }
}
