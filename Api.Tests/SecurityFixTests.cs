using System.Net;
using System.Net.Http.Json;
using System.Text;
using Api.Auth;
using Api.Domain.IdentityAccess;
using Api.DTOs.Admin;
using Api.Repositories;
using Api.Services;
using FirebaseAdmin;
using FirebaseAdmin.Auth;
using Google.Apis.Auth.OAuth2;
using Google.Apis.Http;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.TestHost;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Moq;
using Xunit;

namespace Api.Tests;

/// <summary>SEC-030: only the proxy on this machine may say who the caller is.</summary>
public class ForwardedHeaderTrustTests
{
    private sealed class ConnectingFrom(IPAddress address) : IStartupFilter
    {
        public Action<IApplicationBuilder> Configure(Action<IApplicationBuilder> next) => app =>
        {
            app.Use((context, following) =>
            {
                context.Connection.RemoteIpAddress = address;
                return following();
            });
            next(app);
        };
    }

    /// <summary>Ten submissions, each claiming a different address, as a script would send them.</summary>
    private static async Task<List<HttpStatusCode>> TenSubmissions(string connectingFrom, Func<int, string> forwardedFor)
    {
        using var root = new SecurityApiFactory();
        root.Settings["RateLimiting:PublicEnrollPermitLimit"] = "5";
        using var factory = root.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
            s.AddTransient<IStartupFilter>(_ => new ConnectingFrom(IPAddress.Parse(connectingFrom)))));
        var client = factory.CreateClient();

        var answers = new List<HttpStatusCode>();
        for (var i = 0; i < 10; i++)
        {
            var request = new HttpRequestMessage(HttpMethod.Post, "api/public/enrollment")
            {
                Content = JsonContent.Create(new { emailAddress = "a@b.com" })
            };
            request.Headers.Add("X-Forwarded-For", forwardedFor(i));
            answers.Add((await client.SendAsync(request)).StatusCode);
        }
        return answers;
    }

    [Fact]
    public async Task AStranger_CannotGetAFreshLimit_ByInventingAddresses()
    {
        var answers = await TenSubmissions("203.0.113.9", i => $"198.51.100.{i + 1}");

        Assert.All(answers.Take(5), a => Assert.NotEqual(HttpStatusCode.TooManyRequests, a));
        Assert.All(answers.Skip(5), a => Assert.Equal(HttpStatusCode.TooManyRequests, a));
    }

    [Theory]
    [InlineData("127.0.0.1")]
    [InlineData("::1")]
    public async Task BehindTheProxy_EachVisitorHasTheirOwnLimit(string proxy)
    {
        var different = await TenSubmissions(proxy, i => $"198.51.100.{i + 1}");
        Assert.DoesNotContain(HttpStatusCode.TooManyRequests, different);

        var same = await TenSubmissions(proxy, _ => "198.51.100.1");
        Assert.All(same.Skip(5), a => Assert.Equal(HttpStatusCode.TooManyRequests, a));
    }

    /// <summary>The proxy adds the real address last, so one the visitor wrote in front of it is ignored.</summary>
    [Fact]
    public async Task BehindTheProxy_OnlyTheAddressTheProxyAdded_Counts()
    {
        var answers = await TenSubmissions("127.0.0.1", i => $"192.0.2.{i + 1}, 198.51.100.1");

        Assert.All(answers.Skip(5), a => Assert.Equal(HttpStatusCode.TooManyRequests, a));
    }
}

/// <summary>Creating staff, and SEC-005: what went wrong inside goes to the log, and the Admin reads a plain sentence.</summary>
public sealed class StaffCreationTests : IDisposable
{
    private readonly FakeFirebase _firebase = new();
    private readonly FirebaseApp _app;
    private readonly Mock<IUserRepository> _users = new();
    private readonly ListLogger _log = new();

    public StaffCreationTests()
    {
        // A named app, never the default one: that is shared by every test in the process.
        _app = FirebaseApp.Create(new AppOptions
        {
            Credential = GoogleCredential.FromAccessToken("test"),
            ProjectId = "test",
            HttpClientFactory = _firebase
        }, Guid.NewGuid().ToString());
    }

    public void Dispose() => _app.Delete();

    private async Task<string> CreateAndReadError()
    {
        await using var context = new TestAppDbContext(new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(Guid.NewGuid().ToString()).Options);
        var service = new TestStaffService(FirebaseAuth.GetAuth(_app), context, _users.Object, _log);

        var error = await Assert.ThrowsAsync<InvalidOperationException>(() => service.CreateStaffAsync(new CreateStaffDto
        {
            Email = "new.teacher@dbtc-cebu.edu.ph", Firstname = "New", Lastname = "Teacher", Role = RoleUtils.Teacher
        }, Guid.NewGuid()));
        Assert.Null(error.InnerException);
        return error.Message;
    }

