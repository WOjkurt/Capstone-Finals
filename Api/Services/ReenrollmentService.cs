using System.Text.Json;
using System.Text.RegularExpressions;
using Api.Auth;
using Api.Common;
using Api.Domain.Enrollment;
using Api.Domain.Grading;
using Api.DTOs.Enrollment;
using Api.DTOs.Reenrollment;
using Microsoft.EntityFrameworkCore;

namespace Api.Services;

public interface IReenrollmentService
{
    /// <summary>Where the student stands for the term open today, with last time's form when they can enroll.</summary>
    Task<ReenrollmentStatusDto> GetStatusAsync(Guid studentId, DateOnly today);

    /// <summary>Saves the enrollment as a Pending application for the Registrar. Returns it with the changed fields.</summary>
    Task<(Guid ApplicationId, string TermLabel, List<string> Changed)> SubmitAsync(Guid studentId, SubmitReenrollmentDto dto, DateOnly today);
}

/// <summary>
/// Old students enrolling again from the Student Portal. Everything is checked here, on the server: the student
/// comes from their sign-in only, the term must be open, they must be cleared for their last term with no holds,
/// and fields they may not change are copied from their record whatever the app sends.
/// </summary>
public partial class ReenrollmentService : IReenrollmentService
{
    private readonly AppDbContext _context;

    public ReenrollmentService(AppDbContext context)
    {
        _context = context;
    }

    /// <summary>Kept from the record: name, birth, sex, LRN and schooling before DBTC change only through the Registrar.</summary>
    public static readonly string[] LockedFields =
    {
        nameof(EnrollmentFormDto.FirstName), nameof(EnrollmentFormDto.MiddleName), nameof(EnrollmentFormDto.LastName),
        nameof(EnrollmentFormDto.Suffix), nameof(EnrollmentFormDto.DateOfBirth), nameof(EnrollmentFormDto.PlaceOfBirth),
        nameof(EnrollmentFormDto.Sex), nameof(EnrollmentFormDto.LRN),
        nameof(EnrollmentFormDto.LastSchoolAttended), nameof(EnrollmentFormDto.SchoolAddress),
        nameof(EnrollmentFormDto.ProgramTrackStrand), nameof(EnrollmentFormDto.YearGraduated),
        nameof(EnrollmentFormDto.PreviousCollege), nameof(EnrollmentFormDto.PreviousCourse),
        nameof(EnrollmentFormDto.PreviousStudentID),
    };

    /// <summary>
    /// The form for a student the office has no form for.
    ///
    /// <para>
    /// Every one of the 279 students on this server was imported from the Registrar's
    /// spreadsheets, never enrolled through this system, so not one of them has an enrollment
    /// form on file. Re-enrollment used to refuse all of them -- "we don't have your enrollment
    /// form" -- which made the feature unusable for the entire student body. They fill it in
    /// themselves instead, starting from the little the record does hold.
    /// </para>
    /// </summary>
    private static EnrollmentFormDto SeedFrom(Domain.IdentityAccess.UserDetails details) => new()
    {
        // What the record holds.
        FirstName = details.Firstname,
        LastName = details.Lastname,
        LRN = details.LRN,
        YearLevel = details.YearLevel ?? 1,

        // What nobody has ever collected. Empty, not absent: these columns are NOT NULL, and ''
        // is how this system already stores "no middle name" and "never went to college".
        MiddleName = string.Empty,
        Suffix = string.Empty,
        PlaceOfBirth = string.Empty,
        Sex = string.Empty,
        CivilStatus = string.Empty,
        Nationality = string.Empty,
        MobileNumber = string.Empty,
        Barangay = string.Empty,
        Province = string.Empty,
        ZipCode = string.Empty,
        LastSchoolAttended = string.Empty,
        SchoolAddress = string.Empty,
        PreviousCollege = string.Empty,
        PreviousCourse = string.Empty,
    };

