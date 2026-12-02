using Api.Auth;
using Api.Domain.Enrollment;
using Api.Domain.IdentityAccess;
using Api.DTOs.Payments;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Api.Tests;

/// <summary>
/// What the Accounting Office has settled, per student per term.
///
/// <para>
/// Status only: the office's real books are their own, and a figure kept here would have to
/// reconcile with them and would disagree visibly the first time it did not. These tests pin that
/// down -- there is no amount to record -- and pin down the other decision that matters: saving a
/// payment never releases an enrollment hold.
/// </para>
/// </summary>
public class PaymentStatusTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly PaymentStatusService _service;
    private readonly EnrollmentHoldService _holds;
    private readonly Guid _accounting = Guid.NewGuid();
    private readonly Guid _registrar = Guid.NewGuid();
    private readonly Guid _student = Guid.NewGuid();
    private readonly Guid _teacher = Guid.NewGuid();
    private readonly Guid _term = Guid.NewGuid();
    private readonly Guid _earlierTerm = Guid.NewGuid();

    public PaymentStatusTests()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(databaseName: Guid.NewGuid().ToString())
            .Options;
        _context = new TestAppDbContext(options);
        _service = new PaymentStatusService(_context);
        _holds = new EnrollmentHoldService(_context);

        _context.Users.AddRange(
            new User { UserID = _accounting, FirebaseUID = "fb-a", Email = "a@x.com", Role = RoleUtils.Accounting, IsActive = true },
            new User { UserID = _registrar, FirebaseUID = "fb-r", Email = "r@x.com", Role = RoleUtils.Registrar, IsActive = true },
            new User { UserID = _student, FirebaseUID = "fb-s", Email = "s@x.com", Role = RoleUtils.Student, IsActive = true },
            new User { UserID = _teacher, FirebaseUID = "fb-t", Email = "t@x.com", Role = RoleUtils.Teacher, IsActive = true });
        _context.UserDetails.Add(new UserDetails
        {
            UserDetailID = Guid.NewGuid(), UserID = _accounting, Firstname = "Ana", Lastname = "Cashier"
        });
        _context.AcademicTerms.AddRange(
            new AcademicTerm { TermID = _term, SchoolYear = "2026-2027", Semester = 2 },
            new AcademicTerm { TermID = _earlierTerm, SchoolYear = "2026-2027", Semester = 1 });
        _context.SaveChanges();
    }

    public void Dispose()
    {
        _context.Database.EnsureDeleted();
        _context.Dispose();
    }

    private SavePaymentStatusDto Full(Guid? term = null) => new()
    {
        TermID = term ?? _term,
        PaymentForm = PaymentForms.GCash,
        Plan = PaymentPlans.FullSemester,
        EnrollmentFeePaid = true,
    };

    [Fact]
    public async Task ARecordedPayment_ReadsBackInTheOfficesWords()
    {
        var saved = await _service.SaveAsync(_student, Full(), _accounting);

        Assert.Equal(PaymentForms.GCash, saved.PaymentForm);
        Assert.Equal("GCash", saved.PaymentFormLabel);
        Assert.Equal("Paid in full", saved.PlanLabel);
        Assert.True(saved.EnrollmentFeePaid);
        Assert.Equal("2026-2027 (2nd Sem)", saved.TermLabel);
        Assert.Equal("Ana Cashier", saved.RecordedByName);
        Assert.Null(saved.UpdatedAt);
    }

    /// <summary>The whole point of the design: there is no amount to record.</summary>
    [Fact]
    public async Task NoAmountIsStoredAnywhere()
    {
        await _service.SaveAsync(_student, Full(), _accounting);

        var names = typeof(PaymentStatus).GetProperties().Select(p => p.Name).ToList();
        Assert.DoesNotContain(names, n =>
            n.Contains("Amount", StringComparison.OrdinalIgnoreCase) ||
            n.Contains("Balance", StringComparison.OrdinalIgnoreCase) ||
            n.Contains("Peso", StringComparison.OrdinalIgnoreCase));

        var dtoNames = typeof(SavePaymentStatusDto).GetProperties().Select(p => p.Name).ToList();
        Assert.DoesNotContain(dtoNames, n => n.Contains("Amount", StringComparison.OrdinalIgnoreCase));
    }

    /// <summary>
    /// Marking a student paid in full must NOT lift their hold. The two are separate actions
    /// because a hold may stand for something other than this term's balance, and nobody should be
    /// released into enrollment as a side effect of a clerk ticking a box.
    /// </summary>
    [Fact]
    public async Task PayingInFull_DoesNotReleaseTheHold()
    {
        await _holds.AddAsync(_student,
            new DTOs.Holds.AddEnrollmentHoldDto { Reason = EnrollmentHoldReasons.UnpaidBalance },
            _accounting, RoleUtils.Accounting);

        await _service.SaveAsync(_student, Full(), _accounting);

        var hold = await _context.EnrollmentHolds.SingleAsync(h => h.UserID == _student);
        Assert.Null(hold.RemovedAt);
    }

    /// <summary>One row per term: a correction edits it rather than leaving two to choose between.</summary>
    [Fact]
    public async Task SavingTwice_CorrectsTheSameRow()
    {
        var first = await _service.SaveAsync(_student, Full(), _accounting);

        var corrected = await _service.SaveAsync(_student, new SavePaymentStatusDto
        {
            TermID = _term,
            PaymentForm = PaymentForms.BankDeposit,
            Plan = PaymentPlans.Installment,
            EnrollmentFeePaid = true,
            Note = "Second instalment due January",
        }, _registrar);

        Assert.Equal(first.PaymentStatusID, corrected.PaymentStatusID);
        Assert.Equal("Bank deposit or transfer", corrected.PaymentFormLabel);
        Assert.Equal("Installment", corrected.PlanLabel);
        Assert.Equal("Second instalment due January", corrected.Note);
        Assert.NotNull(corrected.UpdatedAt);
        // Who recorded it first is history and is not rewritten by a correction.
        Assert.Equal("Ana Cashier", corrected.RecordedByName);
        Assert.Single(_context.PaymentStatuses.Where(p => p.UserID == _student));
    }

    /// <summary>Each term stands on its own; paying this one says nothing about the last.</summary>
    [Fact]
    public async Task EachTermIsItsOwnRecord_NewestFirst()
    {
        await _service.SaveAsync(_student, Full(_earlierTerm), _accounting);
        await _service.SaveAsync(_student, Full(_term), _accounting);

        var all = await _service.GetByStudentAsync(_student);

        Assert.Equal(2, all.Count);
        Assert.Equal("2026-2027 (2nd Sem)", all[0].TermLabel);
        Assert.Equal("2026-2027 (1st Sem)", all[1].TermLabel);
    }

    /// <summary>
    /// Nothing recorded yet is a real state, and it must not read as a real answer. Accounting
    /// may know the enrollment fee is settled before anything else is decided.
    /// </summary>
    [Fact]
    public async Task TheEnrollmentFeeCanBeTickedOnItsOwn()
    {
        var saved = await _service.SaveAsync(_student,
            new SavePaymentStatusDto { TermID = _term, EnrollmentFeePaid = true }, _accounting);

        Assert.True(saved.EnrollmentFeePaid);
        Assert.Null(saved.PaymentForm);
        Assert.Null(saved.Plan);
        Assert.Equal("Not recorded", saved.PaymentFormLabel);
        Assert.Equal("Not recorded", saved.PlanLabel);
    }

    [Theory]
    [InlineData("Cash")]
    [InlineData("GCash")]
    [InlineData("Cheque")]
    [InlineData("BankDeposit")]
    public async Task EveryFormTheSchoolTakes_IsAccepted(string form)
    {
        var saved = await _service.SaveAsync(_student,
            new SavePaymentStatusDto { TermID = _term, PaymentForm = form }, _accounting);

        Assert.Equal(form, saved.PaymentForm);
        Assert.NotEqual("Not recorded", saved.PaymentFormLabel);
    }

    /// <summary>A form the office does not use is a typo, not a new policy.</summary>
    [Theory]
    [InlineData("Paymaya")]
    [InlineData("cash")]
    [InlineData("Barter")]
    public async Task AFormTheSchoolDoesNotTake_IsRefused(string form)
    {
        var error = await Assert.ThrowsAsync<InvalidOperationException>(() => _service.SaveAsync(
            _student, new SavePaymentStatusDto { TermID = _term, PaymentForm = form }, _accounting));

        Assert.Contains(form, error.Message);
        Assert.Contains("GCash", error.Message);
    }

    [Fact]
    public async Task APlanThatIsNotAPlan_IsRefused()
    {
        var error = await Assert.ThrowsAsync<InvalidOperationException>(() => _service.SaveAsync(
            _student, new SavePaymentStatusDto { TermID = _term, Plan = "Monthly" }, _accounting));

        Assert.Contains("Installment", error.Message);
    }

    [Fact]
    public async Task APaymentCannotBeRecordedAgainstSomebodyWhoIsNotAStudent()
    {
        await Assert.ThrowsAsync<KeyNotFoundException>(
            () => _service.SaveAsync(_teacher, Full(), _accounting));
    }

    [Fact]
    public async Task APaymentCannotBeRecordedAgainstATermThatDoesNotExist()
    {
        await Assert.ThrowsAsync<KeyNotFoundException>(
            () => _service.SaveAsync(_student, Full(Guid.NewGuid()), _accounting));
    }

    [Fact]
    public async Task AStudentWithNothingRecorded_HasAnEmptyList() =>
        Assert.Empty(await _service.GetByStudentAsync(_student));
}
