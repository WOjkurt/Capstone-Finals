using Api.Auth;
using Api.Domain.Audit;
using Api.DTOs.Records;
using Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace Api.Controllers;

/// <summary>A student's academic record: curriculum evaluation and the Transcript of Records.</summary>
[ApiController]
[Route("api/student-records")]
[RequireRegistrarCollegeHeadOrAdmin]
public class StudentRecordsController : ControllerBase
{
    private readonly IStudentRecordService _records;

    public StudentRecordsController(IStudentRecordService records)
    {
        _records = records;
    }

    /// <summary>Students → Records check: active students with something still missing (optionally one program).</summary>
    [HttpGet("check")]
    public Task<IActionResult> Check([FromQuery] int? programId) => Run(() => _records.GetRecordsCheckAsync(programId));

    /// <summary>Records → Candidates for graduation: final-year students and what each still needs (optionally one program).</summary>
    [HttpGet("graduation-candidates")]
    public Task<IActionResult> GraduationCandidates([FromQuery] int? programId) => Run(() => _records.GetGraduationCandidatesAsync(programId));

    [HttpGet("{userId:guid}/evaluation")]
    public Task<IActionResult> Evaluation(Guid userId) => Run(() => _records.GetEvaluationAsync(userId));

    [HttpGet("{userId:guid}/transcript")]
    public Task<IActionResult> Transcript(Guid userId) => Run(() => _records.GetTranscriptAsync(userId));

    [HttpGet("{userId:guid}/personal-details")]
    public Task<IActionResult> PersonalDetails(Guid userId) => Run(() => _records.GetPersonalDetailsAsync(userId));

    /// <summary>The student's latest enrollment form, read-only: { application: … } or { application: null }.</summary>
    [HttpGet("{userId:guid}/enrollment-form")]
    public async Task<IActionResult> EnrollmentForm(Guid userId, [FromServices] IEnrollmentService enrollment) =>
        Ok(new { application = await enrollment.GetLatestFormForStudentAsync(userId) });

