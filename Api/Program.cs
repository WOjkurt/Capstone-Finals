using System.Threading.RateLimiting;
using Api.Auth;
using Api.Repositories;
using Api.Services;
using FirebaseAdmin;
using Google.Apis.Auth.OAuth2;
using Microsoft.AspNetCore.Diagnostics;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.EntityFrameworkCore;
using Scalar.AspNetCore;
using Microsoft.AspNetCore.Mvc;

// Force .NET network stack to use IPv4 DNS resolution for database connections on macOS
AppContext.SetSwitch("System.Net.DisableIPv6", true);

var builder = WebApplication.CreateBuilder(args);

// DbContext Registration
// The RLS interceptor needs the current request to know who is asking.
builder.Services.AddHttpContextAccessor();
builder.Services.AddSingleton<Api.Data.RlsConnectionInterceptor>();
builder.Services.AddDbContext<AppDbContext>((sp, options) =>
    options.UseNpgsql(builder.Configuration.GetConnectionString("DefaultConnection"))
           .AddInterceptors(sp.GetRequiredService<Api.Data.RlsConnectionInterceptor>()));

// Repository Registrations (16 Repositories - matching project Repository Pattern)
builder.Services.AddScoped<IAcademicProgramRepository, AcademicProgramRepository>();
builder.Services.AddScoped<IAcademicTermRepository, AcademicTermRepository>();
builder.Services.AddScoped<ISubjectRepository, SubjectRepository>();
builder.Services.AddScoped<ISubjectPrerequisiteRepository, SubjectPrerequisiteRepository>();
builder.Services.AddScoped<IUserRepository, UserRepository>();
builder.Services.AddScoped<IUserDetailsRepository, UserDetailsRepository>();
builder.Services.AddScoped<IPositionRepository, PositionRepository>();
builder.Services.AddScoped<IEnrollmentResponseRepository, EnrollmentResponseRepository>();
builder.Services.AddScoped<IEnrollmentApplicationRepository, EnrollmentApplicationRepository>();
builder.Services.AddScoped<IEnrollmentFormRepository, EnrollmentFormRepository>();
builder.Services.AddScoped<IContactRepository, ContactRepository>();
builder.Services.AddScoped<IClassRepository, ClassRepository>();
builder.Services.AddScoped<IClassScheduleRepository, ClassScheduleRepository>();
builder.Services.AddScoped<IStudyLoadRepository, StudyLoadRepository>();
builder.Services.AddScoped<IGradeRepository, GradeRepository>();
builder.Services.AddScoped<IGradeClearanceRepository, GradeClearanceRepository>();

// Service Registrations
builder.Services.AddScoped<IEnrollmentService, EnrollmentService>();
builder.Services.AddScoped<IAcademicProgramService, AcademicProgramService>();
builder.Services.AddScoped<IAcademicTermService, AcademicTermService>();
builder.Services.AddScoped<ISubjectService, SubjectService>();
builder.Services.AddScoped<ICreditedSubjectService, CreditedSubjectService>();
builder.Services.AddScoped<ICreditsImportService, CreditsImportService>();
builder.Services.AddScoped<IEnrollmentFormsImportService, EnrollmentFormsImportService>();
builder.Services.AddScoped<ISchoolEmailsImportService, SchoolEmailsImportService>();
builder.Services.AddScoped<IEnrollmentHoldService, EnrollmentHoldService>();
builder.Services.AddScoped<IPaymentStatusService, PaymentStatusService>();
builder.Services.AddScoped<ITermYearLevelService, TermYearLevelService>();
builder.Services.AddScoped<IDocumentRequestService, DocumentRequestService>();
builder.Services.AddScoped<ICurriculumService, CurriculumService>();
builder.Services.AddScoped<IRecordsImportService, RecordsImportService>();
builder.Services.AddScoped<IReenrollmentService, ReenrollmentService>();
builder.Services.AddScoped<IPublicEnrollmentService, PublicEnrollmentService>();

