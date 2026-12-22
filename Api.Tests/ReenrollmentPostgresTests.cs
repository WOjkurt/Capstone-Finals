using Api.Domain.Enrollment;
using Api.DTOs.Reenrollment;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Api.Tests;

/// <summary>
/// Re-enrolling against the real unique indexes, which the in-memory database does not have.
/// A second re-enrollment hit the school email index and was told "You already sent your
/// enrollment" (A3); a withdrawn student could not enroll again that term (A10).
/// </summary>
public partial class SchoolYearPostgresTests
{
    private Task OpenEnrollment(Guid term, DateOnly day) => Step(async sp =>
    {
        var db = Svc<AppDbContext>(sp);
        await db.AcademicTerms.Where(t => t.EnrollmentOpensOn != null)
            .ExecuteUpdateAsync(s => s.SetProperty(t => t.EnrollmentOpensOn, (DateOnly?)null).SetProperty(t => t.EnrollmentClosesOn, (DateOnly?)null));
        await db.AcademicTerms.Where(t => t.TermID == term)
            .ExecuteUpdateAsync(s => s.SetProperty(t => t.EnrollmentOpensOn, day).SetProperty(t => t.EnrollmentClosesOn, day));
    });

    /// <summary>The student's first enrollment, as the office made it: an application holding their school email, a passed subject, cleared.</summary>
    private async Task FirstEnrollment()
    {
        await Step(async sp =>
        {
            var db = Svc<AppDbContext>(sp);
            var response = new EnrollmentResponse { ResponseID = Guid.NewGuid(), Timestamp = DateTime.UtcNow, EmailAddress = "ana@gmail.com", IsProcessed = true };
            db.EnrollmentResponses.Add(response);
            db.EnrollmentApplications.Add(new EnrollmentApplication
            {
                ApplicationID = Guid.NewGuid(), ResponseID = response.ResponseID, ProgramID = _program, TermID = _term1,
                Status = EnrollmentApplicationStatus.Confirmed, StudentUserID = _student, CreatedAt = DateTime.UtcNow.AddMonths(-5),
                SchoolEmail = (await db.Users.SingleAsync(u => u.UserID == _student)).Email,
            });
            await db.SaveChangesAsync();
        });
        await Enroll(_term1, "MJ 101");
        await Grade("MJ 101", _term1, 2m);
        await Step(sp => Svc<IGradeClearanceService>(sp).SetClearanceAsync(_student, _term1, true, _registrar));
    }

    private Task<(string State, Exception? Error)> ReEnroll(DateOnly day) => Step(async sp =>
    {
        var service = new ReenrollmentService(Svc<AppDbContext>(sp));
        var status = await service.GetStatusAsync(_student, day);
        if (status.State != ReenrollmentStates.Ready) return (status.State, (Exception?)null);
        var form = status.Form!;
        form.MiddleName = "S"; form.Suffix = "N/A"; form.PlaceOfBirth = "Cebu"; form.DateOfBirth = new DateOnly(2006, 1, 1);
        form.Sex = "Female"; form.CivilStatus = "Single"; form.Nationality = "Filipino"; form.MobileNumber = "09171111111"; form.CityMunicipality = "Cebu";
        var error = await Record.ExceptionAsync(() => service.SubmitAsync(_student, new SubmitReenrollmentDto
        {
            TermId = status.TermId!.Value, YearLevel = status.YearLevelChoices[0], Form = form, Contacts = status.Contacts, Confirmed = true
        }, day));
        return (status.State, error);
    });

    [PostgresFact]
    public async Task AStudentWhoseEmailIsOnTheirFirstApplication_CanReEnroll()
    {
        await Seed();
        await Admit();
        await FirstEnrollment();
        var day = new DateOnly(2027, 1, 5);
        await OpenEnrollment(_term2, day);

        var (state, error) = await ReEnroll(day);

        Assert.Equal(ReenrollmentStates.Ready, state);
        Assert.Null(error);
        Assert.Equal(1, await Step(sp => Svc<AppDbContext>(sp).EnrollmentApplications.CountAsync(a => a.StudentUserID == _student && a.TermID == _term2)));
    }

    [PostgresFact]
    public async Task AWithdrawnStudent_CanEnrollAgainThatTerm()
    {
        await Seed();
        await Admit();
        await FirstEnrollment();
        var day = new DateOnly(2027, 1, 5);
        await OpenEnrollment(_term2, day);
        Assert.Null((await ReEnroll(day)).Error);
        await Step(async sp => await Svc<AppDbContext>(sp).EnrollmentApplications
            .Where(a => a.StudentUserID == _student && a.TermID == _term2)
            .ExecuteUpdateAsync(s => s.SetProperty(a => a.Status, EnrollmentApplicationStatus.Withdrawn)));

        var (state, error) = await ReEnroll(day);

        Assert.Equal(ReenrollmentStates.Ready, state);
        Assert.Null(error);
    }
}