    /// <summary>
    /// Which of the <see cref="LockedFields"/> are actually the office's to keep.
    ///
    /// <para>
    /// A field is the Registrar's where the record already holds it, and the student's where
    /// nobody has ever collected it. Locking all fifteen on a first form would hand somebody a
    /// page of empty boxes they are not allowed to type in; locking none would let their typing
    /// disagree with the name the office already has on file.
    /// </para>
    /// </summary>
    private static List<string> LockedFor(EnrollmentFormDto seed) =>
        LockedFields.Where(name =>
        {
            var value = typeof(EnrollmentFormDto).GetProperty(name)!.GetValue(seed);
            return value switch
            {
                null => false,
                string text => !string.IsNullOrWhiteSpace(text),
                // A date that was never set reads as 0001-01-01 rather than null, so "has a
                // value" has to mean more than "is not null" -- otherwise an unknown birthday
                // locks itself and then overwrites whatever the student typed with the year 1.
                DateOnly date => date != default,
                DateTime moment => moment != default,
                _ => true,
            };
        }).ToList();

    // Set by the server, so never counted as a change.
    private static readonly string[] SetByServer =
    {
        nameof(EnrollmentFormDto.YearLevel), nameof(EnrollmentFormDto.StudentType), nameof(EnrollmentFormDto.AcademicYear),
        nameof(EnrollmentFormDto.IncomingCourse), nameof(EnrollmentFormDto.CityOfMunicipality), nameof(EnrollmentFormDto.Age),
    };

    private sealed record Situation(
        ReenrollmentStatusDto Status,
        AcademicTerm? Term,
        EnrollmentForm? Source,
        List<Contact> SourceContacts,
        Domain.IdentityAccess.UserDetails? Details);

    public async Task<ReenrollmentStatusDto> GetStatusAsync(Guid studentId, DateOnly today) =>
        (await LookAsync(studentId, today)).Status;

