using Api.Auth;
using Api.Domain.Audit;
using Api.DTOs.Payments;
using Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace Api.Controllers;

/// <summary>
/// What the Accounting Office has settled for a student, per term. Status only: this system
/// stores no amount, and these endpoints cannot release an enrollment hold.
/// </summary>
[ApiController]
[Route("api/payment-status")]
public class PaymentStatusController : ControllerBase
{
    private readonly IPaymentStatusService _service;

    public PaymentStatusController(IPaymentStatusService service)
    {
        _service = service;
    }

    /// <summary>Readable by the offices that need to see whether a student is settled.</summary>
    [HttpGet("student/{userId:guid}")]
    [RoleAuthorization(RoleUtils.Admin, RoleUtils.Registrar, RoleUtils.CollegeHead, RoleUtils.Accounting)]
    public async Task<IActionResult> GetByStudent(Guid userId) =>
        Ok(await _service.GetByStudentAsync(userId));

    /// <summary>
    /// Every student and what they have settled for one term: the office's report, and what the
    /// CSV and the printed list are built from.
    ///
    /// <para>
    /// Readable by the same offices that may read one student's status. Writing is a different
    /// question entirely and stays with Accounting.
    /// </para>
    /// </summary>
    [HttpGet("term/{termId:guid}")]
    [RoleAuthorization(RoleUtils.Admin, RoleUtils.Registrar, RoleUtils.CollegeHead, RoleUtils.Accounting)]
    public async Task<IActionResult> GetByTerm(
        Guid termId,
        [FromQuery] int? programId = null,
        [FromQuery] int? yearLevel = null)
    {
        try
        {
            return Ok(await _service.GetByTermAsync(termId, programId, yearLevel));
        }
        catch (KeyNotFoundException e)
        {
            return NotFound(new { message = e.Message });
        }
    }

    /// <summary>
    /// The students enrolling for one term and whether their enrollment fee is ticked: the
    /// Accounting Office's "New enrollees" list. Program, year and paid/unpaid are filtered on
    /// the screen, because one term's enrollees are a few hundred rows at most.
    /// </summary>
    [HttpGet("term/{termId:guid}/enrollees")]
    [RoleAuthorization(RoleUtils.Admin, RoleUtils.Registrar, RoleUtils.CollegeHead, RoleUtils.Accounting)]
    public async Task<IActionResult> GetEnrollees(Guid termId)
    {
        try
        {
            return Ok(await _service.GetEnrolleesAsync(termId));
        }
        catch (KeyNotFoundException e)
        {
            return NotFound(new { message = e.Message });
        }
    }

    /// <summary>
    /// Only the Accounting Office records a payment -- not the Registrar, and not an Admin.
    ///
    /// <para>
    /// The Registrar reads this screen and changes nothing: the office that collects the money
    /// is the office that says what was settled, so there is one hand on the record and no
    /// question later about who entered what. This deliberately removes the earlier fallback
    /// that let the Registrar record while Accounting was out, which means payment status
    /// cannot be recorded at all unless an Accounting account exists and is active.
    /// </para>
    /// </summary>
    [HttpPut("student/{userId:guid}")]
    [RoleAuthorization(RoleUtils.Accounting)]
    public async Task<IActionResult> Save(Guid userId, [FromBody] SavePaymentStatusDto dto)
    {
        if (this.CallerId() is not { } callerId) return Unauthorized(new { message = "Authentication required." });

        try
        {
            return Ok(await _service.SaveAsync(userId, dto, callerId));
        }
        catch (KeyNotFoundException e)
        {
            return NotFound(new { message = e.Message });
        }
        catch (InvalidOperationException e)
        {
            return BadRequest(new { message = e.Message });
        }
    }

    /// <summary>
    /// Ticks or unticks the enrollment fee of a new applicant with no account yet. Accounting only,
    /// like <see cref="Save"/>. Logged, because unticking removes the record of who ticked it.
    /// </summary>
    [HttpPut("application/{applicationId:guid}/fee")]
    [RoleAuthorization(RoleUtils.Accounting)]
    public async Task<IActionResult> SaveApplicationFee(Guid applicationId, [FromBody] SaveApplicationFeeDto dto)
    {
        if (this.CallerId() is not { } callerId) return Unauthorized(new { message = "Authentication required." });

        try
        {
            var name = await _service.SaveApplicationFeeAsync(applicationId, dto.EnrollmentFeePaid, callerId);
            if (this.ActivityLog() is { } log)
            {
                await log.LogAsync(callerId, ActivityActions.ApplicationFeeRecorded,
                    $"Enrollment fee of applicant {name} marked {(dto.EnrollmentFeePaid ? "paid" : "not paid")}");
            }
            return Ok(new { enrollmentFeePaid = dto.EnrollmentFeePaid });
        }
        catch (KeyNotFoundException e)
        {
            return NotFound(new { message = e.Message });
        }
        catch (InvalidOperationException e)
        {
            return BadRequest(new { message = e.Message });
        }
    }
}