    [Theory]
    [InlineData("INVALID_EMAIL", "The sign-in account could not be created. Check the email address and try again.")]
    [InlineData("CONFIGURATION_NOT_FOUND", "The sign-in account could not be created. Check the email address and try again.")]
    [InlineData("EMAIL_EXISTS", "This email address already has a sign-in account. Use a different email.")]
    public async Task WhenFirebaseRefuses_TheReasonIsLogged_AndNotShown(string code, string shown)
    {
        _firebase.CreateError = code;

        Assert.Equal(shown, await CreateAndReadError());
        Assert.Contains(_log.Errors, e => e is FirebaseAuthException && e.Message.Contains(code));
    }

    [Fact]
    public async Task WhenTheDatabaseRefuses_TheReasonIsLogged_AndNotShown_AndTheSignInIsRemoved()
    {
        var reason = new DbUpdateException("23505: duplicate key violates \"IX_Users_Email\"");
        _users.Setup(r => r.AddAsync(It.IsAny<User>())).ThrowsAsync(reason);

        Assert.Equal("The staff record could not be saved. Check the details and try again.", await CreateAndReadError());
        Assert.Contains(reason, _log.Errors);
        Assert.Contains(_firebase.Calls, c => c.EndsWith("accounts:delete"));
    }

    private static CreateStaffDto NewStaff(int role) => new()
    {
        Email = "new.admin@dbtc-cebu.edu.ph", Firstname = "New", Lastname = "Admin", Role = role, ProgramID = 1
    };

    [Fact]
    public async Task AnAdmin_CanBeCreated_AndBelongsToNoProgram()
    {
        await using var context = new TestAppDbContext(new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(Guid.NewGuid().ToString()).Options);
        var service = new TestStaffService(FirebaseAuth.GetAuth(_app), context, new UserRepository(context), _log,
            new UserDetailsRepository(context));

        var created = await service.CreateStaffAsync(NewStaff(RoleUtils.Admin), Guid.NewGuid());

        Assert.Equal(RoleUtils.Admin, created.Role);
        Assert.Equal(RoleUtils.Admin, (await context.Users.SingleAsync()).Role);
        Assert.Null((await context.UserDetails.SingleAsync()).ProgramID);
    }

    [Theory]
    [InlineData(RoleUtils.Student)]
    [InlineData(99)]
    public async Task OtherRoles_AreStillRefused_BeforeASignInIsMade(int role)
    {
        await using var context = new TestAppDbContext(new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(Guid.NewGuid().ToString()).Options);
        var service = new TestStaffService(FirebaseAuth.GetAuth(_app), context, _users.Object, _log);

        await Assert.ThrowsAsync<InvalidOperationException>(() => service.CreateStaffAsync(NewStaff(role), Guid.NewGuid()));
        Assert.Empty(_firebase.Calls);
    }

    private sealed class TestStaffService(FirebaseAuth signIns, AppDbContext context, IUserRepository users,
        ILogger<StaffService> log, IUserDetailsRepository? details = null)
        : StaffService(context, users, details ?? Mock.Of<IUserDetailsRepository>(), Mock.Of<IPositionRepository>(),
            Mock.Of<IAcademicProgramRepository>(), new ConfigurationBuilder().Build(), log)
    {
        protected override FirebaseAuth SignIns => signIns;
    }

    private sealed class ListLogger : ILogger<StaffService>
    {
        public List<Exception> Errors { get; } = new();
        public IDisposable? BeginScope<TState>(TState state) where TState : notnull => null;
        public bool IsEnabled(LogLevel logLevel) => true;
        public void Log<TState>(LogLevel level, EventId id, TState state, Exception? ex, Func<TState, Exception?, string> format)
        {
            if (level == LogLevel.Error && ex != null) Errors.Add(ex);
        }
    }

    /// <summary>Answers the way Firebase's own server does, without reaching it.</summary>
    private sealed class FakeFirebase : Google.Apis.Http.HttpClientFactory
    {
        public string? CreateError { get; set; }
        public List<string> Calls { get; } = new();
        protected override HttpMessageHandler CreateHandler(CreateHttpClientArgs args) => new Handler(this);

        private sealed class Handler(FakeFirebase owner) : HttpMessageHandler
        {
            protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
            {
                var path = request.RequestUri!.AbsolutePath;
                owner.Calls.Add(path);
                var refused = path.EndsWith("/accounts") && owner.CreateError != null;
                var json = refused
                    ? "{\"error\":{\"code\":400,\"message\":\"" + owner.CreateError + "\"}}"
                    : path.EndsWith(":lookup")
                        ? """{"users":[{"localId":"uid1","email":"new.teacher@dbtc-cebu.edu.ph"}]}"""
                        : """{"localId":"uid1"}""";
                return Task.FromResult(new HttpResponseMessage(refused ? HttpStatusCode.BadRequest : HttpStatusCode.OK)
                {
                    Content = new StringContent(json, Encoding.UTF8, "application/json")
                });
            }
        }
    }
}