    private async Task<Situation> LookAsync(Guid studentId, DateOnly today)
    {
        ReenrollmentStatusDto status = new() { State = ReenrollmentStates.Closed, LockedFields = LockedFields.ToList() };
        Situation Done(AcademicTerm? term = null, EnrollmentForm? source = null, List<Contact>? contacts = null,
                       Domain.IdentityAccess.UserDetails? details = null) =>
            new(status, term, source, contacts ?? new(), details);

        var started = await _context.AcademicTerms.AsNoTracking()
            .Where(t => t.EnrollmentOpensOn != null && t.EnrollmentClosesOn != null && t.EnrollmentOpensOn <= today)
            .ToListAsync();
        var term = started.Where(t => t.EnrollmentClosesOn >= today).MinBy(t => t.EnrollmentClosesOn);
        if (term == null)
        {
            // Closed, but a student who sent a form in the period that just ended still needs to see
            // where it stands: the Registrar goes on reading them after the last day.
            var ended = started.MaxBy(t => t.EnrollmentClosesOn);
            if (ended != null) await TellSentAsync(status, studentId, ended);
            return Done();
        }

        status.TermId = term.TermID;
        status.TermLabel = TermLabel.Format(term.SchoolYear, term.Semester);
        status.OpensOn = term.EnrollmentOpensOn;
        status.ClosesOn = term.EnrollmentClosesOn;

        var details = await _context.UserDetails.AsNoTracking()
            .Include(d => d.Program)
            .FirstOrDefaultAsync(d => d.UserID == studentId && d.User != null && d.User.Role == RoleUtils.Student);
        if (details == null)
        {
            return NotEligible("We could not find your student record. Please see the Registrar.");
        }
        status.ProgramCode = details.Program?.ProgramCode;
        status.ProgramName = details.Program?.FullName;
        status.CurrentYearLevel = details.YearLevel;

        // Finished students do not enrol again, and nor do students who left. Checked before
        // clearance and holds so they are told the real reason rather than being sent to settle a
        // balance they do not owe.
        if (details.GraduatedOn is { } graduated)
        {
            return NotEligible(
                $"Our records show you graduated on {graduated:MMMM d, yyyy}. "
                + "Please see the Registrar if that is not right.");
        }
        if (details.LeftOn is { } left)
        {
            return NotEligible(
                $"Our records show you left DBTC on {left:MMMM d, yyyy}. "
                + "Please see the Registrar if you are coming back.");
        }

        Situation NotEligible(string reason)
        {
            status.State = ReenrollmentStates.NotEligible;
            status.Reasons.Add(reason);
            return Done(term, details: details);
        }

        if (await TellSentAsync(status, studentId, term)) return Done(term, details: details);

        if (details.ProgramID == null)
        {
            return NotEligible("Your program is not set. Please see the Registrar.");
        }

        bool hasLoadThisTerm = await _context.StudyLoads.AsNoTracking().AnyAsync(sl =>
            sl.UserID == studentId && sl.Class != null && sl.Class.TermID == term.TermID &&
            (sl.LoadStatus == StudyLoadStatus.Enrolled || sl.LoadStatus == StudyLoadStatus.Pending));
        if (hasLoadThisTerm)
        {
            return NotEligible($"You already have a study load for {status.TermLabel}.");
        }

        // The last term the student was enrolled in, before this one.
        var lastTerm = (await _context.StudyLoads.AsNoTracking()
                .Where(sl => sl.UserID == studentId && sl.LoadStatus == StudyLoadStatus.Enrolled &&
                             sl.Class != null && sl.Class.Term != null)
                .Select(sl => sl.Class!.Term!)
                .Distinct()
                .ToListAsync())
            .Where(t => IsBefore(t, term))
            .OrderByDescending(t => t.SchoolYear).ThenByDescending(t => t.Semester)
            .FirstOrDefault();
        if (lastTerm == null)
        {
            return NotEligible("We could not find an earlier term you were enrolled in. Please see the Registrar.");
        }

        var (source, contacts) = await LatestFormAsync(studentId);
        // No form on file is the normal case for a student the office imported rather than
        // enrolled, so it is a form to fill in, not a reason to turn them away.
        var firstForm = source == null;

        var lastLabel = TermLabel.Format(lastTerm.SchoolYear, lastTerm.Semester);
        bool cleared = await _context.GradeClearances.AsNoTracking()
            .AnyAsync(c => c.UserID == studentId && c.TermID == lastTerm.TermID && c.IsCleared);
        if (!cleared) status.Reasons.Add($"You are not yet cleared for {lastLabel}.");

        var holds = await _context.EnrollmentHolds.AsNoTracking()
            .Where(h => h.UserID == studentId && h.RemovedAt == null)
            .Select(h => h.Reason)
            .ToListAsync();
        foreach (var reason in holds.Distinct())
        {
            status.Reasons.Add($"You have a hold: {EnrollmentHoldReasons.Label(reason)}.");
        }

        if (status.Reasons.Count > 0)
        {
            status.Reasons.Add("Please see the Registrar.");
            status.State = ReenrollmentStates.OnHold;
            return Done(term, source, contacts, details);
        }

        int current = details.YearLevel ?? source?.YearLevel ?? 1;
        status.YearLevelChoices = new[] { current, current + 1 }.Where(y => y is >= 1 and <= 5).Distinct().ToList();
        status.State = ReenrollmentStates.Ready;
        status.IsFirstForm = firstForm;
        status.Form = firstForm ? SeedFrom(details) : EnrollmentFormMapping.ToDto(source!);
        status.Form.YearLevel = current;
        if (firstForm)
        {
            // Only what the record actually holds stays the Registrar's.
            status.LockedFields = LockedFor(status.Form);
        }
        status.Contacts = contacts.OrderBy(c => c.RelationType).Select(EnrollmentFormMapping.ToDto).ToList();
        status.FilledFromTerm = firstForm
            ? null
            : await _context.EnrollmentApplications.AsNoTracking()
                .Where(a => a.ApplicationID == source!.ApplicationID && a.Term != null)
                .Select(a => TermLabel.Format(a.Term!.SchoolYear, a.Term.Semester))
                .FirstOrDefaultAsync();
        return Done(term, source, contacts, details);
    }

