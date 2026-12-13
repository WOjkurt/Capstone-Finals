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

    [Fact]
    public async Task OnlyAccounting_CanRecord()
    {
        var response = await SaveAs(UserFor(RoleUtils.Accounting), RoleUtils.Accounting);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    /// <summary>
    /// Everyone else reads and changes nothing -- the Registrar and the Admin included.
    ///
    /// The Registrar used to be able to record as a fallback for when Accounting was out. That
    /// is gone on purpose: the office that collects the money is the one that says what was
    /// settled. The cost is real and is the point -- with no active Accounting account, nobody
    /// can record a payment, and no Admin can step in.
    /// </summary>
    [Theory]
    [InlineData(RoleUtils.Registrar)]
    [InlineData(RoleUtils.Admin)]
    [InlineData(RoleUtils.CollegeHead)]
    [InlineData(RoleUtils.Teacher)]
    [InlineData(RoleUtils.ProgramHead)]
    [InlineData(RoleUtils.Student)]
    public async Task NobodyElse_CanRecord(int role)
    {
        var response = await SaveAs(UserFor(role), role);
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    /// <summary>Reading is unchanged: the Registrar still sees everything Accounting entered.</summary>
    [Fact]
    public async Task TheRegistrar_StillReadsWhatAccountingEntered()
    {
        var response = await ReadAs(UserFor(RoleUtils.Registrar), RoleUtils.Registrar);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    /// <summary>
    /// The "New enrollees" list is read by the same offices as everything else here, and no one
    /// else: which new students have not paid the fee is none of a teacher's business either.
    /// </summary>
    [Theory]
    [InlineData(RoleUtils.Accounting, HttpStatusCode.OK)]
    [InlineData(RoleUtils.Registrar, HttpStatusCode.OK)]
    [InlineData(RoleUtils.Admin, HttpStatusCode.OK)]
    [InlineData(RoleUtils.CollegeHead, HttpStatusCode.OK)]
    [InlineData(RoleUtils.Teacher, HttpStatusCode.Forbidden)]
    [InlineData(RoleUtils.ProgramHead, HttpStatusCode.Forbidden)]
    [InlineData(RoleUtils.Student, HttpStatusCode.Forbidden)]
    public async Task TheEnrolleesList_IsForTheSameOffices(int role, HttpStatusCode expected)
    {
        var request = new HttpRequestMessage(HttpMethod.Get, $"/api/payment-status/term/{_term}/enrollees");
        request.Headers.Add("X-Test-User", UserFor(role).ToString());
        request.Headers.Add("X-Test-Role", role.ToString());

        var response = await _client.SendAsync(request);

        Assert.Equal(expected, response.StatusCode);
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
