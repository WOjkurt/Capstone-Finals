using System.Net;
using Api.Auth;
using Xunit;

namespace Api.Tests;

/// <summary>
/// The Enrollment list read over real HTTP, because the bug these cover cannot happen anywhere
/// else.
///
/// <para>
/// `GET /api/EnrollmentApplications` takes <c>status</c> as its own string parameter AND an
/// <c>EnrollmentListFilterDto</c> bound from the same query string. That DTO has an <c>int?
/// Status</c>, so <c>?status=approved</c> was bound twice: once to the string, once to the int,
/// where "approved" is not a number. [ApiController] turns that into an automatic 400 BEFORE the
/// action runs — so every test that called the service directly passed, the whole suite was
/// green, and the Registrar's dashboard broke on load in production with "The value 'approved'
/// is not valid for Status".
/// </para>
/// <para>
/// Any test that reaches past model binding is blind to this. These go through the pipeline.
/// </para>
/// </summary>
public class EnrollmentListQueryBindingTests : IClassFixture<SecurityApiFactory>
{
    private readonly SecurityApiFactory _factory;
    private readonly HttpClient _client;

    public EnrollmentListQueryBindingTests(SecurityApiFactory factory)
    {
        _factory = factory;
        _client = factory.CreateClient();
        factory.Seed();
    }

    private async Task<HttpResponseMessage> GetAsync(string url)
    {
        var request = new HttpRequestMessage(HttpMethod.Get, url);
        request.Headers.Add("X-Test-User", SecurityApiFactory.Registrar.ToString());
        request.Headers.Add("X-Test-Role", RoleUtils.Registrar.ToString());
        return await _client.SendAsync(request);
    }

    /// <summary>The exact call the Registrar's dashboard makes on every load.</summary>
    [Theory]
    [InlineData("pending")]
    [InlineData("approved")]
    [InlineData("rejected")]
    [InlineData("active")]
    [InlineData("confirmed")]
    [InlineData("withdrawn")]
    public async Task AStatusNamedInWordsIsAccepted(string status)
    {
        var response = await GetAsync($"/api/EnrollmentApplications?status={status}");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    [Fact]
    public async Task AStatusGivenAsANumberStillWorks()
    {
        Assert.Equal(HttpStatusCode.OK, (await GetAsync("/api/EnrollmentApplications?status=2")).StatusCode);
    }

    [Fact]
    public async Task NoStatusAtAllIsTheWholeList()
    {
        Assert.Equal(HttpStatusCode.OK, (await GetAsync("/api/EnrollmentApplications")).StatusCode);
    }

    /// <summary>
    /// What a student's own enrollment history asks for. The id goes in the same query string as
    /// everything else, so it is worth proving it binds rather than 400s like the status did.
    /// </summary>
    [Fact]
    public async Task AStudentIdBindsFromTheQuery()
    {
        var response = await GetAsync(
            $"/api/EnrollmentApplications?studentUserID={SecurityApiFactory.Registrar}");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    [Fact]
    public async Task AStudentIdThatIsNotAGuidIsRefusedRatherThanIgnored()
    {
        var response = await GetAsync("/api/EnrollmentApplications?studentUserID=not-a-guid");
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    [Fact]
    public async Task TheFiltersBindFromTheQueryAlongsideTheStatusName()
    {
        var response = await GetAsync(
            "/api/EnrollmentApplications?status=approved&schoolYear=2026-2027&semester=2" +
            "&yearLevel=3&isReturning=true&programID=1&enrollmentFeePaid=false" +
            "&confirmedFrom=2026-11-01&confirmedTo=2026-11-30&search=cruz");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    [Fact]
    public async Task AStatusThatIsNotAStatusIsStillRefusedClearly()
    {
        // The guard must not disappear with the fix: a wrong word earns a 400 from our own
        // message, naming what is allowed, rather than a model-binding complaint about an int.
        var response = await GetAsync("/api/EnrollmentApplications?status=banana");
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);

        var body = await response.Content.ReadAsStringAsync();
        Assert.Contains("confirmed", body);
        Assert.Contains("withdrawn", body);
        Assert.DoesNotContain("not valid for Status", body);
    }

    [Fact]
    public async Task ADateRangeThatRunsBackwardsIsRefused()
    {
        var response = await GetAsync(
            "/api/EnrollmentApplications?confirmedFrom=2026-11-30&confirmedTo=2026-11-01");
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        Assert.Contains("cannot be before", await response.Content.ReadAsStringAsync());
    }
}