    /// <summary>
    /// Whether the student already sent an enrollment for this term, writing what became of it on the
    /// status. A rejected one can be sent again, and so can a withdrawn one: a student who withdrew and
    /// changed their mind enrolls again in the same term. They are told what happened to the last one.
    /// </summary>
    private async Task<bool> TellSentAsync(ReenrollmentStatusDto status, Guid studentId, AcademicTerm term)
    {
        var thisTerm = await _context.EnrollmentApplications.AsNoTracking()
            .Where(a => a.StudentUserID == studentId && a.TermID == term.TermID)
            .OrderByDescending(a => a.CreatedAt)
            .ToListAsync();
        if (thisTerm.Count == 0) return false;

        status.TermId = term.TermID;
        status.TermLabel = TermLabel.Format(term.SchoolYear, term.Semester);
        var sent = thisTerm.FirstOrDefault(a =>
            a.Status != EnrollmentApplicationStatus.Rejected && a.Status != EnrollmentApplicationStatus.Withdrawn);
        if (sent == null)
        {
            var last = thisTerm[0];
            status.LastOutcome = EnrollmentApplicationStatus.GetName(last.Status);
            status.LastOutcomeReason = last.Status == EnrollmentApplicationStatus.Rejected ? last.RejectionReason : last.WithdrawnReason;
            status.LastOutcomeAt = last.Status == EnrollmentApplicationStatus.Rejected ? last.RejectedAt : last.WithdrawnAt;
            return false;
        }
        status.State = ReenrollmentStates.Submitted;
        status.SubmittedAt = sent.CreatedAt;
        status.ApplicationStatus = EnrollmentApplicationStatus.GetName(sent.Status);
        return true;
    }

    private static bool IsBefore(AcademicTerm a, AcademicTerm b) =>
        string.CompareOrdinal(a.SchoolYear.Trim(), b.SchoolYear.Trim()) switch
        {
            < 0 => true,
            > 0 => false,
            _ => a.Semester < b.Semester,
        };

    /// <summary>
    /// The student's latest form that the Registrar accepted (or a new student's form). A rejected application,
    /// or a returning one still waiting, is not used.
    /// </summary>
    private async Task<(EnrollmentForm? Form, List<Contact> Contacts)> LatestFormAsync(Guid studentId)
    {
        var form = await _context.EnrollmentForms.AsNoTracking()
            .Where(f => f.Application != null && f.Application.StudentUserID == studentId &&
                        f.Application.Status != EnrollmentApplicationStatus.Rejected &&
                        !(f.Application.IsReturning && f.Application.Status == EnrollmentApplicationStatus.Pending))
            .OrderByDescending(f => f.Application!.CreatedAt)
            .FirstOrDefaultAsync();
        if (form == null) return (null, new());
        var contacts = await _context.Contacts.AsNoTracking().Where(c => c.EnrollmentID == form.EnrollmentID).ToListAsync();
        return (form, contacts);
    }

