using Api.Domain.Enrollment;
using Api.DTOs.Enrollment;
using Api.Repositories;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace Api.Tests;

/// <summary>
/// Two staff acting on one form or application at the same moment. Each attempt runs in its own
/// scope, so its own database connection, the way two requests do. Only a real database shows
/// this: the in-memory one runs one after the other.
/// </summary>
public class EnrollmentRacePostgresTests
{
    private readonly ServiceProvider _root;
    private readonly int _year = 3000 + Random.Shared.Next(0, 6000);
    private readonly Guid _term = Guid.NewGuid();
    private readonly Guid _staff = Guid.NewGuid();
    private int _program;

    public EnrollmentRacePostgresTests()
    {
        var services = new ServiceCollection();
        services.AddLogging();
        services.AddDbContext<AppDbContext>(b => b.UseNpgsql(Environment.GetEnvironmentVariable("TEST_POSTGRES")));
        services.AddScoped<IUserRepository, UserRepository>();
        services.AddScoped<IUserDetailsRepository, UserDetailsRepository>();
        services.AddScoped<IEnrollmentResponseRepository, EnrollmentResponseRepository>();
        services.AddScoped<IEnrollmentApplicationRepository, EnrollmentApplicationRepository>();
        services.AddScoped<IEnrollmentFormRepository, EnrollmentFormRepository>();
        services.AddScoped<IContactRepository, ContactRepository>();
        services.AddScoped<IEnrollmentService, EnrollmentService>();
        _root = services.BuildServiceProvider();
    }

    /// <summary>"ok", or the kind of refusal.</summary>
    private async Task<string> Attempt(Func<IEnrollmentService, Task> work)
    {
        using var scope = _root.CreateScope();
        try
        {
            await work(scope.ServiceProvider.GetRequiredService<IEnrollmentService>());
            return "ok";
        }
        catch (InvalidOperationException)
        {
            return "refused";
        }
    }

    private async Task<T> Db<T>(Func<AppDbContext, Task<T>> work)
    {
        using var scope = _root.CreateScope();
        return await work(scope.ServiceProvider.GetRequiredService<AppDbContext>());
    }

    private async Task Seed() => await Db(async db =>
    {
        db.AcademicTerms.Add(new AcademicTerm { TermID = _term, SchoolYear = $"{_year}-{_year + 1}", Semester = 1 });
        db.Users.Add(new Api.Domain.IdentityAccess.User { UserID = _staff, FirebaseUID = _staff.ToString("N"), Email = $"{_staff:N}@example.com", Role = 2 });
        var program = new AcademicProgram { ProgramCode = "R" + Random.Shared.Next(1, 999999), ProgramName = "Race" };
        db.Add(program);
        await db.SaveChangesAsync();
        _program = program.ProgramID;
        return 0;
    });

    private async Task<Guid> Response()
    {
        var id = Guid.NewGuid();
        await Db(async db =>
        {
            db.EnrollmentResponses.Add(new EnrollmentResponse { ResponseID = id, EmailAddress = $"{id:N}@example.com", Timestamp = DateTime.UtcNow });
            return await db.SaveChangesAsync();
        });
        return id;
    }

    private CreateEnrollmentApplicationDto Process(Guid response) => new()
    {
        ResponseID = response, ProgramID = _program, TermID = _term, Contacts = [],
        Form = new()
        {
            FirstName = "Ana", MiddleName = "", LastName = "Cruz", Suffix = "", YearLevel = 1, PlaceOfBirth = "Cebu", Sex = "Female",
            CivilStatus = "Single", Nationality = "Filipino", MobileNumber = "09171234567", Barangay = "Pardo", Province = "Cebu",
            ZipCode = "6000", LastSchoolAttended = "Abellana NHS", SchoolAddress = "Cebu City", PreviousCollege = "", PreviousCourse = ""
        },
    };

    [PostgresFact]
    public async Task TwoStaffProcessingOneForm_MakeOneApplication()
    {
        await Seed();
        for (var i = 0; i < 5; i++)
        {
            var response = await Response();

            var results = await Task.WhenAll(
                Task.Run(() => Attempt(s => s.CreateApplicationAsync(Process(response), _staff))),
                Task.Run(() => Attempt(s => s.CreateApplicationAsync(Process(response), _staff))));

            Assert.Equal(1, await Db(db => db.EnrollmentApplications.CountAsync(a => a.ResponseID == response)));
            Assert.Equal(new[] { "ok", "refused" }, results.Order());
        }
    }

