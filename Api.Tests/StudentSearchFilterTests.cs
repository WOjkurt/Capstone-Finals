using Api.Auth;
using Api.Controllers;
using Api.Data;
using Api.Domain.IdentityAccess;
using Api.DTOs.Enrollment;
using Api.Repositories;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Api.Tests;

/// <summary>
/// The year-level and standing filters on the Students screen.
///
/// These have to be server-side: the search returns at most 20 rows, so filtering the page the
/// browser already holds would answer "none" while matches sat beyond the cap -- a filtered list
/// that looks like the whole list, which is the failure these filters exist to avoid.
///
/// Standing is derived from GraduatedOn and LeftOn, never from StudentStatus. That column is an
/// untyped int whose only documented value is "1 // Enrolled", so it cannot be filtered on
/// honestly.
/// </summary>
public class StudentSearchFilterTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly UserDetailsRepository _userDetailsRepo;
    private readonly UserRepository _userRepo;
    private readonly StudentsController _controller;

    public StudentSearchFilterTests()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(databaseName: Guid.NewGuid().ToString())
            .Options;
        _context = new TestAppDbContext(options);
        _userDetailsRepo = new UserDetailsRepository(_context);
        _userRepo = new UserRepository(_context);
        _controller = new StudentsController(_context, _userDetailsRepo);

        var httpContext = new DefaultHttpContext();
        httpContext.Items["role"] = RoleUtils.Registrar;
        httpContext.Items["user_id"] = Guid.NewGuid();
        _controller.ControllerContext = new ControllerContext { HttpContext = httpContext };
    }

    public void Dispose() => _context.Dispose();

    private async Task<Guid> SeedStudentAsync(
        string lastname,
        int? yearLevel = null,
        int? programId = null,
        DateOnly? graduatedOn = null,
        DateOnly? leftOn = null)
    {
        var user = new User
        {
            UserID = Guid.NewGuid(),
            Email = $"{lastname.ToLowerInvariant()}@dbtc-cebu.edu.ph",
            FirebaseUID = $"fb-{Guid.NewGuid():N}",
            Role = RoleUtils.Student,
            IsActive = true
        };
        await _userRepo.AddAsync(user);
        await _userDetailsRepo.AddAsync(new UserDetails
        {
            UserDetailID = Guid.NewGuid(),
            UserID = user.UserID,
            Firstname = "Test",
            Lastname = lastname,
            YearLevel = yearLevel,
            ProgramID = programId,
            GraduatedOn = graduatedOn,
            LeftOn = leftOn
        });
        return user.UserID;
    }

    private async Task<List<StudentSearchResultDto>> SearchAsync(
        int? yearLevel = null, string? standing = null, int? programId = null)
    {
        var result = await _controller.Search(null, null, programId, yearLevel, standing);
        var ok = Assert.IsType<OkObjectResult>(result);
        return Assert.IsAssignableFrom<List<StudentSearchResultDto>>(ok.Value);
    }

    [Fact]
    public async Task YearLevel_ReturnsOnlyThatYear()
    {
        var second = await SeedStudentAsync("Second", yearLevel: 2);
        var third = await SeedStudentAsync("Third", yearLevel: 3);

        var list = await SearchAsync(yearLevel: 2);

        Assert.Contains(list, s => s.UserId == second);
        Assert.DoesNotContain(list, s => s.UserId == third);
    }

    [Fact]
    public async Task YearLevel_DoesNotSweepInStudentsWithNoYearOnFile()
    {
        // Imported records can have no year level. They must not land in year 1 by accident.
        var unknown = await SeedStudentAsync("Unknown", yearLevel: null);
        var first = await SeedStudentAsync("First", yearLevel: 1);

        var list = await SearchAsync(yearLevel: 1);

        Assert.Contains(list, s => s.UserId == first);
        Assert.DoesNotContain(list, s => s.UserId == unknown);
    }

    [Fact]
    public async Task Standing_Studying_ExcludesGraduatedAndLeft()
    {
        var studying = await SeedStudentAsync("Studying");
        var graduated = await SeedStudentAsync("Graduated", graduatedOn: new DateOnly(2026, 4, 1));
        var left = await SeedStudentAsync("Left", leftOn: new DateOnly(2026, 6, 1));

        var list = await SearchAsync(standing: StudentStandings.Studying);

        Assert.Contains(list, s => s.UserId == studying);
        Assert.DoesNotContain(list, s => s.UserId == graduated);
        Assert.DoesNotContain(list, s => s.UserId == left);
    }

    [Fact]
    public async Task Standing_Graduated_ReturnsOnlyGraduates()
    {
        var studying = await SeedStudentAsync("Studying");
        var graduated = await SeedStudentAsync("Graduated", graduatedOn: new DateOnly(2026, 4, 1));

        var list = await SearchAsync(standing: StudentStandings.Graduated);

        Assert.Contains(list, s => s.UserId == graduated);
        Assert.DoesNotContain(list, s => s.UserId == studying);
    }

    [Fact]
    public async Task Standing_Left_ExcludesAGraduateWhoAlsoHasALeftDate()
    {
        // Both dates set is a data error. Graduated wins, so the record surfaces under the
        // outcome that counts rather than being lost between the two filters.
        var both = await SeedStudentAsync("Both",
            graduatedOn: new DateOnly(2026, 4, 1), leftOn: new DateOnly(2026, 6, 1));
        var left = await SeedStudentAsync("Left", leftOn: new DateOnly(2026, 6, 1));

        var leftList = await SearchAsync(standing: StudentStandings.Left);
        Assert.Contains(leftList, s => s.UserId == left);
        Assert.DoesNotContain(leftList, s => s.UserId == both);

        var gradList = await SearchAsync(standing: StudentStandings.Graduated);
        Assert.Contains(gradList, s => s.UserId == both);
    }

    [Fact]
    public async Task Standing_IsCaseInsensitive()
    {
        var graduated = await SeedStudentAsync("Graduated", graduatedOn: new DateOnly(2026, 4, 1));

        var list = await SearchAsync(standing: "graduated");

        Assert.Contains(list, s => s.UserId == graduated);
    }

    [Fact]
    public async Task Standing_UnknownValue_IsRefusedRatherThanIgnored()
    {
        await SeedStudentAsync("Studying");

        var result = await _controller.Search(null, null, null, null, "enrolled");

        Assert.IsType<BadRequestObjectResult>(result);
    }

    [Fact]
    public async Task Standing_ReportedOnEveryRow()
    {
        await SeedStudentAsync("Studying");
        await SeedStudentAsync("Graduated", graduatedOn: new DateOnly(2026, 4, 1));
        await SeedStudentAsync("Left", leftOn: new DateOnly(2026, 6, 1));

        var list = await SearchAsync();

        Assert.Equal(StudentStandings.Studying, list.Single(s => s.FullName.EndsWith("Studying")).Standing);
        Assert.Equal(StudentStandings.Graduated, list.Single(s => s.FullName.EndsWith("Graduated")).Standing);
        Assert.Equal(StudentStandings.Left, list.Single(s => s.FullName.EndsWith("Left")).Standing);
    }

    // P1 (batch 3): the Students page opened a graduate as "Still studying", because the search
    // said "Graduated" but never sent the date the chip and the correction window need.
    [Fact]
    public async Task GraduatedOn_SentWithEveryRow()
    {
        await SeedStudentAsync("Studying");
        await SeedStudentAsync("Graduated", graduatedOn: new DateOnly(2026, 4, 1));

        var list = await SearchAsync();

        Assert.Equal(new DateOnly(2026, 4, 1), list.Single(s => s.FullName.EndsWith("Graduated")).GraduatedOn);
        Assert.Null(list.Single(s => s.FullName.EndsWith("Studying")).GraduatedOn);
    }

    [Fact]
    public async Task YearLevelAndStanding_Combine()
    {
        var wanted = await SeedStudentAsync("Wanted", yearLevel: 4);
        var wrongYear = await SeedStudentAsync("WrongYear", yearLevel: 2);
        var wrongStanding = await SeedStudentAsync("WrongStanding", yearLevel: 4,
            graduatedOn: new DateOnly(2026, 4, 1));

        var list = await SearchAsync(yearLevel: 4, standing: StudentStandings.Studying);

        Assert.Contains(list, s => s.UserId == wanted);
        Assert.DoesNotContain(list, s => s.UserId == wrongYear);
        Assert.DoesNotContain(list, s => s.UserId == wrongStanding);
    }

    [Fact]
    public async Task NoFilters_ReturnsEveryone()
    {
        await SeedStudentAsync("Studying", yearLevel: 1);
        await SeedStudentAsync("Graduated", graduatedOn: new DateOnly(2026, 4, 1));

        var list = await SearchAsync();

        Assert.Equal(2, list.Count);
    }
}
