using Api.Auth;
using Api.Common;
using Api.Domain.Enrollment;
using Api.Domain.IdentityAccess;
using Api.DTOs.Setup;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Api.Tests;

/// <summary>
/// The grading system as a setting rather than a number buried in the code.
///
/// <para>
/// It used to be written three times: twice as a bare <c>&gt; 3.0m</c> inside GradeService and
/// once as GradeScale.PassingMax, so the scale had more than one source of truth and the office
/// had no way to see what it was. The passing mark now comes from SchoolSettings, defaults to
/// the DBTC 3.0 when nobody has set it, and every place that decides Passed or Failed reads it.
/// </para>
///
/// <para>
/// It is deliberately NOT retroactive. A grade's remark is worked out when the mark is recorded
/// and stored on the row, so changing the passing mark leaves every existing grade exactly as it
/// was -- a student who passed under the old mark did pass, and a transcript printed last year
/// must not quietly change meaning.
/// </para>
/// </summary>
public class GradingSystemTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly SchoolSettingsService _service;
    private readonly Guid _registrar = Guid.NewGuid();

    public GradingSystemTests()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(databaseName: Guid.NewGuid().ToString())
            .Options;
        _context = new TestAppDbContext(options);
        _service = new SchoolSettingsService(_context);
        _context.Users.Add(new User { UserID = _registrar, FirebaseUID = "fb-r", Email = "r@dbtc-cebu.edu.ph", Role = RoleUtils.Registrar, IsActive = true });
        _context.UserDetails.Add(new UserDetails { UserDetailID = Guid.NewGuid(), UserID = _registrar, Firstname = "Rita", Lastname = "Reg" });
        _context.SaveChanges();
    }

    public void Dispose()
    {
        _context.Database.EnsureDeleted();
        _context.Dispose();
    }

    [Fact]
    public async Task WithNothingSet_TheDbtcScaleIsWhatTheOfficeSees()
    {
        var dto = await _service.GetGradingSystemAsync();

        Assert.Equal(1.0m, dto.MinGrade);
        Assert.Equal(5.0m, dto.MaxGrade);
        Assert.Equal(3.0m, dto.PassingGrade);
        Assert.True(dto.IsDefault);
        Assert.Null(dto.UpdatedBy);
        Assert.Contains("1.0 to 3.0 passes", dto.Passing);
        Assert.Contains("steps of 0.1", dto.Steps);
    }

    [Fact]
    public async Task SettingIt_RecordsWhoChangedItAndWhen()
    {
        var saved = await _service.SaveGradingSystemAsync(new SaveGradingSystemDto { PassingGrade = 2.5m }, _registrar);

        Assert.Equal(2.5m, saved.PassingGrade);
        Assert.False(saved.IsDefault);
        Assert.Equal("Rita Reg", saved.UpdatedBy);
        Assert.NotNull(saved.UpdatedAt);
        Assert.Contains("1.0 to 2.5 passes", saved.Passing);
    }

    [Theory]
    [InlineData("3.15")]   // not a step the scale can produce
    [InlineData("0.5")]    // off the bottom
    [InlineData("5.5")]    // off the top
    [InlineData("5.0")]    // the top of the scale: nobody could ever fail
    public async Task AMarkTheScaleCannotProduce_IsRefused(string value)
    {
        var ex = await Assert.ThrowsAsync<InvalidOperationException>(
            () => _service.SaveGradingSystemAsync(new SaveGradingSystemDto { PassingGrade = decimal.Parse(value) }, _registrar));

        Assert.Contains("passing mark", ex.Message);
        Assert.True((await _service.GetGradingSystemAsync()).IsDefault);
    }

    [Fact]
    public async Task ChangingItLeavesTheOtherSettingsAlone()
    {
        await _service.SaveDeansListRulesAsync(new SaveDeansListRulesDto { MaxGwa = 1.7m, WorstGrade = 2.3m }, _registrar);

        await _service.SaveGradingSystemAsync(new SaveGradingSystemDto { PassingGrade = 2.5m }, _registrar);

        var deans = await _service.GetDeansListRulesAsync();
        Assert.Equal(1.7m, deans.MaxGwa);
        Assert.Equal(2.3m, deans.WorstGrade);
    }

    // ── The scale itself ─────────────────────────────────────────────────────

    [Theory]
    [InlineData("2.9", null, 1)]
    [InlineData("3.0", null, 1)]
    [InlineData("3.1", null, 2)]
    [InlineData("2.5", "2.5", 1)]   // exactly the mark still passes
    [InlineData("2.6", "2.5", 2)]
    [InlineData("3.0", "2.5", 2)]   // would have passed under the default
    [InlineData("4.0", "4.0", 1)]   // a lenient school
    public void TheRemarkFollowsTheSchoolsPassingMark(string grade, string? passing, int expected)
        => Assert.Equal(expected, GradeScale.Remarks(decimal.Parse(grade), passing == null ? null : decimal.Parse(passing)));

    [Fact]
    public void WithNoMarkGiven_TheDbtcDefaultApplies()
        => Assert.Equal(GradeScale.Remarks(3.1m, GradeScale.PassingMax), GradeScale.Remarks(3.1m));

    /// <summary>
    /// The guard against the bug this replaced: nothing outside GradeScale may decide what
    /// passes. Two bare "> 3.0m" expressions inside GradeService used to, so a school that
    /// changed its passing mark would have had grades judged by two different rules.
    /// </summary>
    [Fact]
    public void NoServiceDecidesPassingForItself()
    {
        var dir = AppContext.BaseDirectory;
        while (dir != null && !Directory.Exists(Path.Combine(dir, "Api", "Services")))
        {
            dir = Directory.GetParent(dir)?.FullName;
        }
        Assert.NotNull(dir);

        var offenders = new List<string>();
        foreach (var file in Directory.GetFiles(Path.Combine(dir!, "Api", "Services"), "*.cs"))
        {
            var text = File.ReadAllText(file);
            if (System.Text.RegularExpressions.Regex.IsMatch(text, @"[<>]=?\s*3\.0m"))
            {
                offenders.Add(Path.GetFileName(file));
            }
        }

        Assert.True(offenders.Count == 0,
            "These compare a grade against 3.0 directly instead of asking GradeScale, so they ignore "
            + "the school's passing mark: " + string.Join(", ", offenders));
    }
}
