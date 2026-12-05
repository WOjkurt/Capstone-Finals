using Api.Auth;
using Api.Domain.Audit;
using Api.DTOs.Setup;
using Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace Api.Controllers;

/// <summary>School-wide settings (Setup → Unit Limits).</summary>
[ApiController]
[Route("api/school-settings")]
public class SchoolSettingsController : ControllerBase
{
    private readonly ISchoolSettingsService _settings;

    public SchoolSettingsController(ISchoolSettingsService settings)
    {
        _settings = settings;
    }

    [HttpGet("unit-limits")]
    [RequireRegistrarCollegeHeadOrAdmin]
    public async Task<IActionResult> GetUnitLimits() => Ok(await _settings.GetUnitLimitsAsync());

    [HttpPut("unit-limits")]
    [RequireRegistrarOrAdmin]
    public async Task<IActionResult> SaveUnitLimits([FromBody] SaveUnitLimitSettingsDto dto)
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var userIdObj) || userIdObj is not Guid callerId)
        {
            return Unauthorized(new { message = "Authentication required." });
        }
        try
        {
            var before = await _settings.GetUnitLimitsAsync();
            var saved = await _settings.SaveUnitLimitsAsync(dto, callerId);
            var log = this.ActivityLog();
            if (log != null)
            {
                await log.LogAsync(callerId, ActivityActions.SettingsChanged,
                    $"Summer unit limits: {before.SummerMaxUnits:0.#} -> {saved.SummerMaxUnits:0.#}, graduating {before.GraduatingSummerMaxUnits:0.#} -> {saved.GraduatingSummerMaxUnits:0.#}");
            }
            return Ok(saved);
        }
        catch (InvalidOperationException ex)
        {
            return BadRequest(new { message = ex.Message });
        }
    }

    /// <summary>The grading system: what marks exist and which of them pass.</summary>
    [HttpGet("grading-system")]
    [RequireRegistrarCollegeHeadOrAdmin]
    public async Task<IActionResult> GetGradingSystem() => Ok(await _settings.GetGradingSystemAsync());

    [HttpPut("grading-system")]
    [RequireRegistrarOrAdmin]
    public async Task<IActionResult> SaveGradingSystem([FromBody] SaveGradingSystemDto dto)
    {
        if (this.CallerId() is not { } callerId) return Unauthorized(new { message = "Authentication required." });
        try
        {
            var before = await _settings.GetGradingSystemAsync();
            var saved = await _settings.SaveGradingSystemAsync(dto, callerId);
            if (this.ActivityLog() is { } log)
            {
                await log.LogAsync(callerId, ActivityActions.SettingsChanged,
                    $"Passing grade: {before.PassingGrade:0.0#} -> {saved.PassingGrade:0.0#}. "
                    + "Grades already recorded keep the Passed/Failed remark they were given.");
            }
            return Ok(saved);
        }
        catch (InvalidOperationException ex)
        {
            return BadRequest(new { message = ex.Message });
        }
    }

    /// <summary>
    /// Withholding grades over an unpaid balance is a school policy, not a technical setting.
    /// Reading it is open to the offices that need to explain it; changing it is the
    /// Registrar's or an Admin's, and every change is written to the activity log with a name
    /// against it -- which is the whole point of it being a switch.
    /// </summary>
    [HttpGet("grade-withholding")]
    [RequireRegistrarCollegeHeadOrAdmin]
    public async Task<IActionResult> GetGradeWithholding() => Ok(await _settings.GetGradeWithholdingAsync());

    [HttpPut("grade-withholding")]
    [RequireRegistrarOrAdmin]
    public async Task<IActionResult> SaveGradeWithholding([FromBody] SaveGradeWithholdingDto dto)
    {
        if (this.CallerId() is not { } callerId) return Unauthorized(new { message = "Authentication required." });
        var before = await _settings.GetGradeWithholdingAsync();
        var saved = await _settings.SaveGradeWithholdingAsync(dto, callerId);
        if (this.ActivityLog() is { } log)
        {
            await log.LogAsync(callerId, ActivityActions.SettingsChanged,
                "Withholding grades over an unpaid balance: " +
                $"{(before.WithholdOnUnpaidBalance ? "on" : "off")} -> " +
                $"{(saved.WithholdOnUnpaidBalance ? "on" : "off")}");
        }
        return Ok(saved);
    }

    [HttpGet("deans-list")]
    [RequireRegistrarCollegeHeadOrAdmin]
    public async Task<IActionResult> GetDeansListRules() => Ok(await _settings.GetDeansListRulesAsync());

    [HttpPut("deans-list")]
    [RequireRegistrarOrAdmin]
    public async Task<IActionResult> SaveDeansListRules([FromBody] SaveDeansListRulesDto dto)
    {
        if (this.CallerId() is not { } callerId) return Unauthorized(new { message = "Authentication required." });
        try
        {
            var before = await _settings.GetDeansListRulesAsync();
            var saved = await _settings.SaveDeansListRulesAsync(dto, callerId);
            if (this.ActivityLog() is { } log)
            {
                await log.LogAsync(callerId, ActivityActions.SettingsChanged,
                    $"Dean's list rules: GWA {before.MaxGwa:0.0#} -> {saved.MaxGwa:0.0#}, lowest grade {before.WorstGrade:0.0#} -> {saved.WorstGrade:0.0#}");
            }
            return Ok(saved);
        }
        catch (InvalidOperationException ex)
        {
            return BadRequest(new { message = ex.Message });
        }
    }
}