// Mail only when an account is actually configured. Without it the app runs normally and notices
// are logged as unsent, so a missing app password cannot turn into mail nobody meant to send.
if (!string.IsNullOrWhiteSpace(builder.Configuration["Mail:Host"]) &&
    !string.IsNullOrWhiteSpace(builder.Configuration["Mail:Username"]) &&
    !string.IsNullOrWhiteSpace(builder.Configuration["Mail:Password"]))
{
    builder.Services.AddScoped<Api.Services.Mail.ISchoolMailer, Api.Services.Mail.SmtpSchoolMailer>();
}
else
{
    builder.Services.AddScoped<Api.Services.Mail.ISchoolMailer, Api.Services.Mail.UnconfiguredSchoolMailer>();
}
builder.Services.AddScoped<IReportService, ReportService>();
builder.Services.AddScoped<IStudentRecordService, StudentRecordService>();
builder.Services.AddScoped<IAccreditedSchoolService, AccreditedSchoolService>();
builder.Services.AddScoped<IStudyLoadChangeService, StudyLoadChangeService>();
builder.Services.AddScoped<ISchoolSettingsService, SchoolSettingsService>();
builder.Services.AddScoped<IActivityLogService, ActivityLogService>();
builder.Services.AddScoped<IClassService, ClassService>();
builder.Services.AddScoped<IClassScheduleService, ClassScheduleService>();
builder.Services.AddScoped<IStudyLoadService, StudyLoadService>();
builder.Services.AddScoped<IGradeService, GradeService>();
builder.Services.AddScoped<IGradeClearanceService, GradeClearanceService>();
builder.Services.AddScoped<IStaffService, StaffService>();
builder.Services.AddScoped<IProgramScopingService, ProgramScopingService>();
builder.Services.AddScoped<ICurriculumImportService, CurriculumImportService>();

// Firebase Auth abstraction — allows tests to inject a mock without touching the real SDK
builder.Services.AddSingleton<IFirebaseAuthVerifier, FirebaseAuthVerifier>();

// ─────────────────────────────────────────────────────────────────────────────
// CORS POLICY — reads allowed origins from configuration.
// The deployed server's own origins are in appsettings.json, local dev ones in
// appsettings.Development.json. Add more with Cors__AllowedOrigins__<n>
// environment variables (n starts at 0, and overrides the entry at that index).
//
// Cors:AllowLoopback (default true) additionally allows http://localhost:<port>
// and http://127.0.0.1:<port> on any port. The Flutter web dev server picks a
// random port unless it is given --web-port, so without this a tester running
// the app on their own machine is refused by the browser and every page comes
// up empty with nothing in the UI to say why.
// ─────────────────────────────────────────────────────────────────────────────
var allowedOrigins = builder.Configuration
    .GetSection("Cors:AllowedOrigins").Get<string[]>() ?? Array.Empty<string>();
var allowLoopbackOrigins = builder.Configuration.GetValue("Cors:AllowLoopback", true);

// localhost and 127.0.0.1 reach only the tester's own machine, so any port is safe here.
static bool IsLoopbackOrigin(string origin) =>
    Uri.TryCreate(origin, UriKind.Absolute, out var uri)
    && (uri.Scheme == Uri.UriSchemeHttp || uri.Scheme == Uri.UriSchemeHttps)
    && (uri.IsLoopback || string.Equals(uri.Host, "localhost", StringComparison.OrdinalIgnoreCase));

builder.Services.AddCors(options =>
{
    options.AddPolicy("Frontend", policy =>
        policy.SetIsOriginAllowed(origin =>
                  allowedOrigins.Contains(origin, StringComparer.OrdinalIgnoreCase)
                  || (allowLoopbackOrigins && IsLoopbackOrigin(origin)))
              .AllowAnyHeader()
              .AllowAnyMethod());
});

// Firebase Admin Setup
var firebaseProjectId = builder.Configuration["Firebase:ProjectId"];
var serviceAccountConfigPath = Environment.GetEnvironmentVariable("FIREBASE_KEY_PATH")
    ?? builder.Configuration["Firebase:ServiceAccountKeyPath"]
    ?? "dbtc-firebase-service-account.json";
var serviceAccountPath = Path.IsPathRooted(serviceAccountConfigPath)
    ? serviceAccountConfigPath
    : Path.Combine(Directory.GetCurrentDirectory(), serviceAccountConfigPath);

if (!string.IsNullOrEmpty(firebaseProjectId) && FirebaseApp.DefaultInstance == null)
{
    if (File.Exists(serviceAccountPath))
    {
        FirebaseApp.Create(new AppOptions
        {
            ProjectId = firebaseProjectId,
            Credential = CredentialFactory.FromFile<ServiceAccountCredential>(serviceAccountPath).ToGoogleCredential()
        });

        Environment.SetEnvironmentVariable("GOOGLE_APPLICATION_CREDENTIALS", serviceAccountPath);
    }
    else
    {
        // Log via the host's built logger so it flows into structured logging (Render log drain etc.)
        var startupLogger = LoggerFactory.Create(b => b.AddConsole()).CreateLogger("Startup");
        startupLogger.LogCritical("[FIREBASE WARNING] Service account key file not found at: {ServiceAccountPath}. Firebase Admin SDK not initialized.", serviceAccountPath);
    }
}



// Rate limits count per signed-in person, and per address for everyone else. Students on campus Wi-Fi
// share one address, so counting by address alone would make them use up each other's limit.
static string RateLimitKey(HttpContext context) =>
    context.Items.TryGetValue("user_id", out var id) && id is Guid userId
        ? $"user:{userId}"
        : $"ip:{context.Connection.RemoteIpAddress?.ToString() ?? "unknown_ip"}";

builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.OnRejected = async (context, cancellationToken) =>
    {
        context.HttpContext.Response.StatusCode = StatusCodes.Status429TooManyRequests;
        context.HttpContext.Response.ContentType = "application/json";

        if (context.Lease.TryGetMetadata(MetadataName.RetryAfter, out var retryAfter))
        {
            var seconds = (int)Math.Ceiling(retryAfter.TotalSeconds);
            context.HttpContext.Response.Headers.RetryAfter = seconds > 0 ? seconds.ToString() : "60";
        }
        else
        {
            context.HttpContext.Response.Headers.RetryAfter = "60";
        }

        await context.HttpContext.Response.WriteAsJsonAsync(new
        {
            message = "Too many requests. Try again later."
        }, cancellationToken);
    };

    // Global limiter: 100 requests/minute (configurable)
    options.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(httpContext =>
    {
        var config = httpContext.RequestServices.GetRequiredService<IConfiguration>();
        var limit = config.GetValue("RateLimiting:GlobalPermitLimit", 100);
        return RateLimitPartition.GetFixedWindowLimiter(RateLimitKey(httpContext), _ => new FixedWindowRateLimiterOptions
        {
            PermitLimit = limit,
            Window = TimeSpan.FromMinutes(1),
            QueueLimit = 0
        });
    });

    // Policy "webhook": 60 requests/minute per IP (POST /api/EnrollmentResponses) (configurable)
    options.AddPolicy("webhook", httpContext =>
    {
        var config = httpContext.RequestServices.GetRequiredService<IConfiguration>();
        var limit = config.GetValue("RateLimiting:WebhookPermitLimit", 60);
        return RateLimitPartition.GetFixedWindowLimiter(RateLimitKey(httpContext), _ => new FixedWindowRateLimiterOptions
        {
            PermitLimit = limit,
            Window = TimeSpan.FromMinutes(1),
            QueueLimit = 0
        });
    });

    // Policy "reenroll": a student sending their enrollment, 5 per minute (configurable).
    options.AddPolicy("reenroll", httpContext =>
    {
        var config = httpContext.RequestServices.GetRequiredService<IConfiguration>();
        var limit = config.GetValue("RateLimiting:ReenrollPermitLimit", 5);
        return RateLimitPartition.GetFixedWindowLimiter(RateLimitKey(httpContext), _ => new FixedWindowRateLimiterOptions
        {
            PermitLimit = limit,
            Window = TimeSpan.FromMinutes(1),
            QueueLimit = 0
        });
    });

    // Policy "enroll-public": sending an application from the public page, with no account behind the
    // request. Tighter than the webhook's 60, because nothing else identifies the caller. Not as tight
    // as one applicant needs: a computer room, a campus Wi-Fi and a phone network's customers all
    // reach the server from one address.
    options.AddPolicy("enroll-public", httpContext =>
    {
        var config = httpContext.RequestServices.GetRequiredService<IConfiguration>();
        var limit = config.GetValue("RateLimiting:PublicEnrollPermitLimit", 20);
        return RateLimitPartition.GetFixedWindowLimiter(RateLimitKey(httpContext), _ => new FixedWindowRateLimiterOptions
        {
            PermitLimit = limit,
            Window = TimeSpan.FromMinutes(1),
            QueueLimit = 0
        });
    });

    // Policy "enroll-public-status": opening that page. Counted apart from sending, so people who only
    // look at the page do not use up the applications of the others at their address.
    options.AddPolicy("enroll-public-status", httpContext =>
    {
        var config = httpContext.RequestServices.GetRequiredService<IConfiguration>();
        var limit = config.GetValue("RateLimiting:PublicEnrollStatusPermitLimit", 60);
        return RateLimitPartition.GetFixedWindowLimiter(RateLimitKey(httpContext), _ => new FixedWindowRateLimiterOptions
        {
            PermitLimit = limit,
            Window = TimeSpan.FromMinutes(1),
            QueueLimit = 0
        });
    });

    // Policy "search": 30 requests/minute (configurable).
    options.AddPolicy("search", httpContext =>
    {
        var config = httpContext.RequestServices.GetRequiredService<IConfiguration>();
        var limit = config.GetValue("RateLimiting:SearchPermitLimit", 30);
        return RateLimitPartition.GetFixedWindowLimiter(RateLimitKey(httpContext), _ => new FixedWindowRateLimiterOptions
        {
            PermitLimit = limit,
            Window = TimeSpan.FromMinutes(1),
            QueueLimit = 0
        });
    });
});

builder.Services.AddSingleton<SecurityEventLog>();

