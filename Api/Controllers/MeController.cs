using Api.Auth;
using Api.Data;
using Api.Domain.Enrollment;
using Api.Repositories;
using Api.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace Api.Controllers;

[ApiController]
[Route("api/[controller]")]
public class MeController : ControllerBase
{
    private readonly IUserDetailsRepository _userDetails;
    private readonly AppDbContext _context;
    private readonly IPaymentStatusService _paymentStatus;
    private readonly ITermYearLevelService _termYearLevels;

    public MeController(
        IUserDetailsRepository userDetails,
        AppDbContext context,
        IPaymentStatusService paymentStatus,
        ITermYearLevelService termYearLevels)
    {
        _userDetails = userDetails;
        _context = context;
        _paymentStatus = paymentStatus;
        _termYearLevels = termYearLevels;
    }

    /// <summary>
    /// Why this term's grades are not showing, when they are not.
    ///
    /// Without this the student app can only render an empty list, which is indistinguishable
    /// from "no grades have been entered yet" -- so every withheld student reports a bug, and
    /// the office that could actually help them never hears about it. Returning the reason lets
    /// the app name the office to go and see.
    /// </summary>
    [HttpGet("grade-visibility")]
    [RequireStudent]
    public async Task<IActionResult> GetGradeVisibility()
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var idObj) || idObj is not Guid userId)
        {
            return Unauthorized(new { message = "Authentication required." });
        }

        var activeTerm = await _context.AcademicTerms.AsNoTracking().FirstOrDefaultAsync(t => t.IsActive);
        if (activeTerm == null)
        {
            return Ok(new { withheld = false, reason = (string?)null, message = (string?)null });
        }

        // Same switch the read paths obey. Asked first, so that with the policy off a held
        // student is told nothing about a hold they are no longer subject to.
        bool policyOn = await _context.SchoolSettings.AsNoTracking()
            .Where(x => x.SettingsID == SchoolSettings.SingleId)
            .Select(x => (bool?)x.WithholdGradesOnUnpaidBalance)
            .FirstOrDefaultAsync() ?? true;

        bool unpaid = policyOn && await _context.EnrollmentHolds.AsNoTracking()
            .AnyAsync(h => h.UserID == userId
                        && h.Reason == EnrollmentHoldReasons.UnpaidBalance
                        && h.RemovedAt == null);
        if (unpaid)
        {
            return Ok(new
            {
                withheld = true,
                reason = EnrollmentHoldReasons.UnpaidBalance,
                message = "Your grades for this term are on hold pending clearance from the Accounting Office."
            });
        }

        bool cleared = await _context.GradeClearances.AsNoTracking()
            .AnyAsync(c => c.UserID == userId && c.TermID == activeTerm.TermID && c.IsCleared);
        if (!cleared)
        {
            return Ok(new
            {
                withheld = true,
                reason = "NotCleared",
                message = "Your grades for this term are withheld pending clearance. Please see the Registrar."
            });
        }

        // Checked last, on purpose. An unpaid balance and a missing clearance are both things a
        // student can go and sort out, so those are worth saying first; a term that has not been
        // released is nobody's to hurry, and sending them to an office over it wastes the trip.
        //
        // This gate was added to the grades themselves without being added here, so a cleared
        // student in an unreleased term was told nothing was withheld while their list came back
        // empty, and an uncleared one was sent to the Registrar over the wrong thing.
        if (!activeTerm.AreGradesReleased)
        {
            return Ok(new
            {
                withheld = true,
                reason = "NotReleased",
                message = "Grades for this term have not been released yet. "
                    + "They will appear once the Registrar releases them; there is nothing you need to do."
            });
        }

        return Ok(new { withheld = false, reason = (string?)null, message = (string?)null });
    }

    /// <summary>
    /// What Accounting has recorded for each of the student's own terms, newest first.
    ///
    /// <para>
    /// Takes no user id: it answers for whoever is signed in, so there is no id to tamper with
    /// and no way to ask about somebody else. The matching row-level policy
    /// (rls_09_student_payment_read.sql) was widened in the same change, which is the rule
    /// rls_08 set down -- a policy must never be widened ahead of the endpoint that needs it.
    /// </para>
    /// <para>
    /// This is NOT a list of payments, because none are stored. It is the office's per-term
    /// status: how the term was paid, whether in full or by installment, and whether the
    /// enrollment fee is settled. No amount exists anywhere in this system, so nothing here
    /// proves a zero balance -- which is why the app says so on the screen rather than letting
    /// a student infer it.
    /// </para>
    /// </summary>
    /// <summary>
    /// Which year level the student was in, per term, so the term pickers can say so.
    ///
    /// <para>
    /// Sent as a map keyed by term id rather than folded into each term, because the term list
    /// is shared by the whole school and a year level belongs to one student's enrollment in it.
    /// A term the student was never enrolled in is simply absent.
    /// </para>
    /// </summary>
    [HttpGet("term-year-levels")]
    [RequireStudent]
    public async Task<IActionResult> GetOwnTermYearLevels()
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var idObj) || idObj is not Guid userId)
        {
            return Unauthorized(new { message = "Authentication required." });
        }

        var map = await _termYearLevels.GetByTermAsync(userId);
        return Ok(map.ToDictionary(kv => kv.Key.ToString(), kv => kv.Value));
    }

    [HttpGet("payment-statuses")]
    [RequireStudent]
    public async Task<IActionResult> GetOwnPaymentStatuses()
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var idObj) || idObj is not Guid userId)
        {
            return Unauthorized(new { message = "Authentication required." });
        }

        return Ok(await _paymentStatus.GetOwnAsync(userId));
    }

    [HttpGet]
    public async Task<IActionResult> GetCurrentUserInfo()
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var userIdObj) ||
            !HttpContext.Items.TryGetValue("email", out var emailObj) ||
            !HttpContext.Items.TryGetValue("role", out var roleObj))
        {
            return Unauthorized(new { message = "Authentication required." });
        }

        var userId = userIdObj as Guid? ?? Guid.Empty;
        var email = emailObj as string ?? string.Empty;
        var role = roleObj as int? ?? 0;
        var firebaseUid = HttpContext.Items.TryGetValue("firebase_uid", out var uidObj) ? uidObj as string : null;

        // The apps show the person's name in their menu; null when no details are on file.
        var details = userId == Guid.Empty ? null : await _userDetails.GetByUserIdAsync(userId);
        var fullName = details == null ? null : $"{details.Firstname} {details.Lastname}".Trim();

        return Ok(new
        {
            userID = userId,
            email = email,
            fullName = string.IsNullOrEmpty(fullName) ? null : fullName,
            role = role,
            roleName = RoleUtils.GetRoleName(role),
            permissions = RolePermissions.For(role),
            firebaseUID = firebaseUid
        });
    }
}