    public async Task<(Guid ApplicationId, string TermLabel, List<string> Changed)> SubmitAsync(
        Guid studentId, SubmitReenrollmentDto dto, DateOnly today)
    {
        var look = await LookAsync(studentId, today);
        var status = look.Status;
        if (status.State != ReenrollmentStates.Ready)
        {
            throw new InvalidOperationException(status.State switch
            {
                ReenrollmentStates.Closed => "Online enrollment is closed.",
                ReenrollmentStates.Submitted => $"You already sent your enrollment for {status.TermLabel}.",
                _ => string.Join(" ", status.Reasons),
            });
        }
        if (dto.TermId != look.Term!.TermID)
        {
            throw new InvalidOperationException($"Online enrollment is open for {status.TermLabel} only. Please reload the page.");
        }
        if (!dto.Confirmed)
        {
            throw new InvalidOperationException("Please tick \"I checked my information and it is correct\".");
        }
        if (!status.YearLevelChoices.Contains(dto.YearLevel))
        {
            throw new InvalidOperationException(
                $"Year level must be {string.Join(" or ", status.YearLevelChoices)}. The Registrar can change it if needed.");
        }
        var contactTypes = dto.Contacts.Select(c => c.RelationType).ToList();
        if (contactTypes.Any(t => t is < 1 or > 3) || contactTypes.Distinct().Count() != contactTypes.Count)
        {
            throw new InvalidOperationException("Contacts must be one father, one mother and one guardian at most.");
        }

        var source = look.Source;
        var details = look.Details!;
        var program = await _context.AcademicPrograms.AsNoTracking().FirstAsync(p => p.ProgramID == details.ProgramID);

        // A student with no form on file is filling one in for the first time, so what the
        // office "already has" is only what the record holds -- their name, and their LRN if it
        // was imported. The rest is theirs to supply, and must not be overwritten with blanks.
        var firstForm = source == null;
        var kept = firstForm ? SeedFrom(details) : EnrollmentFormMapping.ToDto(source!);
        var lockedNow = firstForm ? LockedFor(kept) : LockedFields.ToList();

        // Start from what the student sent, then put back everything they may not change.
        var form = dto.Form;
        foreach (var name in lockedNow)
        {
            var prop = typeof(EnrollmentFormDto).GetProperty(name)!;
            prop.SetValue(form, prop.GetValue(kept));
        }
        form.YearLevel = dto.YearLevel;
        form.StudentType = 2; // Old student
        form.AcademicYear = look.Term.SchoolYear;
        form.IncomingCourse = program.ProgramCode;
        form.Age = AgeOn(form.DateOfBirth, today) ?? kept.Age;

        // Nothing to have changed from: a first form is not an edit of anything, and comparing
        // it against an empty seed would report every answer as "changed" to the Registrar.
        var changed = firstForm
            ? new List<string>()
            : ChangedFields(kept, form, look.SourceContacts, dto.Contacts);

        await using var transaction = await _context.Database.BeginTransactionAsync();
        try
        {
            var email = await _context.Users.Where(u => u.UserID == studentId).Select(u => u.Email).FirstAsync();
            var response = new EnrollmentResponse
            {
                ResponseID = Guid.NewGuid(),
                Timestamp = DateTime.UtcNow,
                EmailAddress = email,
                IsProcessed = true, // never shown in Form responses
            };
            _context.EnrollmentResponses.Add(response);

            var application = new EnrollmentApplication
            {
                ApplicationID = Guid.NewGuid(),
                ResponseID = response.ResponseID,
                ProgramID = program.ProgramID,
                TermID = look.Term.TermID,
                Status = EnrollmentApplicationStatus.Pending,
                StudentUserID = studentId,
                CreatedByUserID = studentId,
                CreatedAt = DateTime.UtcNow,
                IsReturning = true,
                // No school email here: the address is unique across applications and the
                // student's first application already holds it, so a second re-enrollment was
                // refused as "you already sent your enrollment". The Enrollment list shows the
                // account's email for a row like this, so it does not offer "Add email" either.
                SchoolEmail = null,
                ChangedFields = changed.Count == 0 ? null : Truncate(string.Join(", ", changed), 2000),
            };
            _context.EnrollmentApplications.Add(application);

            var entity = EnrollmentFormMapping.ToEntity(form, application.ApplicationID);
            _context.EnrollmentForms.Add(entity);
            foreach (var c in dto.Contacts)
            {
                _context.Contacts.Add(EnrollmentFormMapping.ToEntity(c, entity.EnrollmentID));
            }

            await _context.SaveChangesAsync();
            await transaction.CommitAsync();
            return (application.ApplicationID, status.TermLabel!, changed);
        }
        catch (DbUpdateException ex) when (IsDuplicateSubmission(ex))
        {
            // The one-application-per-term index caught a second submission at the same moment.
            await transaction.RollbackAsync();
            throw new InvalidOperationException($"You already sent your enrollment for {status.TermLabel}.");
        }
        catch (DbUpdateException)
        {
            // Anything else -- a row-level security policy refusing the insert, a missing grant, a
            // constraint we did not think about -- is NOT a duplicate, and saying "you already sent
            // it" to a student whose enrollment was never saved is worse than saying nothing: the
            // page then reloads to Ready, so they try again and get the same lie forever. This cost
            // a day on 2026-11-28, when RLS refused all four inserts and the student was told their
            // enrollment had been sent. Let it surface as a 500 and land in the log instead.
            await transaction.RollbackAsync();
            throw;
        }
    }

