using Api.Auth;
using Api.Domain.Audit;
using Api.Domain.Enrollment;
using Api.DTOs.Enrollment;
using Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace Api.Controllers;

[ApiController]
[Route("api/[controller]")]
[RequireRegistrarOrAdmin]
public class EnrollmentApplicationsController : ControllerBase
{
    private readonly IEnrollmentService _enrollmentService;

    public EnrollmentApplicationsController(IEnrollmentService enrollmentService)
    {
        _enrollmentService = enrollmentService;
    }

    [HttpPost]
    public async Task<IActionResult> CreateApplication([FromBody] CreateEnrollmentApplicationDto dto)
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var userIdObj) || userIdObj is not Guid createdByUserId)
        {
            return Unauthorized(new { message = "Authentication required." });
        }

        try
        {
            var applicationId = await _enrollmentService.CreateApplicationAsync(dto, createdByUserId);
            return CreatedAtAction(nameof(GetApplicationById), new { id = applicationId }, new { applicationID = applicationId });
        }
        catch (KeyNotFoundException ex)
        {
            return NotFound(new { message = ex.Message });
        }
        catch (InvalidOperationException ex)
        {
            return BadRequest(new { message = ex.Message });
        }
    }

    [HttpPatch("{id:guid}/approve")]
    public async Task<IActionResult> ApproveApplication(Guid id, [FromBody] ApproveApplicationDto? dto)
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var userIdObj) || userIdObj is not Guid reviewedByUserId)
        {
            return Unauthorized(new { message = "Authentication required." });
        }

        try
        {
            await _enrollmentService.ApproveApplicationAsync(id, reviewedByUserId, dto?.YearLevel, dto?.UnpaidFeeReason);

            var log = this.ActivityLog();
            if (log != null)
            {
                var approved = await _enrollmentService.GetApplicationByIdAsync(id);
                await log.LogAsync(reviewedByUserId, ActivityActions.ApplicationApproved,
                    (dto?.YearLevel == null
                        ? $"Approved enrollment application {id}"
                        : $"Approved enrollment application {id}, year level set to {dto.YearLevel}")
                    + WithoutFee(approved),
                    approved?.StudentUserID);
            }

            return Ok(new { message = "Application approved successfully." });
        }
        catch (KeyNotFoundException ex)
        {
            return NotFound(new { message = ex.Message });
        }
        catch (InvalidOperationException ex)
        {
            return BadRequest(new { message = ex.Message });
        }
    }

    /// <summary>For the activity log: the reason, when an enrollment went ahead without the fee.</summary>
    private static string WithoutFee(EnrollmentApplicationResponseDto? app) =>
        app is { EnrollmentFeePaid: false, UnpaidFeeReason: { } reason } ? $" without the enrollment fee: {reason}" : "";

    /// <summary>The student's name for the activity log, falling back to the id.</summary>
    private static string NameOf(EnrollmentApplicationResponseDto app, Guid id)
    {
        var details = app.UserDetails;
        if (details != null && !string.IsNullOrWhiteSpace(details.Lastname))
        {
            return $"{details.Lastname}, {details.Firstname}".Trim().TrimEnd(',');
        }
        return id.ToString();
    }

    /// <summary>
    /// The Registrar's last step: confirm this term's enrollment, which is what produces the
    /// Enrollment Sheet. An unpaid balance does not block it -- see ConfirmEnrollmentAsync.
    /// </summary>
    [HttpPatch("{id:guid}/confirm")]
    public async Task<IActionResult> ConfirmEnrollment(Guid id, [FromBody] ConfirmEnrollmentDto? dto = null)
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var userIdObj) || userIdObj is not Guid confirmedByUserId)
        {
            return Unauthorized(new { message = "Authentication required." });
        }

        try
        {
            var updated = await _enrollmentService.ConfirmEnrollmentAsync(id, confirmedByUserId, dto?.UnpaidFeeReason);

            var log = this.ActivityLog();
            if (log != null)
            {
                await log.LogAsync(confirmedByUserId, ActivityActions.EnrollmentConfirmed,
                    $"Confirmed enrollment for {NameOf(updated, id)}{WithoutFee(updated)}", updated.StudentUserID);
            }

            return Ok(updated);
        }
        catch (KeyNotFoundException ex)
        {
            return NotFound(new { message = ex.Message });
        }
        catch (InvalidOperationException ex)
        {
            return BadRequest(new { message = ex.Message });
        }
    }

    /// <summary>Sends the enrollment confirmation email again, to the student's school and personal addresses.</summary>
    [HttpPost("{id:guid}/resend-confirmation")]
    public async Task<IActionResult> ResendConfirmation(Guid id)
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var userIdObj) || userIdObj is not Guid callerId)
        {
            return Unauthorized(new { message = "Authentication required." });
        }

        try
        {
            var sentTo = await _enrollmentService.ResendConfirmationAsync(id, callerId);
            return Ok(new { sentTo });
        }
        catch (KeyNotFoundException ex)
        {
            return NotFound(new { message = ex.Message });
        }
        catch (InvalidOperationException ex)
        {
            return BadRequest(new { message = ex.Message });
        }
    }

    /// <summary>Withdraws this term's enrollment. The student keeps their account.</summary>
    [HttpPatch("{id:guid}/withdraw")]
    public async Task<IActionResult> WithdrawEnrollment(Guid id, [FromBody] WithdrawEnrollmentDto? dto)
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var userIdObj) || userIdObj is not Guid withdrawnByUserId)
        {
            return Unauthorized(new { message = "Authentication required." });
        }

        try
        {
            var updated = await _enrollmentService.WithdrawEnrollmentAsync(id, dto?.Reason, withdrawnByUserId);

            var log = this.ActivityLog();
            if (log != null)
            {
                var who = NameOf(updated, id);
                await log.LogAsync(withdrawnByUserId, ActivityActions.EnrollmentWithdrawn,
                    string.IsNullOrWhiteSpace(dto?.Reason)
                        ? $"Withdrew enrollment for {who}"
                        : $"Withdrew enrollment for {who}: {dto!.Reason!.Trim()}",
                    updated.StudentUserID);
            }

            return Ok(updated);
        }
        catch (KeyNotFoundException ex)
        {
            return NotFound(new { message = ex.Message });
        }
        catch (InvalidOperationException ex)
        {
            return BadRequest(new { message = ex.Message });
        }
    }

    [HttpPatch("{id:guid}/reject")]
    public async Task<IActionResult> RejectApplication(Guid id, [FromBody] RejectApplicationDto? dto)
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var userIdObj) || userIdObj is not Guid reviewedByUserId)
        {
            return Unauthorized(new { message = "Authentication required." });
        }

        try
        {
            await _enrollmentService.RejectApplicationAsync(id, reviewedByUserId, dto?.Reason);

            var log = this.ActivityLog();
            if (log != null)
            {
                // The service has already refused a missing reason.
                await log.LogAsync(reviewedByUserId, ActivityActions.ApplicationRejected,
                    $"Rejected enrollment application {id}: {dto!.Reason!.Trim()}");
            }

            return Ok(new { message = "Application rejected successfully." });
        }
        catch (KeyNotFoundException ex)
        {
            return NotFound(new { message = ex.Message });
        }
        catch (InvalidOperationException ex)
        {
            return BadRequest(new { message = ex.Message });
        }
    }

    [HttpPatch("{id:guid}/link-account")]
    public async Task<IActionResult> LinkAccount(Guid id, [FromBody] LinkAccountDto dto)
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var userIdObj) || userIdObj is not Guid reviewedByUserId)
        {
            return Unauthorized(new { message = "Authentication required." });
        }

        if (string.IsNullOrWhiteSpace(dto.Email))
        {
            return BadRequest(new { message = "Email is required to link an account." });
        }

        try
        {
            var result = await _enrollmentService.LinkAccountAsync(id, dto.Email.Trim(), reviewedByUserId);

            var log = this.ActivityLog();
            if (log != null)
            {
                // This is what gives a sign-in a student record, so it is worth tracing.
                await log.LogAsync(reviewedByUserId, ActivityActions.AccountLinked,
                    $"Linked {dto.Email.Trim()} to enrollment application {id}",
                    result.StudentUserID, result.TermID);
            }

            return Ok(result);
        }
        catch (KeyNotFoundException ex)
        {
            return NotFound(new { message = ex.Message });
        }
        catch (InvalidOperationException ex)
        {
            return BadRequest(new { message = ex.Message });
        }
    }

    [HttpGet("approved")]
    public async Task<IActionResult> GetApprovedApplications()
    {
        var applications = await _enrollmentService.GetApprovedApplicationsAsync();
        return Ok(applications);
    }

    /// <summary>
    /// The Enrollment list. <c>status</c> is kept as its own parameter because callers already
    /// send it by name ("pending", "approved"); everything else arrives as the filter object.
    /// </summary>
    [HttpGet]
    public async Task<IActionResult> GetAll([FromQuery] string? status, [FromQuery] EnrollmentListFilterDto filter)
    {
        if (!string.IsNullOrWhiteSpace(status))
        {
            if (!EnrollmentApplicationStatus.TryParse(status, out int parsedStatus))
            {
                return BadRequest(new
                {
                    message = "Invalid status filter. Allowed values: pending (1), approved (2), " +
                              "rejected (3), active (4), confirmed (5), withdrawn (6)."
                });
            }

            filter.Status = parsedStatus;
        }

        if (filter.ConfirmedFrom.HasValue && filter.ConfirmedTo.HasValue &&
            filter.ConfirmedTo.Value.Date < filter.ConfirmedFrom.Value.Date)
        {
            return BadRequest(new { message = "The 'confirmed to' date cannot be before the 'confirmed from' date." });
        }

        return Ok(await _enrollmentService.GetApplicationsAsync(filter));
    }

    [HttpGet("{id:guid}")]
    public async Task<IActionResult> GetApplicationById(Guid id)
    {
        var application = await _enrollmentService.GetApplicationByIdAsync(id);
        if (application == null)
        {
            return NotFound(new { message = "Enrollment application not found." });
        }

        return Ok(application);
    }

    [HttpPatch("{id:guid}/lrn")]
    public async Task<IActionResult> UpdateLrn(Guid id, [FromBody] UpdateApplicationLrnDto dto)
    {
        try
        {
            var result = await _enrollmentService.UpdateApplicationLrnAsync(id, dto.Lrn);
            return Ok(result);
        }
        catch (KeyNotFoundException ex)
        {
            return NotFound(new { message = ex.Message });
        }
        catch (ArgumentException ex)
        {
            return BadRequest(new { message = ex.Message });
        }
        catch (InvalidOperationException ex)
        {
            return BadRequest(new { message = ex.Message });
        }
    }

    [HttpPatch("{id:guid}/school-email")]
    [RequireRegistrarOrAdmin]
    public async Task<IActionResult> UpdateSchoolEmail(Guid id, [FromBody] UpdateSchoolEmailDto dto)
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var userIdObj) || userIdObj is not Guid callerUserId)
        {
            return Unauthorized(new { message = "Authentication required." });
        }

        try
        {
            var result = await _enrollmentService.UpdateSchoolEmailAsync(id, dto?.SchoolEmail, callerUserId);
            return Ok(result);
        }
        catch (KeyNotFoundException ex)
        {
            return NotFound(new { message = ex.Message });
        }
        catch (DuplicateSchoolEmailException ex)
        {
            return Conflict(new { message = ex.Message });
        }
        catch (ArgumentException ex)
        {
            return BadRequest(new { message = ex.Message });
        }
        catch (InvalidOperationException ex)
        {
            return BadRequest(new { message = ex.Message });
        }
    }
}