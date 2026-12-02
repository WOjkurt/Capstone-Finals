using Api.Auth;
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

    /// <summary>Only Accounting and the Registrar record a payment.</summary>
    [HttpPut("student/{userId:guid}")]
    [RequireAccountingOrRegistrar]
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
}