    /// <summary>
    /// True only for the one-application-per-term unique index. PostgreSQL reports a unique
    /// violation as SQLSTATE 23505; the InMemory provider used by most tests throws a bare
    /// DbUpdateException with no inner exception, and the duplicate there is caught earlier by
    /// the Submitted state check, so treating "no inner exception" as a duplicate is wrong.
    /// </summary>
    private static bool IsDuplicateSubmission(DbUpdateException ex) =>
        ex.InnerException is Npgsql.PostgresException { SqlState: "23505", ConstraintName: "UQ_EnrollmentApplications_Student_Term" };

    private static int? AgeOn(DateOnly birth, DateOnly today) => Ages.On(birth, today);

    private static string Truncate(string text, int max) => text.Length <= max ? text : text[..max];

    [GeneratedRegex("(?<=[a-z])(?=[A-Z])")]
    private static partial Regex WordBreak();

    private static readonly Dictionary<string, string> Labels = new()
    {
        [nameof(EnrollmentFormDto.CityMunicipality)] = "City / Municipality",
        [nameof(EnrollmentFormDto.HouseStreet)] = "House / Street",
        [nameof(EnrollmentFormDto.ProvHouseStreet)] = "Provincial House / Street",
        [nameof(EnrollmentFormDto.ProvBarangay)] = "Provincial Barangay",
        [nameof(EnrollmentFormDto.ProvCityMunicipality)] = "Provincial City / Municipality",
        [nameof(EnrollmentFormDto.ProvProvince)] = "Provincial Province",
        [nameof(EnrollmentFormDto.ProvZipCode)] = "Provincial ZIP Code",
        [nameof(EnrollmentFormDto.ZipCode)] = "ZIP Code",
        [nameof(EnrollmentFormDto.FamilyMedicalConditionsSelected)] = "Family Medical Conditions",
    };

    /// <summary>"Mobile Number", "Barangay", "Father"... in form order.</summary>
    public static List<string> ChangedFields(
        EnrollmentFormDto before, EnrollmentFormDto after, List<Contact> contactsBefore, List<ContactDto> contactsAfter)
    {
        var changed = new List<string>();
        foreach (var prop in typeof(EnrollmentFormDto).GetProperties())
        {
            if (LockedFields.Contains(prop.Name) || SetByServer.Contains(prop.Name)) continue;
            if (Same(prop.GetValue(before), prop.GetValue(after))) continue;
            changed.Add(Labels.GetValueOrDefault(prop.Name) ?? WordBreak().Replace(prop.Name, " "));
        }

        foreach (var (type, label) in new[] { (1, "Father"), (2, "Mother"), (3, "Guardian") })
        {
            var old = contactsBefore.FirstOrDefault(c => c.RelationType == type);
            var now = contactsAfter.FirstOrDefault(c => c.RelationType == type);
            if (!Same(old == null ? null : EnrollmentFormMapping.ToDto(old), now)) changed.Add(label);
        }
        return changed;
    }

    private static bool Same(object? a, object? b)
    {
        static string Text(object? v) => v switch
        {
            null => "",
            string s => s.Trim(),
            _ => JsonSerializer.Serialize(v),
        };
        return Text(a) == Text(b) || (IsEmptyList(a) && IsEmptyList(b));
    }

    private static bool IsEmptyList(object? v) => v is null || v is System.Collections.ICollection { Count: 0 } || v is "";
}
