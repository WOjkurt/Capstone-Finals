using Api.Auth;
using Api.Controllers;
using Api.Domain.Enrollment;
using Api.Domain.IdentityAccess;
using Api.DTOs.Payments;
using Api.Repositories;
using Api.Services;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Api.Tests;

/// <summary>
/// What a student may see of what Accounting recorded, now that Clearance carries the statement.
///
/// The thing being protected is that one student cannot reach another's row. The columns match
/// the slip the office already prints and hands over (payment_pdf.dart), note and clerk
/// included, so the screen and the paper cannot give a student two different answers. The
/// row-level policy (rls_09) is the other half and no test can see it -- these tests cover the
/// half that lives in code.
/// </summary>
public class StudentPaymentVisibilityTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly PaymentStatusService _service;
    private readonly Guid _student = Guid.NewGuid();
    private readonly Guid _otherStudent = Guid.NewGuid();
    private readonly Guid _clerk = Guid.NewGuid();
    private readonly Guid _term = Guid.NewGuid();

    public StudentPaymentVisibilityTests()
    {
        _context = new TestAppDbContext(new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(Guid.NewGuid().ToString()).Options);
        _service = new PaymentStatusService(_context);

        _context.AcademicTerms.Add(new AcademicTerm { TermID = _term, SchoolYear = "2025-2026", Semester = 1 });
        _context.Users.AddRange(
            new User { UserID = _student, FirebaseUID = "fb1", Email = "s@x.com", Role = RoleUtils.Student, IsActive = true },
            new User { UserID = _otherStudent, FirebaseUID = "fb2", Email = "o@x.com", Role = RoleUtils.Student, IsActive = true },
            new User { UserID = _clerk, FirebaseUID = "fb3", Email = "acct@x.com", Role = RoleUtils.Accounting, IsActive = true });
        _context.UserDetails.Add(new UserDetails
        {
            UserDetailID = Guid.NewGuid(), UserID = _clerk, Firstname = "Cora", Lastname = "Cashier",
        });
        _context.SaveChanges();
    }

    public void Dispose()
    {
        _context.Database.EnsureDeleted();
        _context.Dispose();
    }

    private void Record(Guid userId, string note, bool feePaid = true)
    {
        _context.PaymentStatuses.Add(new PaymentStatus
        {
            PaymentStatusID = Guid.NewGuid(), UserID = userId, TermID = _term,
            PaymentForm = PaymentForms.GCash, Plan = PaymentPlans.FullSemester,
            EnrollmentFeePaid = feePaid, Note = note,
            RecordedByUserID = _clerk, RecordedAt = DateTime.UtcNow,
        });
        _context.SaveChanges();
    }

    private MeController Controller(Guid signedInAs)
    {
        var controller = new MeController(
            new UserDetailsRepository(_context), _context, _service, new TermYearLevelService(_context));
        var http = new DefaultHttpContext();
        http.Items["user_id"] = signedInAs;
        http.Items["role"] = RoleUtils.Student;
        controller.ControllerContext = new ControllerContext { HttpContext = http };
        return controller;
    }

    [Fact]
    public async Task The_student_sees_what_the_office_settled()
    {
        Record(_student, note: "irrelevant");

        var result = await Controller(_student).GetOwnPaymentStatuses();

        var rows = Assert.IsType<List<StudentPaymentStatusDto>>(
            Assert.IsType<OkObjectResult>(result).Value);
        var row = Assert.Single(rows);
        Assert.Equal(_term, row.TermID);
        Assert.Equal("GCash", row.PaymentFormLabel);
        Assert.Equal("Paid in full", row.PlanLabel);
        Assert.True(row.EnrollmentFeePaid);
    }

    [Fact]
    public async Task The_statement_carries_the_same_columns_the_office_prints()
    {
        // The office's slip shows the note and who recorded it, and is handed to the student
        // across the counter. A screen that showed less would send them to the counter for the
        // rest, which is the opposite of why it exists.
        Record(_student, note: "Second installment due in January");

        var result = await Controller(_student).GetOwnPaymentStatuses();
        var row = Assert.Single(Assert.IsType<List<StudentPaymentStatusDto>>(
            Assert.IsType<OkObjectResult>(result).Value));

        Assert.Equal("Second installment due in January", row.Note);
        Assert.Equal("Cora Cashier", row.RecordedByName);
    }

    [Fact]
    public async Task The_endpoint_answers_for_whoever_is_signed_in_and_nobody_else()
    {
        // It takes no user id, so there is no id to tamper with: the only way to see another
        // student's rows would be to sign in as them.
        Record(_student, note: "mine");
        Record(_otherStudent, note: "theirs");

        var mine = Assert.IsType<List<StudentPaymentStatusDto>>(
            Assert.IsType<OkObjectResult>(await Controller(_student).GetOwnPaymentStatuses()).Value);
        var theirs = Assert.IsType<List<StudentPaymentStatusDto>>(
            Assert.IsType<OkObjectResult>(await Controller(_otherStudent).GetOwnPaymentStatuses()).Value);

        Assert.Single(mine);
        Assert.Single(theirs);
        Assert.Equal(2, await _context.PaymentStatuses.CountAsync());
    }

    [Fact]
    public async Task A_student_with_nothing_recorded_gets_an_empty_list_not_an_error()
    {
        var result = await Controller(_student).GetOwnPaymentStatuses();

        var rows = Assert.IsType<List<StudentPaymentStatusDto>>(
            Assert.IsType<OkObjectResult>(result).Value);
        Assert.Empty(rows);
    }

    [Fact]
    public async Task No_amount_is_sent_because_none_is_stored()
    {
        // The students asked for this screen so they could check a zero balance before
        // enrolling. It cannot tell them that, and it must not look as though it can.
        Record(_student, note: "x");

        var result = await Controller(_student).GetOwnPaymentStatuses();
        var rows = Assert.IsType<List<StudentPaymentStatusDto>>(
            Assert.IsType<OkObjectResult>(result).Value);

        var names = typeof(StudentPaymentStatusDto).GetProperties().Select(p => p.Name).ToList();
        Assert.DoesNotContain("Amount", names);
        Assert.DoesNotContain("Balance", names);
        Assert.DoesNotContain("AmountPaid", names);
        Assert.NotEmpty(rows);
    }

    [Fact]
    public async Task Unauthenticated_is_refused_rather_than_answered_for_nobody()
    {
        var controller = new MeController(
            new UserDetailsRepository(_context), _context, _service, new TermYearLevelService(_context));
        controller.ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() };

        var result = await controller.GetOwnPaymentStatuses();

        Assert.IsType<UnauthorizedObjectResult>(result);
    }
}
