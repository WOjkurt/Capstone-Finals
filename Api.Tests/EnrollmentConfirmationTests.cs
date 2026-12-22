using Api.Domain.Enrollment;
using Api.Repositories;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Api.Tests;

/// <summary>
/// Confirming a term's enrollment, and withdrawing it again. These are the Registrar's last two
/// steps and they are about a TERM, not about whether the student exists: Active means there is
/// an account, Confirmed means this term is enrolled, and the office needs both facts separately.
/// </summary>
public class EnrollmentConfirmationTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly EnrollmentService _service;
    private readonly FakeMailer _mailer = new();
    private readonly FakeActivityLog _log = new();
    private readonly Guid _registrar = Guid.NewGuid();
    private readonly Guid _term = Guid.NewGuid();
    private const int Program = 1;

    public EnrollmentConfirmationTests()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase("Confirm_" + Guid.NewGuid()).Options;
        _context = new TestAppDbContext(options);

        var config = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["Auth:AllowedEmailDomain"] = "@dbtc-cebu.edu.ph" })
            .Build();

        _service = new EnrollmentService(
            _context,
            new EnrollmentResponseRepository(_context),
            new EnrollmentApplicationRepository(_context),
            new EnrollmentFormRepository(_context),
            new ContactRepository(_context),
            new UserDetailsRepository(_context),
            new UserRepository(_context),
            NullLogger<EnrollmentService>.Instance,
            config,
            _mailer,
            _log.Service);
    }

    public void Dispose() => _context.Dispose();

    /// <summary>
    /// An application in <paramref name="status"/>. An Active one belongs to a student, and by
    /// default Accounting has ticked their enrollment fee for the term and their study load is
    /// finalized, as Confirm requires.
    /// </summary>
    private async Task<Guid> ApplicationAsync(int status, bool feePaid = true, bool subjects = true)
    {
        if (!await _context.AcademicTerms.AnyAsync(t => t.TermID == _term))
        {
            _context.AcademicPrograms.Add(new AcademicProgram
            {
                ProgramID = Program, ProgramCode = "BSIT", ProgramName = "BS Information Technology"
            });
            _context.AcademicTerms.Add(new AcademicTerm { TermID = _term, SchoolYear = "2026-2027", Semester = 2 });
            await _context.SaveChangesAsync();
        }

        var responseId = Guid.NewGuid();
        var applicationId = Guid.NewGuid();
        var student = Guid.NewGuid();
        _context.EnrollmentResponses.Add(new EnrollmentResponse
        {
            ResponseID = responseId, EmailAddress = "ana@example.com", IsProcessed = true, Timestamp = DateTime.UtcNow
        });
        _context.EnrollmentApplications.Add(new EnrollmentApplication
        {
            ApplicationID = applicationId,
            ResponseID = responseId,
            ProgramID = Program,
            TermID = _term,
            Status = status,
            StudentUserID = status == EnrollmentApplicationStatus.Active ? student : null,
        });
        if (status == EnrollmentApplicationStatus.Active && feePaid)
        {
            _context.PaymentStatuses.Add(new PaymentStatus
            {
                PaymentStatusID = Guid.NewGuid(), UserID = student, TermID = _term, EnrollmentFeePaid = true,
                RecordedByUserID = Guid.NewGuid(), RecordedAt = DateTime.UtcNow,
            });
        }
        _context.EnrollmentForms.Add(new EnrollmentForm
        {
            EnrollmentID = Guid.NewGuid(), ApplicationID = applicationId,
            FirstName = "Ana", MiddleName = "Santos", LastName = "Cruz", Suffix = "",
            DateOfBirth = new DateOnly(2005, 3, 14), PlaceOfBirth = "Cebu City", Sex = "Female",
            CivilStatus = "Single", Nationality = "Filipino", MobileNumber = "09171234567",
            Barangay = "Pardo", CityMunicipality = "Cebu City", Province = "Cebu", ZipCode = "6000",
            LastSchoolAttended = "Abellana NHS", SchoolAddress = "Cebu City",
            YearGraduated = new DateOnly(2024, 3, 1), PreviousCollege = "", PreviousCourse = "",
            AcademicYear = "2026-2027", YearLevel = 3,
        });
        await _context.SaveChangesAsync();
        if (status == EnrollmentApplicationStatus.Active && subjects) await AddLoadAsync(student, StudyLoadStatus.Enrolled, _term);
        return applicationId;
    }

    private async Task AddLoadAsync(Guid student, int status, Guid term)
    {
        var subject = new Subject { SubjectID = Guid.NewGuid(), SubjectCode = "IT 301", SubjectTitle = "IT 301", LecUnits = 3, ProgramID = Program };
        var cls = new Class { ClassID = Guid.NewGuid(), SubjectID = subject.SubjectID, TermID = term, ClassName = "BSIT 3A" };
        _context.AddRange(subject, cls, new StudyLoad { StudyLoadID = Guid.NewGuid(), UserID = student, ClassID = cls.ClassID, LoadStatus = status });
        await _context.SaveChangesAsync();
    }

    private Task<EnrollmentApplication> RowAsync(Guid id) =>
        _context.EnrollmentApplications.AsNoTracking().FirstAsync(a => a.ApplicationID == id);

    // ── Confirming ────────────────────────────────────────────────────────────

    [Fact]
    public async Task ConfirmingRecordsWhoAndWhen()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active);

        var before = DateTime.UtcNow;
        var dto = await _service.ConfirmEnrollmentAsync(id, _registrar);

        Assert.Equal(EnrollmentApplicationStatus.Confirmed, dto.Status);
        Assert.Equal(_registrar, dto.ConfirmedByUserID);
        Assert.NotNull(dto.ConfirmedAt);
        Assert.InRange(dto.ConfirmedAt!.Value, before.AddSeconds(-5), DateTime.UtcNow.AddSeconds(5));

        var row = await RowAsync(id);
        Assert.Equal(EnrollmentApplicationStatus.Confirmed, row.Status);
        Assert.NotNull(row.ConfirmedAt);
    }

    [Fact]
    public async Task ConfirmedIsNotTheSameFactAsActive()
    {
        // Active says an account exists. It must not be read as "enrolled for this term".
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active);
        var row = await RowAsync(id);
        Assert.Null(row.ConfirmedAt);

        await _service.ConfirmEnrollmentAsync(id, _registrar);
        Assert.NotNull((await RowAsync(id)).ConfirmedAt);
    }

    [Theory]
    [InlineData(EnrollmentApplicationStatus.Pending)]
    [InlineData(EnrollmentApplicationStatus.Approved)]
    public async Task AStudentWhoDoesNotExistYetCannotBeConfirmed(int status)
    {
        var id = await ApplicationAsync(status);

        var ex = await Assert.ThrowsAsync<InvalidOperationException>(
            () => _service.ConfirmEnrollmentAsync(id, _registrar));
        Assert.Contains("create the login first", ex.Message);
        Assert.Equal(status, (await RowAsync(id)).Status);
    }

    [Fact]
    public async Task ConfirmingTwiceIsRefusedRatherThanMovingTheDate()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active);
        var first = await _service.ConfirmEnrollmentAsync(id, _registrar);

        var ex = await Assert.ThrowsAsync<InvalidOperationException>(
            () => _service.ConfirmEnrollmentAsync(id, Guid.NewGuid()));
        Assert.Contains("already confirmed", ex.Message);

        // The original confirmation is untouched: who confirmed it stays who confirmed it.
        var row = await RowAsync(id);
        Assert.Equal(_registrar, row.ConfirmedByUserID);
        Assert.Equal(first.ConfirmedAt, row.ConfirmedAt);
    }

    [Fact]
    public async Task AnUnpaidBalanceDoesNotBlockConfirming()
    {
        // Holds in this system inform rather than block: Accounting's record can lag a payment
        // made at the counter minutes ago, and the Registrar is the one who can see both.
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active);
        var row = await _context.EnrollmentApplications.FirstAsync(a => a.ApplicationID == id);
        var studentId = row.StudentUserID!.Value;
        _context.EnrollmentHolds.Add(new EnrollmentHold
        {
            HoldID = Guid.NewGuid(), UserID = studentId, Reason = EnrollmentHoldReasons.UnpaidBalance,
            AddedByUserID = _registrar, AddedAt = DateTime.UtcNow,
        });
        await _context.SaveChangesAsync();

        var dto = await _service.ConfirmEnrollmentAsync(id, _registrar);
        Assert.Equal(EnrollmentApplicationStatus.Confirmed, dto.Status);
    }

    // ── Subjects (defense, 2026-12-12) ──────────────────────────────────────

    [Fact]
    public async Task ConfirmingIsRefused_UntilASubjectIsFinalizedForThisTerm()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active, subjects: false);
        var student = (await RowAsync(id)).StudentUserID!.Value;

        async Task RefusedAsync()
        {
            var ex = await Assert.ThrowsAsync<InvalidOperationException>(() => _service.ConfirmEnrollmentAsync(id, _registrar));
            Assert.Contains("no finalized subjects", ex.Message);
            Assert.Equal(EnrollmentApplicationStatus.Active, (await RowAsync(id)).Status);
            Assert.Empty(_mailer.Messages);
        }

        await RefusedAsync();

        // None of these is an enrolled subject this term.
        var otherTerm = new AcademicTerm { TermID = Guid.NewGuid(), SchoolYear = "2025-2026", Semester = 1 };
        _context.AcademicTerms.Add(otherTerm);
        await AddLoadAsync(student, StudyLoadStatus.Pending, _term);
        await AddLoadAsync(student, StudyLoadStatus.Dropped, _term);
        await AddLoadAsync(student, StudyLoadStatus.Enrolled, otherTerm.TermID);
        await AddLoadAsync(Guid.NewGuid(), StudyLoadStatus.Enrolled, _term);
        await RefusedAsync();

        await AddLoadAsync(student, StudyLoadStatus.Enrolled, _term);
        Assert.Equal(EnrollmentApplicationStatus.Confirmed, (await _service.ConfirmEnrollmentAsync(id, _registrar)).Status);
    }

    // ── Accounting's enrollment fee (Kurt, 2026-12-11) ──────────────────────

    [Fact]
    public async Task ConfirmingIsRefused_UntilAccountingTicksTheEnrollmentFee()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active, feePaid: false);

        var ex = await Assert.ThrowsAsync<InvalidOperationException>(() => _service.ConfirmEnrollmentAsync(id, _registrar));
        Assert.Contains("enrollment fee", ex.Message);
        Assert.Equal(EnrollmentApplicationStatus.Active, (await RowAsync(id)).Status);

        var row = await RowAsync(id);
        _context.PaymentStatuses.Add(new PaymentStatus
        {
            PaymentStatusID = Guid.NewGuid(), UserID = row.StudentUserID!.Value, TermID = _term, EnrollmentFeePaid = true,
            RecordedByUserID = Guid.NewGuid(), RecordedAt = DateTime.UtcNow,
        });
        await _context.SaveChangesAsync();

        Assert.Equal(EnrollmentApplicationStatus.Confirmed, (await _service.ConfirmEnrollmentAsync(id, _registrar)).Status);
    }

    [Fact]
    public async Task WithoutTheFee_AWrittenReasonConfirms_AndTheFeeStillReadsNotPaid()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active, feePaid: false);

        await Assert.ThrowsAsync<InvalidOperationException>(() => _service.ConfirmEnrollmentAsync(id, _registrar, "   "));
        await Assert.ThrowsAsync<InvalidOperationException>(() => _service.ConfirmEnrollmentAsync(id, _registrar, new string('x', 501)));
        Assert.Equal(EnrollmentApplicationStatus.Active, (await RowAsync(id)).Status);

        var dto = await _service.ConfirmEnrollmentAsync(id, _registrar, "Full scholar");
        Assert.Equal(EnrollmentApplicationStatus.Confirmed, dto.Status);
        Assert.False(dto.EnrollmentFeePaid);
    }

    // ── The same rule at Approve, which is what opens the login (Kurt, 2026-12-15) ──

    [Fact]
    public async Task ApprovingIsRefused_WithoutTheFeeOrAReason()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Pending);

        var ex = await Assert.ThrowsAsync<InvalidOperationException>(() => _service.ApproveApplicationAsync(id, _registrar));
        Assert.Contains("enrollment fee", ex.Message);
        Assert.Equal(EnrollmentApplicationStatus.Pending, (await RowAsync(id)).Status);
        Assert.Empty(_mailer.Messages);
    }

    [Fact]
    public async Task AnApplicantsFee_LetsThemBeApproved_AndFollowsThemToTheirAccount()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Pending);
        var clerk = Guid.NewGuid();
        await new PaymentStatusService(_context).SaveApplicationFeeAsync(id, true, clerk);
        Assert.True((await _service.GetApplicationsAsync()).Single().EnrollmentFeePaid);

        await _service.ApproveApplicationAsync(id, _registrar);
        Assert.Null((await RowAsync(id)).UnpaidFeeReason);

        var user = new Api.Domain.IdentityAccess.User
        {
            UserID = Guid.NewGuid(), Email = "ana.cruz@dbtc-cebu.edu.ph", FirebaseUID = "fb-ana", Role = 5, IsActive = true
        };
        _context.Users.Add(user);
        await _context.SaveChangesAsync();
        await _service.LinkAccountAsync(id, user.Email, _registrar);

        var status = Assert.Single(_context.PaymentStatuses.AsNoTracking());
        Assert.Equal((user.UserID, _term, true, clerk),
            (status.UserID, status.TermID, status.EnrollmentFeePaid, status.RecordedByUserID));
        await AddLoadAsync(user.UserID, StudyLoadStatus.Enrolled, _term);
        Assert.Equal(EnrollmentApplicationStatus.Confirmed, (await _service.ConfirmEnrollmentAsync(id, _registrar)).Status);
    }

    [Fact]
    public async Task AReasonGivenAtApproval_IsNotAskedForAgainAtConfirm()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Pending);
        await _service.ApproveApplicationAsync(id, _registrar, unpaidFeeReason: " Full scholar ");

        var row = await _context.EnrollmentApplications.FirstAsync(a => a.ApplicationID == id);
        Assert.Equal("Full scholar", row.UnpaidFeeReason);
        row.Status = EnrollmentApplicationStatus.Active;
        row.StudentUserID = Guid.NewGuid();
        await _context.SaveChangesAsync();
        await AddLoadAsync(row.StudentUserID.Value, StudyLoadStatus.Enrolled, _term);

        var dto = await _service.ConfirmEnrollmentAsync(id, _registrar);
        Assert.Equal((EnrollmentApplicationStatus.Confirmed, false, "Full scholar"),
            (dto.Status, dto.EnrollmentFeePaid, dto.UnpaidFeeReason));
    }

    [Fact]
    public async Task TheReasonForEnrollingWithoutTheFee_IsInTheActivityLog()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active, feePaid: false);
        var http = new Microsoft.AspNetCore.Http.DefaultHttpContext
        {
            RequestServices = new ServiceCollection().AddSingleton(_log.Service).BuildServiceProvider()
        };
        http.Items["user_id"] = _registrar;
        var controller = new Api.Controllers.EnrollmentApplicationsController(_service)
        {
            ControllerContext = new Microsoft.AspNetCore.Mvc.ControllerContext { HttpContext = http }
        };

        var result = await controller.ConfirmEnrollment(id,
            new Api.DTOs.Enrollment.ConfirmEnrollmentDto { UnpaidFeeReason = " Full scholar " });

        Assert.IsType<Microsoft.AspNetCore.Mvc.OkObjectResult>(result);
        Assert.Contains(_log.Entries, e => e.Summary.Contains("without the enrollment fee: Full scholar"));
    }

    [Fact]
    public async Task AFeeRecordedButNotTicked_OrForAnotherTerm_DoesNotCount()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active, feePaid: false);
        var student = (await RowAsync(id)).StudentUserID!.Value;
        _context.PaymentStatuses.AddRange(
            new PaymentStatus
            {
                PaymentStatusID = Guid.NewGuid(), UserID = student, TermID = _term, EnrollmentFeePaid = false,
                Plan = PaymentPlans.Installment, RecordedByUserID = Guid.NewGuid(), RecordedAt = DateTime.UtcNow,
            },
            new PaymentStatus
            {
                PaymentStatusID = Guid.NewGuid(), UserID = student, TermID = Guid.NewGuid(), EnrollmentFeePaid = true,
                RecordedByUserID = Guid.NewGuid(), RecordedAt = DateTime.UtcNow,
            });
        await _context.SaveChangesAsync();

        await Assert.ThrowsAsync<InvalidOperationException>(() => _service.ConfirmEnrollmentAsync(id, _registrar));
    }

    [Fact]
    public async Task TheListSaysWhoseEnrollmentFeeIsIn()
    {
        var paid = await ApplicationAsync(EnrollmentApplicationStatus.Active);
        var notYet = await ApplicationAsync(EnrollmentApplicationStatus.Active, feePaid: false);
        var applicant = await ApplicationAsync(EnrollmentApplicationStatus.Approved);

        var rows = await _service.GetApplicationsAsync();
        Assert.True(rows.Single(r => r.ApplicationID == paid).EnrollmentFeePaid);
        Assert.False(rows.Single(r => r.ApplicationID == notYet).EnrollmentFeePaid);
        Assert.False(rows.Single(r => r.ApplicationID == applicant).EnrollmentFeePaid);
        Assert.True((await _service.GetApplicationByIdAsync(paid))!.EnrollmentFeePaid);
    }

    // ── Withdrawing ───────────────────────────────────────────────────────────

    [Fact]
    public async Task WithdrawingRecordsWhoWhenAndWhy()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active);
        await _service.ConfirmEnrollmentAsync(id, _registrar);

        var dto = await _service.WithdrawEnrollmentAsync(id, "  Transferred to another school  ", _registrar);

        Assert.Equal(EnrollmentApplicationStatus.Withdrawn, dto.Status);
        Assert.Equal("Transferred to another school", dto.WithdrawnReason);
        Assert.Equal(_registrar, dto.WithdrawnByUserID);
        Assert.NotNull(dto.WithdrawnAt);

        // The confirmation is not erased: it did happen, and the sheet was printed from it.
        Assert.NotNull(dto.ConfirmedAt);
    }

    [Fact]
    public async Task RejectingKeepsTheReasonOnTheApplication()
    {
        // UAT-005: the reason has to be readable on the application, not only in the Activity Log.
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Pending);

        await _service.RejectApplicationAsync(id, _registrar, "  Incomplete requirements  ");

        var dto = await _service.GetApplicationByIdAsync(id);
        Assert.Equal(EnrollmentApplicationStatus.Rejected, dto!.Status);
        Assert.Equal("Incomplete requirements", dto.RejectionReason);
        Assert.Equal(_registrar, dto.ReviewedByUserID);
        Assert.NotNull(dto.RejectedAt);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    public async Task RejectingWithoutAReasonIsRefused(string? reason)
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Pending);

        var refused = await Assert.ThrowsAsync<InvalidOperationException>(
            () => _service.RejectApplicationAsync(id, _registrar, reason));

        Assert.Contains("reason", refused.Message);
        var saved = await _context.EnrollmentApplications.AsNoTracking().FirstAsync(a => a.ApplicationID == id);
        Assert.Equal(EnrollmentApplicationStatus.Pending, saved.Status);
        Assert.Null(saved.RejectedAt);
    }

    [Fact]
    public async Task WithdrawingWithoutAReasonIsAllowed()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active);

        var dto = await _service.WithdrawEnrollmentAsync(id, "   ", _registrar);

        Assert.Equal(EnrollmentApplicationStatus.Withdrawn, dto.Status);
        Assert.Null(dto.WithdrawnReason);   // blank is stored as nothing, not as spaces
    }

    [Fact]
    public async Task ARejectedApplicationWasNeverAnEnrollment()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Rejected);

        var ex = await Assert.ThrowsAsync<InvalidOperationException>(
            () => _service.WithdrawEnrollmentAsync(id, null, _registrar));
        Assert.Contains("rejected", ex.Message);
    }

    [Fact]
    public async Task WithdrawingTwiceIsRefused()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active);
        await _service.WithdrawEnrollmentAsync(id, "changed her mind", _registrar);

        var ex = await Assert.ThrowsAsync<InvalidOperationException>(
            () => _service.WithdrawEnrollmentAsync(id, "again", _registrar));
        Assert.Contains("already withdrawn", ex.Message);
    }

    [Fact]
    public async Task AWithdrawnEnrollmentIsNotConfirmedBackToLife()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active);
        await _service.WithdrawEnrollmentAsync(id, null, _registrar);

        var ex = await Assert.ThrowsAsync<InvalidOperationException>(
            () => _service.ConfirmEnrollmentAsync(id, _registrar));
        Assert.Contains("Enroll the student again", ex.Message);
    }

    [Fact]
    public async Task AMissingApplicationSaysSoRatherThanFailingQuietly()
    {
        await Assert.ThrowsAsync<KeyNotFoundException>(
            () => _service.ConfirmEnrollmentAsync(Guid.NewGuid(), _registrar));
        await Assert.ThrowsAsync<KeyNotFoundException>(
            () => _service.WithdrawEnrollmentAsync(Guid.NewGuid(), null, _registrar));
    }

    // ── The statuses themselves ───────────────────────────────────────────────

    [Fact]
    public async Task TheNewStatusesParseAndName()
    {
        // TryParse had a range check pinned to Active. A new status is invisible until it moves,
        // and the failure is a status filter that silently matches nothing.
        Assert.True(EnrollmentApplicationStatus.TryParse("confirmed", out var confirmed));
        Assert.Equal(EnrollmentApplicationStatus.Confirmed, confirmed);
        Assert.True(EnrollmentApplicationStatus.TryParse("Withdrawn", out var withdrawn));
        Assert.Equal(EnrollmentApplicationStatus.Withdrawn, withdrawn);
        Assert.True(EnrollmentApplicationStatus.TryParse("6", out var six));
        Assert.Equal(EnrollmentApplicationStatus.Withdrawn, six);
        Assert.False(EnrollmentApplicationStatus.TryParse("7", out _));

        Assert.Equal("Confirmed", EnrollmentApplicationStatus.GetName(EnrollmentApplicationStatus.Confirmed));
        Assert.Equal("Withdrawn", EnrollmentApplicationStatus.GetName(EnrollmentApplicationStatus.Withdrawn));

        // And the list can be filtered by them.
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active);
        await _service.ConfirmEnrollmentAsync(id, _registrar);
        var listed = await _service.GetApplicationsAsync(EnrollmentApplicationStatus.Confirmed);
        Assert.Equal(id, Assert.Single(listed).ApplicationID);
    }

    // ── Batch 2 of the 21 Dec bug list ────────────────────────────────────────

    private async Task<Api.Domain.IdentityAccess.User> UserAsync(string email, int role = 5)
    {
        var user = new Api.Domain.IdentityAccess.User { UserID = Guid.NewGuid(), Email = email, FirebaseUID = "fb-" + email, Role = role, IsActive = true };
        _context.Users.Add(user);
        await _context.SaveChangesAsync();
        return user;
    }

    private async Task<Guid> ApprovedWithEmailAsync(string email)
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Approved);
        var row = await _context.EnrollmentApplications.SingleAsync(a => a.ApplicationID == id);
        row.SchoolEmail = email;
        await _context.SaveChangesAsync();
        return id;
    }

    [Fact]
    public async Task D2_CreateLogin_RefusesAStaffAccount_AnotherAddress_AndAnAccountAlreadyTaken()
    {
        var id = await ApprovedWithEmailAsync("ana.cruz@dbtc-cebu.edu.ph");
        await UserAsync("ana.cruz@dbtc-cebu.edu.ph");
        var staff = await UserAsync("clerk@dbtc-cebu.edu.ph", role: 2);

        var other = await Assert.ThrowsAsync<InvalidOperationException>(() => _service.LinkAccountAsync(id, staff.Email, _registrar));
        Assert.Contains("ana.cruz@dbtc-cebu.edu.ph", other.Message);

        // With no school email on the application, the account itself is checked.
        var bare = await ApplicationAsync(EnrollmentApplicationStatus.Approved);
        var notStudent = await Assert.ThrowsAsync<InvalidOperationException>(() => _service.LinkAccountAsync(bare, staff.Email, _registrar));
        Assert.Contains("staff", notStudent.Message);

        await _service.LinkAccountAsync(id, "Ana.Cruz@dbtc-cebu.edu.ph ", _registrar);
        var taken = await Assert.ThrowsAsync<InvalidOperationException>(() => _service.LinkAccountAsync(bare, "ana.cruz@dbtc-cebu.edu.ph", _registrar));
        Assert.Contains("already", taken.Message);
        Assert.Null((await RowAsync(bare)).StudentUserID);
    }

    [Fact]
    public async Task N3_CreateLogin_KeepsATransfereeATransferee()
    {
        var id = await ApprovedWithEmailAsync("bea@dbtc-cebu.edu.ph");
        (await _context.EnrollmentForms.SingleAsync(f => f.ApplicationID == id)).StudentType = 3;
        await _context.SaveChangesAsync();
        var user = await UserAsync("bea@dbtc-cebu.edu.ph");

        await _service.LinkAccountAsync(id, user.Email, _registrar);

        Assert.Equal(3, (await _context.UserDetails.SingleAsync(d => d.UserID == user.UserID)).StudentType);
    }

    [Fact]
    public async Task A10_Withdrawing_WithdrawsTheTermsSubjects_AndRecordsThem()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active);   // one Enrolled subject
        var student = (await RowAsync(id)).StudentUserID!.Value;
        await AddLoadAsync(student, StudyLoadStatus.Pending, _term);
        var otherTerm = Guid.NewGuid();
        _context.AcademicTerms.Add(new AcademicTerm { TermID = otherTerm, SchoolYear = "2025-2026", Semester = 1 });
        await AddLoadAsync(student, StudyLoadStatus.Enrolled, otherTerm);

        await _service.WithdrawEnrollmentAsync(id, "Moved to Manila", _registrar);

        var loads = await _context.StudyLoads.AsNoTracking().Include(l => l.Class).Where(l => l.UserID == student).ToListAsync();
        Assert.Equal(new[] { StudyLoadStatus.Withdrawn, StudyLoadStatus.Rejected }.Order(),
            loads.Where(l => l.Class!.TermID == _term).Select(l => l.LoadStatus).Order());
        Assert.Equal(StudyLoadStatus.Enrolled, loads.Single(l => l.Class!.TermID == otherTerm).LoadStatus);   // other terms untouched
        var change = Assert.Single(_context.StudyLoadChanges.AsNoTracking());
        Assert.Equal((StudyLoadChangeKinds.Withdrawn, "Enrollment withdrawn: Moved to Manila"), (change.Kind, change.Reason));
    }

    [Fact]
    public async Task A3_AReEnrollmentWithNoSchoolEmailOfItsOwn_ShowsTheAccountsEmail()
    {
        var id = await ApplicationAsync(EnrollmentApplicationStatus.Active);
        var row = await _context.EnrollmentApplications.SingleAsync(a => a.ApplicationID == id);
        row.IsReturning = true;
        _context.Users.Add(new Api.Domain.IdentityAccess.User
        {
            UserID = row.StudentUserID!.Value, Email = "ana.cruz@dbtc-cebu.edu.ph", FirebaseUID = "fb", Role = 5, IsActive = true
        });
        await _context.SaveChangesAsync();

        Assert.Equal("ana.cruz@dbtc-cebu.edu.ph", (await _service.GetApplicationByIdAsync(id))!.SchoolEmail);
        Assert.Equal("ana.cruz@dbtc-cebu.edu.ph", (await _service.GetApplicationsAsync()).Single().SchoolEmail);
    }

    [Fact]
    public async Task ASchoolEmailOnARejectedApplication_CanBeGivenToTheNewOne()
    {
        var first = await ApplicationAsync(EnrollmentApplicationStatus.Pending);
        await _service.UpdateSchoolEmailAsync(first, "ana.cruz@dbtc-cebu.edu.ph", _registrar);
        await _service.RejectApplicationAsync(first, _registrar, "Incomplete requirements");
        var second = await ApplicationAsync(EnrollmentApplicationStatus.Pending);

        await _service.UpdateSchoolEmailAsync(second, "ana.cruz@dbtc-cebu.edu.ph", _registrar);

        Assert.Equal("ana.cruz@dbtc-cebu.edu.ph", (await RowAsync(second)).SchoolEmail);
        Assert.Null((await RowAsync(first)).SchoolEmail);

        // A live application still holds its address.
        var third = await ApplicationAsync(EnrollmentApplicationStatus.Pending);
        await Assert.ThrowsAsync<DuplicateSchoolEmailException>(() => _service.UpdateSchoolEmailAsync(third, "ana.cruz@dbtc-cebu.edu.ph", _registrar));
    }
}