// Largest request accepted. The curriculum upload sets its own higher limit.
builder.WebHost.ConfigureKestrel(options => options.Limits.MaxRequestBodySize = 2_000_000);

builder.Services.AddControllers(options => options.Filters.Add<RequireSignedInFilter>(AuthFilterOrder.SignedIn))
    .ConfigureApiBehaviorOptions(options =>
    {
        options.InvalidModelStateResponseFactory = context =>
        {
            return new BadRequestObjectResult(new { message = Api.Common.ValidationMessage.First(context.ModelState) });
        };
    });
builder.Services.AddOpenApi();
if (!builder.Environment.IsDevelopment())
{
    builder.Services.AddHsts(options =>
    {
        options.MaxAge = TimeSpan.FromDays(180);
        options.IncludeSubDomains = false;
        options.Preload = false;
    });
}

var app = builder.Build();

var webhookSecret = app.Configuration["Webhook:GoogleFormsSecret"];
if (string.IsNullOrEmpty(webhookSecret))
{
    app.Logger.LogCritical("Webhook GoogleFormsSecret is empty or not configured. All webhook requests will be rejected.");
}

// Bind to 0.0.0.0 only when a host assigns a port through PORT (Render does).
// Under IIS the site binding decides the port and app.Urls is read-only, so
// clearing it would throw; everywhere else the usual ASP.NET Core defaults apply.
var port = Environment.GetEnvironmentVariable("PORT");
if (!app.Urls.IsReadOnly && !string.IsNullOrEmpty(port))
{
    app.Urls.Clear();
    app.Urls.Add($"http://0.0.0.0:{port}");
}

// 0. Security Headers (must appear on all responses including 401, 403, and 500)
app.UseMiddleware<Api.Middleware.SecurityHeadersMiddleware>();

// 1. Exception Handler
if (app.Environment.IsDevelopment())
{
    app.UseDeveloperExceptionPage();
    app.MapOpenApi();
    app.MapScalarApiReference();
}
else
{
    app.UseExceptionHandler(errorApp =>
    {
        errorApp.Run(async context =>
        {
            context.Response.StatusCode = StatusCodes.Status500InternalServerError;
            context.Response.ContentType = "application/json";

            var exceptionFeature = context.Features.Get<IExceptionHandlerPathFeature>();
            if (exceptionFeature?.Error != null)
            {
                var logger = context.RequestServices
                    .GetRequiredService<ILoggerFactory>()
                    .CreateLogger("GlobalExceptionHandler");
                logger.LogError(
                    exceptionFeature.Error,
                    "Unhandled exception occurred processing request to {Path}",
                    exceptionFeature.Path ?? context.Request.Path.Value);
            }

            await context.Response.WriteAsJsonAsync(new { message = "An unexpected error occurred." });
        });
    });
}

// 2. Forwarded Headers (MUST be before HSTS and RateLimiter so the real client IP and HTTPS scheme are used behind Caddy)
// Only Caddy is believed, and it runs on this same machine. Anyone else could write any address into
// X-Forwarded-For and get a fresh rate limit with every request. If Caddy ever moves to another
// machine, its address must be added here, or every visitor will share one limit.
var forwardedHeadersOptions = new ForwardedHeadersOptions
{
    ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto
};
forwardedHeadersOptions.KnownIPNetworks.Clear();
forwardedHeadersOptions.KnownProxies.Clear();
forwardedHeadersOptions.KnownProxies.Add(System.Net.IPAddress.Loopback);
forwardedHeadersOptions.KnownProxies.Add(System.Net.IPAddress.IPv6Loopback);
app.UseForwardedHeaders(forwardedHeadersOptions);

// 3. HSTS (must come AFTER UseForwardedHeaders so X-Forwarded-Proto: https is recognized behind Caddy)
if (!app.Environment.IsDevelopment())
{
    app.UseHsts();
}

// 4. HTTPS Redirection — disabled: the school server is served over plain HTTP
// on an IP address with no certificate, so there is no HTTPS port to redirect to.
// Re-enable this as soon as the server has a certificate.
// app.UseHttpsRedirection();

// 4. Routing
app.UseRouting();

// 5. CORS (before rate limiter so preflight OPTIONS passes without consuming quota)
app.UseCors("Frontend");

// 6. Flood guard (before sign-in, so fake tokens are counted too)
app.UseMiddleware<Api.Middleware.IpFloodGuardMiddleware>();

// 7. Auth Middleware
app.UseMiddleware<FirebaseAuthMiddleware>();

// 8. Records refused requests
app.UseMiddleware<Api.Middleware.DeniedRequestLogMiddleware>();

// 9. Rate Limiter (after sign-in, so it can count per person)
app.UseRateLimiter();

// 10. Authorization
app.UseAuthorization();

// 11. Controllers
app.MapControllers();

app.Run();

public partial class Program { }