    [HttpPut("{userId:guid}/personal-details")]
    [RequireRegistrarOrAdmin]
    public async Task<IActionResult> UpdatePersonalDetails(Guid userId, [FromBody] UpdatePersonalDetailsDto dto)
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var userIdObj) || userIdObj is not Guid callerId)
        {
            return Unauthorized(new { message = "Authentication required." });
        }
        var log = this.ActivityLog();
        Api.DTOs.Records.PersonalDetailsDto? before = null;
        if (log != null)
        {
            try { before = await _records.GetPersonalDetailsAsync(userId); }
            catch (KeyNotFoundException) { }
        }
        var result = await Run(() => _records.UpdatePersonalDetailsAsync(userId, dto, callerId));
        if (result is OkObjectResult { Value: Api.DTOs.Records.PersonalDetailsDto after } && log != null)
        {
            var renamed = before != null && (before.Firstname != after.Firstname || before.Lastname != after.Lastname)
                ? $"; name {before.Firstname} {before.Lastname} -> {after.Firstname} {after.Lastname}" : "";
            await log.LogAsync(callerId, ActivityActions.PersonalDetailsUpdated, "Updated personal details for the records" + renamed, userId);
        }
        return result;
    }

    public class SetSexDto
    {
        public string Sex { get; set; } = string.Empty;
    }

    /// <summary>Sets only the student's sex, e.g. from the "Fill in missing sex" list.</summary>
    [HttpPut("{userId:guid}/sex")]
    [RequireRegistrarOrAdmin]
    public async Task<IActionResult> SetSex(Guid userId, [FromBody] SetSexDto dto)
    {
        if (!HttpContext.Items.TryGetValue("user_id", out var userIdObj) || userIdObj is not Guid callerId)
        {
            return Unauthorized(new { message = "Authentication required." });
        }
        var result = await Run(async () =>
        {
            await _records.SetSexAsync(userId, dto.Sex, callerId);
            return new { saved = true };
        });
        var log = this.ActivityLog();
        if (result is OkObjectResult && log != null)
        {
            await log.LogAsync(callerId, ActivityActions.PersonalDetailsUpdated, $"Set sex to {dto.Sex.Trim()}", userId);
        }
        return result;
    }

    /// <summary>Irregular students and their progress back to regular (6 units of back majors).</summary>
    [HttpGet("irregular")]
    public Task<IActionResult> Irregular() => Run(() => _records.GetIrregularStudentsAsync());

    /// <summary>Moves the student to another program (logged). Their subjects and grades stay on record.</summary>
    [HttpPost("{userId:guid}/shift")]
    [RequireRegistrarOrAdmin]
    public async Task<IActionResult> Shift(Guid userId, [FromBody] ShiftProgramDto dto)
    {
        var result = await Run(() => _records.ShiftProgramAsync(userId, dto));
        var log = this.ActivityLog();
        if (result is OkObjectResult ok && ok.Value is ShiftResultDto shift && log != null)
        {
            await log.LogAsync(this.CallerId(), ActivityActions.ProgramShifted,
                $"Shifted from {shift.FromProgramCode ?? "no program"} to {shift.ProgramCode}: {dto.Reason.Trim()}", userId);
        }
        return result;
    }

    /// <summary>Every subject taken, with or without a grade (residency record and grade sheet).</summary>
    [HttpGet("{userId:guid}/grades")]
    public Task<IActionResult> Grades(Guid userId) => Run(() => _records.GetGradeRowsAsync(userId));

    [HttpGet("{userId:guid}/previous-program-subjects")]
    public Task<IActionResult> PreviousProgramSubjects(Guid userId) => Run(() => _records.GetPreviousProgramSubjectsAsync(userId));

    [HttpGet("{userId:guid}/standing")]
    public Task<IActionResult> Standing(Guid userId) => Run(() => _records.GetStandingAsync(userId));

    /// <summary>Marks the student regular or irregular (logged).</summary>
    [HttpPut("{userId:guid}/standing")]
    [RequireRegistrarOrAdmin]
    public async Task<IActionResult> SetStanding(Guid userId, [FromBody] SetStandingDto dto)
    {
        var result = await Run(() => _records.SetStandingAsync(userId, dto.IsRegular));
        var log = this.ActivityLog();
        if (result is OkObjectResult ok && ok.Value is StandingDto standing && log != null)
        {
            await log.LogAsync(this.CallerId(), ActivityActions.StandingChanged,
                standing.IsRegular
                    ? $"Marked regular ({standing.BackMajorUnitsPassed:0.#} back major units passed)"
                    : "Marked irregular",
                userId);
        }
        return result;
    }

    /// <summary>Whether this student has been marked graduated.</summary>
    [HttpGet("{userId:guid}/graduation")]
    [RequireRegistrarCollegeHeadOrAdmin]
    public async Task<IActionResult> GetGraduation(Guid userId) => await Run(() => _records.GetGraduationAsync(userId));

    /// <summary>
    /// Marks a student graduated, or takes the mark off. Graduating does not disable the account:
    /// they still sign in for their grades and their documents. What stops is being counted as a
    /// student the school is still teaching -- promotion, the candidate list, the irregular list
    /// and online re-enrollment all pass them by.
    /// </summary>
    [HttpPut("{userId:guid}/graduation")]
    [RequireRegistrarOrAdmin]
    public async Task<IActionResult> SetGraduation(Guid userId, [FromBody] SetGraduatedDto dto)
    {
        if (this.CallerId() is not { } callerId) return Unauthorized(new { message = "Authentication required." });
        var result = await Run(() => _records.SetGraduatedAsync(userId, dto.GraduatedOn, callerId));
        if (result is OkObjectResult ok && ok.Value is GraduationDto g && this.ActivityLog() is { } log)
        {
            await log.LogAsync(callerId,
                g.HasGraduated ? ActivityActions.StudentGraduated : ActivityActions.GraduationUndone,
                g.HasGraduated
                    ? $"Marked graduated on {g.GraduatedOn:MMMM d, yyyy}" + (g.ProgramName is { } p ? $" ({p})" : "")
                    : "Graduation mark removed",
                userId);
        }
        return result;
    }

    /// <summary>Whether this student has left, when, and what still stands against them.</summary>
    [HttpGet("{userId:guid}/departure")]
    [RequireRegistrarCollegeHeadOrAdmin]
    public async Task<IActionResult> GetDeparture(Guid userId) => await Run(() => _records.GetDepartureAsync(userId));

    /// <summary>
    /// Marks a student as having left before finishing, or takes the mark off. Like graduating,
    /// it does not disable the account: a transferee still needs their records, and the school
    /// they are going to will ask for them.
    /// </summary>
    [HttpPut("{userId:guid}/departure")]
    [RequireRegistrarOrAdmin]
    public async Task<IActionResult> SetDeparture(Guid userId, [FromBody] SetDepartureDto dto)
    {
        if (this.CallerId() is not { } callerId) return Unauthorized(new { message = "Authentication required." });
        var result = await Run(() => _records.SetDepartureAsync(userId, dto, callerId));
        if (result is OkObjectResult ok && ok.Value is DepartureDto d && this.ActivityLog() is { } log)
        {
            await log.LogAsync(callerId,
                d.HasLeft ? ActivityActions.StudentLeft : ActivityActions.DepartureUndone,
                d.HasLeft
                    ? $"Marked as left on {d.LeftOn:MMMM d, yyyy}: {d.ReasonLabel}"
                        + (d.LeftFor is { } to ? $" ({to})" : "")
                    : "Leaving mark removed",
                userId);
        }
        return result;
    }

    private async Task<IActionResult> Run<T>(Func<Task<T>> read)
    {
        try
        {
            return Ok(await read());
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
}
