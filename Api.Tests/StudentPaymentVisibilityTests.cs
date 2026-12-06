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
/// What a student may see of what Accounting recorded, now that Clearance opens a term.
///
/// Two things are being protected here: that one student cannot reach another's row, and that
/// the office's internal note and the clerk's name do not travel to the student. The row-level
/// policy (rls_09) is the other half and no test can see it -- these tests cover the half that
/// lives in code.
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
    public async Task The_offices_note_never_reaches_the_student()
    {
        // Accounting's note is written by one clerk for the next. It is the same reason a grade's
        // ModificationReason is kept off the student's copy.
        Record(_student, note: "Mother called, says they will pay after harvest");

        var result = await Controller(_student).GetOwnPaymentStatuses();
        var rows = Assert.IsType<List<StudentPaymentStatusDto>>(
            Assert.IsType<OkObjectResult>(result).Value);

        var properties = typeof(StudentPaymentStatusDto).GetProperties().Select(p => p.Name).ToList();
        Assert.DoesNotContain("Note", properties);
        Assert.DoesNotContain("RecordedByName", properties);

        // And nothing of the note survives anywhere in what is sent.
        var serialized = System.Text.Json.JsonSerializer.Serialize(rows);
        Assert.DoesNotContain("harvest", serialized);
        Assert.DoesNotContain("Cora", serialized);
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
