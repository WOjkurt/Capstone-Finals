using Api.Auth;
using Api.Domain.Audit;
using Api.Domain.Enrollment;
using Api.DTOs.Documents;
using Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace Api.Controllers;

/// <summary>
/// The log of documents the office was asked for and handed out.
///
/// <para>
/// Office-side only: there is no route here a student can call, because requests are taken at the
/// counter and typed in by staff. A student reading their own list would be a reasonable thing to
/// add later, but it is not what this is for, and the read routes return every student's rows.
/// </para>
/// </summary>
[ApiController]
[Route("api/document-requests")]
public class DocumentRequestsController : ControllerBase
{
    private readonly IDocumentRequestService _service;

    public DocumentRequestsController(IDocumentRequestService service)
    {
        _service = service;
    }

    /// <summary>The office-wide list; outstanding first, or only the outstanding ones.</summary>
    [HttpGet]
    [RoleAuthorization(RoleUtils.Admin, RoleUtils.Registrar)]
    public async Task<IActionResult> GetAll(
        [FromQuery] bool outstandingOnly = false,
        [FromQuery] string? kind = null,
        [FromQuery] int limit = 200)
        => Ok(await _service.GetAllAsync(outstandingOnly, kind, limit));

    /// <summary>What this student has ever asked for.</summary>
    [HttpGet("student/{userId:guid}")]
    [RoleAuthorization(RoleUtils.Admin, RoleUtils.Registrar)]
    public async Task<IActionResult> GetByStudent(Guid userId) => Ok(await _service.GetByStudentAsync(userId));

    /// <summary>The documents this office issues, for the dropdown.</summary>
    [HttpGet("kinds")]
    [RoleAuthorization(RoleUtils.Admin, RoleUtils.Registrar)]
    public IActionResult GetKinds() => Ok(
        DocumentKinds.All.Select(k => new { kind = k, label = DocumentKinds.Label(k) }));

    [HttpPost("student/{userId:guid}")]
    [RoleAuthorization(RoleUtils.Admin, RoleUtils.Registrar)]
    public async Task<IActionResult> Record(Guid userId, [FromBody] RecordDocumentRequestDto dto)
    {
        if (this.CallerId() is not { } callerId) return Unauthorized(new { message = "Authentication required." });
        try
        {
            var row = await _service.RecordAsync(userId, dto, callerId);
            if (this.ActivityLog() is { } log)
            {
                var what = row.Copies > 1 ? $"{row.DocumentLabel} ({row.Copies} copies)" : row.DocumentLabel;
                await log.LogAsync(callerId,
                    row.IsReleased ? ActivityActions.DocumentReleased : ActivityActions.DocumentRequested,
                    row.IsReleased
                        ? $"Released {what}" + (row.Purpose is { } p ? $" for {p}" : "")
                        : $"Recorded a request for {what}"
                            + (row.RequestedBy is { } by ? $", asked by {by}" : "")
                            + (row.Purpose is { } pp ? $" for {pp}" : ""),
                    userId);
            }
            return Ok(row);
        }
        catch (KeyNotFoundException ex)
        {
            return NotFound(new { message = ex.Message });
        }
    }

    /// <summary>
    /// The app reporting that it just produced a document, so the release is recorded without the
    /// clerk typing anything. The documents are built in the browser and never reach the server,
    /// so this is the only way a print can be logged at all.
    /// </summary>
    [HttpPost("student/{userId:guid}/printed")]
    [RoleAuthorization(RoleUtils.Admin, RoleUtils.Registrar)]
    public async Task<IActionResult> RecordPrinted(Guid userId, [FromBody] RecordPrintedDto dto)
    {
        if (this.CallerId() is not { } callerId) return Unauthorized(new { message = "Authentication required." });
        try
        {
            var row = await _service.RecordPrintedAsync(userId, dto.DocumentKind, dto.Purpose, dto.ReleaseNote, callerId);
            if (this.ActivityLog() is { } log)
            {
                await log.LogAsync(callerId, ActivityActions.DocumentReleased,
                    $"Printed and released {row.DocumentLabel}" + (row.Purpose is { } p ? $" for {p}" : ""),
                    userId);
            }
            return Ok(row);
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

    /// <summary>Marks an outstanding request as handed over.</summary>
    [HttpPatch("{id:guid}/release")]
    [RoleAuthorization(RoleUtils.Admin, RoleUtils.Registrar)]
    public async Task<IActionResult> Release(Guid id, [FromBody] ReleaseDocumentRequestDto dto)
    {
        if (this.CallerId() is not { } callerId) return Unauthorized(new { message = "Authentication required." });
        try
        {
            var row = await _service.ReleaseAsync(id, dto, callerId);
            if (this.ActivityLog() is { } log)
            {
                await log.LogAsync(callerId, ActivityActions.DocumentReleased,
                    $"Released {row.DocumentLabel}" + (row.ReleaseNote is { } n ? $" ({n})" : ""),
                    row.StudentUserId);
            }
            return Ok(row);
        }
        catch (KeyNotFoundException ex)
        {
            return NotFound(new { message = ex.Message });
        }
        catch (InvalidOperationException ex)
        {
            return Conflict(new { message = ex.Message });
        }
    }
}