    [PostgresFact]
    public async Task ApproveAndRejectAtOnce_OnlyOneHappens()
    {
        await Seed();
        for (var i = 0; i < 5; i++)
        {
            var response = await Response();
            var application = Guid.Empty;
            Assert.Equal("ok", await Attempt(async s => application = await s.CreateApplicationAsync(Process(response), _staff)));

            var results = await Task.WhenAll(
                Task.Run(() => Attempt(s => s.ApproveApplicationAsync(application, _staff, null, "Will pay tomorrow"))),
                Task.Run(() => Attempt(s => s.RejectApplicationAsync(application, _staff, "Missing papers"))));

            // One wins; the other is told the application is no longer Pending.
            Assert.Equal(new[] { "ok", "refused" }, results.Order());
            var status = await Db(db => db.EnrollmentApplications.Where(a => a.ApplicationID == application).Select(a => a.Status).SingleAsync());
            Assert.Equal(results[0] == "ok" ? EnrollmentApplicationStatus.Approved : EnrollmentApplicationStatus.Rejected, status);
        }
    }

    /// <summary>A date in the address has no time zone, and Postgres would not compare it with a timestamp.</summary>
    [PostgresFact]
    public async Task TheConfirmedDatesAndPaidFilters_RunOnPostgres()
    {
        await Seed();
        var response = await Response();
        var application = Guid.Empty;
        Assert.Equal("ok", await Attempt(async s => application = await s.CreateApplicationAsync(Process(response), _staff)));
        // 7:00 in the morning on 20 November in Cebu.
        await Db(async db =>
        {
            var row = await db.EnrollmentApplications.SingleAsync(a => a.ApplicationID == application);
            (row.Status, row.ConfirmedAt, row.ConfirmedByUserID) =
                (EnrollmentApplicationStatus.Confirmed, new DateTime(2026, 11, 19, 23, 0, 0, DateTimeKind.Utc), _staff);
            return await db.SaveChangesAsync();
        });

        async Task<int> Count(EnrollmentListFilterDto filter)
        {
            filter.ProgramID = _program;
            using var scope = _root.CreateScope();
            return (await scope.ServiceProvider.GetRequiredService<IEnrollmentService>().GetApplicationsAsync(filter)).Count();
        }

        DateTime Day(int day) => new(2026, 11, day, 0, 0, 0, DateTimeKind.Unspecified);
        Assert.Equal(1, await Count(new() { ConfirmedFrom = Day(20), ConfirmedTo = Day(20) }));
        Assert.Equal(0, await Count(new() { ConfirmedTo = Day(19) }));
        Assert.Equal(0, await Count(new() { ConfirmedFrom = Day(21) }));

        Assert.Equal(1, await Count(new() { EnrollmentFeePaid = false }));
        Assert.Equal(0, await Count(new() { EnrollmentFeePaid = true }));
        await Db(async db =>
        {
            db.ApplicationFees.Add(new ApplicationFee { ApplicationID = application, RecordedByUserID = _staff, RecordedAt = DateTime.UtcNow });
            return await db.SaveChangesAsync();
        });
        Assert.Equal(1, await Count(new() { EnrollmentFeePaid = true }));
    }

    [PostgresFact]
    public async Task AnLrnThatIsNotTwelveDigits_IsRefused_AndTheFormStaysWaiting()
    {
        await Seed();
        var response = await Response();
        var dto = Process(response);
        dto.Form.LRN = "12345";

        using (var scope = _root.CreateScope())
        {
            var error = await Assert.ThrowsAsync<InvalidOperationException>(() =>
                scope.ServiceProvider.GetRequiredService<IEnrollmentService>().CreateApplicationAsync(dto, _staff));
            Assert.Contains("12 digits", error.Message);
        }
        Assert.False(await Db(db => db.EnrollmentResponses.Where(r => r.ResponseID == response).Select(r => r.IsProcessed).SingleAsync()));

        dto.Form.LRN = "1234-5678-9012";
        Assert.Equal("ok", await Attempt(s => s.CreateApplicationAsync(dto, _staff)));
        Assert.Equal("123456789012", await Db(db => db.EnrollmentForms.Where(f => f.Application!.ResponseID == response).Select(f => f.LRN).SingleAsync()));
    }
}
