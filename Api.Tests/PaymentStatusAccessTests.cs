using System.Net;
using System.Net.Http.Json;
using Api.Auth;
using Api.Domain.Enrollment;
using Api.DTOs.Payments;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace Api.Tests;

/// <summary>
/// Who may read and who may write a payment status, over real HTTP.
///
/// <para>
/// The role filters are the whole protection on this data, and a filter is an attribute: it is
/// invisible to any test that calls the service directly. That is exactly how a broken Enrollment
/// list reached production with 1,285 green tests behind it.
/// </para>
/// <para>
/// A teacher is the case that matters. Whether a student has paid is none of a teacher's
/// business, and <c>app.is_staff()</c> in the database would have let them read it, which is why
/// rls_08 does not use it.
/// </para>
/// </summary>
public class PaymentStatusAccessTests : IClassFixture<SecurityApiFactory>
{
    private readonly SecurityApiFactory _factory;
    private readonly HttpClient _client;
    private readonly Guid _term = Guid.NewGuid();

    public PaymentStatusAccessTests(SecurityApiFactory factory)
    {
        _factory = factory;
        _client = factory.CreateClient();
        factory.Seed();

        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        if (!db.AcademicTerms.Any(t => t.TermID == _term))
        {
            db.AcademicTerms.Add(new AcademicTerm { TermID = _term, SchoolYear = "2026-2027", Semester = 2 });
            db.SaveChanges();
        }
    }

    private Task<HttpResponseMessage> ReadAs(Guid user, int role)
    {
        var request = new HttpRequestMessage(HttpMethod.Get,
            $"/api/payment-status/student/{SecurityApiFactory.Student}");
        request.Headers.Add("X-Test-User", user.ToString());
        request.Headers.Add("X-Test-Role", role.ToString());
        return _client.SendAsync(request);
    }

    private Task<HttpResponseMessage> SaveAs(Guid user, int role)
    {
        var request = new HttpRequestMessage(HttpMethod.Put,
            $"/api/payment-status/student/{SecurityApiFactory.Student}")
        {
            Content = JsonContent.Create(new SavePaymentStatusDto
            {
                TermID = _term,
                PaymentForm = PaymentForms.Cash,
                Plan = PaymentPlans.FullSemester,
                EnrollmentFeePaid = true,
            }),
        };
        request.Headers.Add("X-Test-User", user.ToString());
        request.Headers.Add("X-Test-Role", role.ToString());
        return _client.SendAsync(request);
    }

    [Theory]
    [InlineData(RoleUtils.Accounting)]
    [InlineData(RoleUtils.Registrar)]
    [InlineData(RoleUtils.Admin)]
    [InlineData(RoleUtils.CollegeHead)]
    public async Task TheOfficesThatNeedToKnow_CanRead(int role)
    {
        var response = await ReadAs(UserFor(role), role);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    [Theory]
    [InlineData(RoleUtils.Teacher)]
    [InlineData(RoleUtils.ProgramHead)]
    [InlineData(RoleUtils.Student)]
    public async Task EverybodyElse_CannotRead(int role)
    {
        var response = await ReadAs(UserFor(role), role);
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Theory]
    [InlineData(RoleUtils.Accounting)]
    [InlineData(RoleUtils.Registrar)]
    public async Task AccountingAndTheRegistrar_CanRecord(int role)
    {
        var response = await SaveAs(UserFor(role), role);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    /// <summary>The College Head may look and change nothing.</summary>
    [Theory]
    [InlineData(RoleUtils.CollegeHead)]
    [InlineData(RoleUtils.Teacher)]
    [InlineData(RoleUtils.ProgramHead)]
    [InlineData(RoleUtils.Student)]
    public async Task NobodyElse_CanRecord(int role)
    {
        var response = await SaveAs(UserFor(role), role);
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task SignedOut_IsRefused()
    {
        var response = await _client.GetAsync($"/api/payment-status/student/{SecurityApiFactory.Student}");
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    private static Guid UserFor(int role) => role switch
    {
        RoleUtils.Admin => SecurityApiFactory.Admin,
        RoleUtils.Registrar => SecurityApiFactory.Registrar,
        RoleUtils.CollegeHead => SecurityApiFactory.CollegeHead,
        RoleUtils.ProgramHead => SecurityApiFactory.ProgramHead,
        RoleUtils.Teacher => SecurityApiFactory.Teacher,
        RoleUtils.Accounting => SecurityApiFactory.Accounting,
        _ => SecurityApiFactory.Student,
    };
}
