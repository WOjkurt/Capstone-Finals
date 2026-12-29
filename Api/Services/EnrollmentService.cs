using System.Text.Json;
using System.Text.Json.Nodes;
using Api.Domain.Enrollment;
using Api.Domain.IdentityAccess;
using Api.DTOs.Enrollment;
using Api.Repositories;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;
using Api.Constants;
using Api.Common;
using Api.Auth;
using Api.Domain.Audit;
using Api.Services.Mail;
using Microsoft.Extensions.Configuration;
using Microsoft.EntityFrameworkCore.Storage;

namespace Api.Services;

public class EnrollmentService : IEnrollmentService
{
    private readonly AppDbContext _context;
    private readonly IEnrollmentResponseRepository _responseRepository;
    private readonly IEnrollmentApplicationRepository _applicationRepository;
    private readonly IEnrollmentFormRepository _formRepository;
    private readonly IContactRepository _contactRepository;
    private readonly IUserDetailsRepository _userDetailsRepository;
    private readonly IUserRepository _userRepository;
    private readonly ILogger<EnrollmentService> _logger;
    private readonly IConfiguration? _configuration;
    private readonly ISchoolMailer? _mailer;
    private readonly IActivityLogService? _activityLog;

    public EnrollmentService(
        AppDbContext context,
        IEnrollmentResponseRepository responseRepository,
        IEnrollmentApplicationRepository applicationRepository,
        IEnrollmentFormRepository formRepository,
        IContactRepository contactRepository,
        IUserDetailsRepository userDetailsRepository,
        IUserRepository userRepository,
        ILogger<EnrollmentService> logger,
        IConfiguration? configuration = null,
        ISchoolMailer? mailer = null,
        IActivityLogService? activityLog = null)
    {
        _context = context;
        _responseRepository = responseRepository;
        _applicationRepository = applicationRepository;
        _formRepository = formRepository;
        _contactRepository = contactRepository;
        _userDetailsRepository = userDetailsRepository;
        _userRepository = userRepository;
        _logger = logger;
        _configuration = configuration;
        _mailer = mailer;
        _activityLog = activityLog;
    }

    /// <summary>
    /// The address an applicant can actually read. They have no school email until the Registrar
    /// issues one, so everything the school tells them before that goes to the personal address
    /// they applied with, which is the one on their original response.
    /// </summary>
    private async Task<string?> PersonalEmailAsync(Guid responseId)
    {
        var response = await _responseRepository.GetByIdAsync(responseId);
        return string.IsNullOrWhiteSpace(response?.EmailAddress) ? null : response!.EmailAddress;
    }

    /// <summary>
    /// Tells an applicant something, and never lets the telling break what it is announcing: an
    /// approved application stays approved whether or not the mail server was reachable.
    /// </summary>
    private async Task NotifyAsync(Guid responseId, (string Subject, string Body) notice,
        Guid applicationId, Guid actorId, Guid? studentId)
    {
        if (_mailer == null) return;
        try
        {
            var to = await PersonalEmailAsync(responseId);
            if (to == null)
            {
                _logger.LogWarning("No personal email on the response, so no notice was sent. ApplicationID={ApplicationId}", applicationId);
                await RecordAsync(actorId, studentId,
                    $"\"{notice.Subject}\" was not sent: the application has no personal email address on it");
                return;
            }

            if (await _mailer.SendAsync(to, notice.Subject, notice.Body))
            {
                _logger.LogInformation("Emailed a notice to the applicant. ApplicationID={ApplicationId}", applicationId);
                await RecordAsync(actorId, studentId, $"Emailed {to}: \"{notice.Subject}\"");
            }
            else
            {
                _logger.LogWarning("Could not email the applicant; tell them another way. ApplicationID={ApplicationId}", applicationId);
                await RecordAsync(actorId, studentId,
                    $"Could not email {to}: \"{notice.Subject}\" — tell them another way");
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Sending a notice failed. ApplicationID={ApplicationId}", applicationId);
            await RecordAsync(actorId, studentId, $"Could not email the applicant: \"{notice.Subject}\"");
        }
    }

    /// <summary>
    /// Puts the outcome where the Registrar can see it. The address is named on purpose: the
    /// entry exists so somebody can tell whether an applicant was reached, and a typo in the
    /// address is the usual reason they were not. It is the same address the Registrar reads off
    /// the response screen, unlike the server log, which has a different audience and leaves it out.
    ///
    /// Logging never breaks the thing it describes, so a failure here is swallowed too: an
    /// applicant who has been emailed stays emailed whether or not the entry was written.
    /// </summary>
    private async Task RecordAsync(Guid actorId, Guid? studentId, string summary)
    {
        if (_activityLog == null) return;
        try
        {
            await _activityLog.LogAsync(actorId, ActivityActions.ApplicantNotified, summary, studentId);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Could not record that an applicant was notified.");
        }
    }

    public async Task<Guid> CreateResponseAsync(CreateEnrollmentResponseDto dto)
    {
        var formData = dto.Form ?? new ResponseFormDataDto();

        // Extract contacts: prefer dto.Contacts, fallback to dto.Form?.Contacts
        var contacts = dto.Contacts.Count > 0 
            ? dto.Contacts 
            : (formData.Contacts ?? []);

        var responseData = new ResponseDataDto
        {
            Form = formData,
            Contacts = contacts
        };

        SanitizeWebhookPayload(responseData);

        // Serialize the applicant's form submission to jsonb.
        // Round-trip via JsonSerializer so Npgsql receives a proper JsonDocument.
        var jsonOptions = new JsonSerializerOptions
        {
            PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
            WriteIndented = false
        };
        var dataJson = JsonSerializer.Serialize(responseData, jsonOptions);

        // Google can deliver the same submission twice. A corrected form has different answers and is
        // kept, and so is a repeat of a form the Registrar has already dealt with.
        var duplicateId = await FindDuplicateResponseAsync(dto.EmailAddress, dataJson);
        if (duplicateId.HasValue)
        {
            _logger.LogInformation("Ignored a repeated enrollment form submission. ResponseID={ResponseId}", duplicateId);
            return duplicateId.Value;
        }

        var response = new EnrollmentResponse
        {
            ResponseID = Guid.NewGuid(),
            EmailAddress = dto.EmailAddress,
            IsProcessed = false,
            Timestamp = DateTime.UtcNow,
            Data = JsonDocument.Parse(dataJson)
        };

        await _responseRepository.AddAsync(response);
        return response.ResponseID;
    }

    private async Task<Guid?> FindDuplicateResponseAsync(string email, string dataJson)
    {
        var since = DateTime.UtcNow.AddHours(-24);
        var normalizedEmail = email.ToLower();
        var recent = await _context.EnrollmentResponses
            .AsNoTracking()
            // Only a form still waiting: a rejected applicant who sends the same answers again is
            // applying again, and got the old reference while the Registrar saw nothing.
            .Where(r => r.EmailAddress.ToLower() == normalizedEmail && r.Timestamp >= since && !r.IsProcessed)
            .ToListAsync();

        // Compared as JSON because Postgres stores the keys in a different order.
        var incoming = JsonNode.Parse(dataJson);
        return recent
            .Where(r => r.Data != null && JsonNode.DeepEquals(JsonNode.Parse(r.Data.RootElement.GetRawText()), incoming))
            .Select(r => (Guid?)r.ResponseID)
            .FirstOrDefault();
    }

    private void SanitizeWebhookPayload(ResponseDataDto responseData)
    {
        string? Truncate(string? value, int maxLen, string fieldName)
        {
            // Postgres cannot store the character U+0000, and answered it with a 500.
            value = value?.Replace("\0", "");
            if (string.IsNullOrWhiteSpace(value)) return null;
            var trimmed = value.Trim();
            if (trimmed.Length > maxLen)
            {
                _logger.LogWarning("Webhook payload field '{FieldName}' exceeded max length {MaxLength} (was {ActualLength}). Truncating silently.", fieldName, maxLen, trimmed.Length);
                return trimmed.Substring(0, maxLen);
            }
            return trimmed;
        }

        // The Registrar reviews the same plain spelling that will be saved.
        string? Name(string? value, int maxLen, string fieldName) =>
            Truncate(value is null ? null : PersonNameText.Plain(value), maxLen, fieldName);

        var f = responseData.Form;
        if (f != null)
        {
            f.FirstName = Name(f.FirstName, ValidationConstants.NameMax, nameof(f.FirstName)) ?? string.Empty;
            f.MiddleName = Name(f.MiddleName, ValidationConstants.ShortMax, nameof(f.MiddleName));
            f.LastName = Name(f.LastName, ValidationConstants.NameMax, nameof(f.LastName)) ?? string.Empty;
            f.Suffix = Name(f.Suffix, ValidationConstants.ShortMax, nameof(f.Suffix));
            f.DateOfBirth = Truncate(f.DateOfBirth, ValidationConstants.DateStringMax, nameof(f.DateOfBirth));
            f.PlaceOfBirth = Truncate(f.PlaceOfBirth, ValidationConstants.AddressMax, nameof(f.PlaceOfBirth));
            f.Sex = Truncate(f.Sex, ValidationConstants.ShortMax, nameof(f.Sex));
            f.CivilStatus = Truncate(f.CivilStatus, ValidationConstants.ShortMax, nameof(f.CivilStatus));
            f.Nationality = Truncate(f.Nationality, ValidationConstants.ShortMax, nameof(f.Nationality));
            f.Gender = Truncate(f.Gender, ValidationConstants.ShortMax, nameof(f.Gender));
            f.BloodType = Truncate(f.BloodType, ValidationConstants.ShortMax, nameof(f.BloodType));
            f.Religion = Truncate(f.Religion, ValidationConstants.ShortMax, nameof(f.Religion));
            f.FacebookName = Truncate(f.FacebookName, ValidationConstants.NameMax, nameof(f.FacebookName));
            f.MobileNumber = Truncate(PhoneAndZip.CleanPhone(f.MobileNumber), ValidationConstants.PhoneMax, nameof(f.MobileNumber));
            f.HouseStreet = Truncate(f.HouseStreet, ValidationConstants.LongAddressMax, nameof(f.HouseStreet));
            f.Barangay = Truncate(f.Barangay, ValidationConstants.AddressMax, nameof(f.Barangay));
            f.CityOfMunicipality = Truncate(f.CityOfMunicipality, ValidationConstants.AddressMax, nameof(f.CityOfMunicipality));
            f.Province = Truncate(f.Province, ValidationConstants.AddressMax, nameof(f.Province));
            f.ZipCode = Truncate(PhoneAndZip.CleanZip(f.ZipCode), ValidationConstants.ZipCodeMax, nameof(f.ZipCode));
            f.ProvHouseStreet = Truncate(f.ProvHouseStreet, ValidationConstants.AddressMax, nameof(f.ProvHouseStreet));
            f.ProvBarangay = Truncate(f.ProvBarangay, ValidationConstants.AddressMax, nameof(f.ProvBarangay));
            f.ProvCityMunicipality = Truncate(f.ProvCityMunicipality, ValidationConstants.AddressMax, nameof(f.ProvCityMunicipality));
            f.ProvProvince = Truncate(f.ProvProvince, ValidationConstants.AddressMax, nameof(f.ProvProvince));
            f.ProvZipCode = Truncate(PhoneAndZip.CleanZip(f.ProvZipCode), ValidationConstants.ZipCodeMax, nameof(f.ProvZipCode));
            f.LastSchoolAttended = Truncate(f.LastSchoolAttended, ValidationConstants.LongAddressMax, nameof(f.LastSchoolAttended));
            f.SchoolAddress = Truncate(f.SchoolAddress, ValidationConstants.LongAddressMax, nameof(f.SchoolAddress));
            f.ProgramTrackStrand = Truncate(f.ProgramTrackStrand, ValidationConstants.AddressMax, nameof(f.ProgramTrackStrand));
            f.YearGraduated = Truncate(f.YearGraduated, ValidationConstants.DateStringMax, nameof(f.YearGraduated));
            f.PreviousCollege = Truncate(f.PreviousCollege, ValidationConstants.AddressMax, nameof(f.PreviousCollege));
            f.PreviousCourse = Truncate(f.PreviousCourse, ValidationConstants.AddressMax, nameof(f.PreviousCourse));
            var lrnResult = LrnHelper.Normalize(f.LRN);
            if (lrnResult.IsValid && lrnResult.Lrn != null)
            {
                f.LRN = lrnResult.Lrn;
            }
            else
            {
                f.LRN = Truncate(f.LRN, ValidationConstants.ShortMax, nameof(f.LRN));
            }
            f.AcademicYear = Truncate(f.AcademicYear, ValidationConstants.DateStringMax, nameof(f.AcademicYear));
            f.IncomingCourse = Truncate(f.IncomingCourse, ValidationConstants.AddressMax, nameof(f.IncomingCourse));
            f.PreviousStudentID = Truncate(f.PreviousStudentID, ValidationConstants.ShortMax, nameof(f.PreviousStudentID));
            f.IntendedProgramCode = Truncate(f.IntendedProgramCode, ValidationConstants.ShortMax, nameof(f.IntendedProgramCode));
            f.BirthOrder = Truncate(f.BirthOrder, ValidationConstants.ShortMax, nameof(f.BirthOrder));
            f.FamilyStatus = Truncate(f.FamilyStatus, ValidationConstants.ShortMax, nameof(f.FamilyStatus));
            f.FamilyMedicalConditionsNotes = Truncate(f.FamilyMedicalConditionsNotes, ValidationConstants.NotesMax, nameof(f.FamilyMedicalConditionsNotes));
            f.OngoingMedications = Truncate(f.OngoingMedications, ValidationConstants.NotesMax, nameof(f.OngoingMedications));
            f.DevelopmentalConditions = Truncate(f.DevelopmentalConditions, ValidationConstants.NotesMax, nameof(f.DevelopmentalConditions));
            f.OtherMedicalDiagnosis = Truncate(f.OtherMedicalDiagnosis, ValidationConstants.NotesMax, nameof(f.OtherMedicalDiagnosis));

            void TruncateList(List<string>? list, int maxLen, string listName)
            {
                if (list == null) return;
                for (int i = 0; i < list.Count; i++)
                {
                    list[i] = Truncate(list[i], maxLen, $"{listName}[{i}]") ?? string.Empty;
                }
            }

            TruncateList(f.PresentMedicalConditions, ValidationConstants.NameMax, nameof(f.PresentMedicalConditions));
            TruncateList(f.PastMedicalHistory, ValidationConstants.NameMax, nameof(f.PastMedicalHistory));
            TruncateList(f.ImmunizationHistory, ValidationConstants.NameMax, nameof(f.ImmunizationHistory));
        }

        foreach (var c in responseData.Contacts)
        {
            c.FirstName = Name(c.FirstName, ValidationConstants.NameMax, nameof(c.FirstName)) ?? string.Empty;
            c.MiddleName = Name(c.MiddleName, ValidationConstants.NameMax, nameof(c.MiddleName));
            c.LastName = Name(c.LastName, ValidationConstants.NameMax, nameof(c.LastName)) ?? string.Empty;
            c.Occupation = Truncate(c.Occupation, ValidationConstants.AddressMax, nameof(c.Occupation));
            c.ContactNo = Truncate(PhoneAndZip.CleanPhone(c.ContactNo), ValidationConstants.PhoneMax, nameof(c.ContactNo)) ?? string.Empty;
            c.Email = Truncate(c.Email, 320, nameof(c.Email));
            c.DateOfBirth = Truncate(c.DateOfBirth, ValidationConstants.DateStringMax, nameof(c.DateOfBirth));
            c.Workplace = Truncate(c.Workplace, ValidationConstants.AddressMax, nameof(c.Workplace));
            c.FacebookAccount = Truncate(c.FacebookAccount, ValidationConstants.NameMax, nameof(c.FacebookAccount));
            c.GuardianRelationshipDescription = Truncate(c.GuardianRelationshipDescription, ValidationConstants.AddressMax, nameof(c.GuardianRelationshipDescription));
            
            // Also apply fallback deserializers manually if needed, though they happen on property set.
        }
    }

    public async Task<List<EnrollmentResponseDto>> GetUnprocessedResponsesAsync()
    {
        var responses = await _responseRepository.GetUnprocessedAsync();
        return responses.Select(r => new EnrollmentResponseDto
        {
            ResponseID = r.ResponseID,
            Timestamp = r.Timestamp,
            EmailAddress = r.EmailAddress,
            IsProcessed = r.IsProcessed,
            Data = DeserializeData(r.Data)
        }).ToList();
    }

    /// <summary>
    /// Returns a single enrollment response by ID, including its parsed form data.
    /// Used by the Registrar to pre-fill the review form before processing.
    /// </summary>
    public async Task<EnrollmentResponseDto?> GetResponseByIdAsync(Guid responseId)
    {
        var response = await _responseRepository.GetByIdAsync(responseId);
        if (response == null) return null;

        return new EnrollmentResponseDto
        {
            ResponseID = response.ResponseID,
            Timestamp = response.Timestamp,
            EmailAddress = response.EmailAddress,
            IsProcessed = response.IsProcessed,
            Data = DeserializeData(response.Data)
        };
    }

    /// <summary>
    /// Deserializes the stored JsonDocument back into a ResponseDataDto.
    /// Returns null if the column is null (responses created before Data was introduced).
    /// </summary>
    private static ResponseDataDto? DeserializeData(JsonDocument? doc)
    {
        if (doc == null) return null;
        var options = new JsonSerializerOptions { PropertyNameCaseInsensitive = true };

        // Handle case where doc has a root "form" / "Form" wrapper
        if (doc.RootElement.ValueKind == JsonValueKind.Object &&
            (doc.RootElement.TryGetProperty("form", out _) || doc.RootElement.TryGetProperty("Form", out _)))
        {
            return JsonSerializer.Deserialize<ResponseDataDto>(doc.RootElement.GetRawText(), options);
        }

        // Backward-compatibility if stored flat
        var flatForm = JsonSerializer.Deserialize<ResponseFormDataDto>(doc.RootElement.GetRawText(), options);
        var contacts = flatForm?.Contacts ?? [];
        return new ResponseDataDto
        {
            Form = flatForm,
            Contacts = contacts
        };
    }

    public async Task<Guid> CreateApplicationAsync(CreateEnrollmentApplicationDto dto, Guid createdByUserId)
    {
        // An LRN that is not 12 digits used to be left out of the saved form without a word.
        var lrn = LrnHelper.Normalize(dto.Form.LRN);
        if (!lrn.IsValid)
        {
            throw new InvalidOperationException($"{lrn.ErrorMessage} Correct it, or leave it empty.");
        }

        // Two staff processing one form at the same moment both saw it unprocessed and both made
        // an application. The form's row is now locked until this one is saved, and read afresh.
        await using var transaction = await _context.Database.BeginTransactionAsync();
        if (_context.Database.IsNpgsql())
        {
            await _context.Database.ExecuteSqlInterpolatedAsync(
                $"SELECT 1 FROM \"EnrollmentResponses\" WHERE \"ResponseID\" = {dto.ResponseID} FOR UPDATE");
        }
        var response = await _responseRepository.GetByIdAsync(dto.ResponseID);
        if (response == null)
        {
            throw new KeyNotFoundException($"EnrollmentResponse with ID '{dto.ResponseID}' was not found.");
        }
        if (_context.Database.IsNpgsql()) await _context.Entry(response).ReloadAsync();
        if (response.IsProcessed)
        {
            throw new InvalidOperationException("This form has already been processed, maybe by someone else just now. Refresh the list.");
        }

        try
        {
            var application = new EnrollmentApplication
            {
                ApplicationID = Guid.NewGuid(),
                ResponseID = dto.ResponseID,
                ProgramID = dto.ProgramID,
                TermID = dto.TermID,
                Status = EnrollmentApplicationStatus.Pending, // 1 = Pending
                CreatedByUserID = createdByUserId,
                CreatedAt = DateTime.UtcNow,
                ApplicantFirstname = dto.Form.FirstName,
                ApplicantLastname = dto.Form.LastName
            };
            await _applicationRepository.AddAsync(application);

            var form = EnrollmentFormMapping.ToEntity(dto.Form, application.ApplicationID);
            await _formRepository.AddAsync(form);

            if (dto.Contacts != null && dto.Contacts.Count > 0)
            {
                foreach (var cDto in dto.Contacts)
                {
                    var contact = EnrollmentFormMapping.ToEntity(cDto, form.EnrollmentID);
                    await _contactRepository.AddAsync(contact);
                }
            }

            response.IsProcessed = true;
            await _responseRepository.UpdateAsync(response);

            await transaction.CommitAsync();
            return application.ApplicationID;
        }
        catch
        {
            await transaction.RollbackAsync();
            throw;
        }
    }

    /// <summary>
    /// Two staff acting on one application at the same moment take turns. The row is locked until
    /// the action is saved, and the second reads it afresh, so it sees that the first has already
    /// approved, rejected or withdrawn it instead of overwriting that (the last save used to win,
    /// so an applicant could be emailed "accepted" and end up rejected). On the in-memory test
    /// database there is no lock and no transaction.
    /// </summary>
    private static string Truncate(string text, int max) => text.Length <= max ? text : text[..max];

    private async Task<(EnrollmentApplication? Application, IDbContextTransaction? Turn)> LockApplicationAsync(Guid applicationId)
    {
        IDbContextTransaction? turn = null;
        if (_context.Database.IsNpgsql() && _context.Database.CurrentTransaction == null)
        {
            turn = await _context.Database.BeginTransactionAsync();
            await _context.Database.ExecuteSqlInterpolatedAsync(
                $"SELECT 1 FROM \"EnrollmentApplications\" WHERE \"ApplicationID\" = {applicationId} FOR UPDATE");
        }
        var application = await _applicationRepository.GetByIdAsync(applicationId);
        if (application != null && turn != null) await _context.Entry(application).ReloadAsync();
        return (application, turn);
    }

    /// <summary>
    /// Approves the enrollment. This is what opens the login for a new applicant, so it needs the
    /// enrollment fee, or a written reason, first (Kurt, 2026-12-15).
    /// </summary>
    public async Task ApproveApplicationAsync(
        Guid applicationId, Guid reviewedByUserId, int? yearLevelOverride = null, string? unpaidFeeReason = null)
    {
        var (application, turn) = await LockApplicationAsync(applicationId);
        await using var _ = turn;
        if (application == null)
        {
            throw new KeyNotFoundException($"EnrollmentApplication with ID '{applicationId}' was not found.");
        }

        if (application.Status != EnrollmentApplicationStatus.Pending) // 1 = Pending
        {
            throw new InvalidOperationException($"Application cannot be approved because its current status is not Pending (Status: {application.Status}).");
        }

        await RequireFeeOrReasonAsync(application, unpaidFeeReason);

        // If the registrar provides a YearLevel override, write it directly onto the form
        // so LinkAccountAsync always has a single source of truth: the form.
        if (yearLevelOverride.HasValue)
        {
            var form = await _formRepository.GetByApplicationIdAsync(applicationId);
            if (form != null)
            {
                form.YearLevel = yearLevelOverride.Value;
                await _formRepository.UpdateAsync(form);
            }
        }

        application.ReviewedByUserID = reviewedByUserId;

        // A returning student already has an account and a profile: there is no login to create, so the
        // application goes straight to Active and their year level follows the approved form.
        if (application.IsReturning && application.StudentUserID is { } studentId)
        {
            var form = await _formRepository.GetByApplicationIdAsync(applicationId);
            var details = await _userDetailsRepository.GetByUserIdAsync(studentId);
            if (details != null && form != null && form.YearLevel is >= 1 and <= 5)
            {
                details.YearLevel = form.YearLevel;
                await _userDetailsRepository.UpdateAsync(details);
            }
            application.Status = EnrollmentApplicationStatus.Active;
            await _applicationRepository.UpdateAsync(application);
            if (turn != null) await turn.CommitAsync();
            return;
        }

        application.Status = EnrollmentApplicationStatus.Approved; // 2 = Approved
        await _applicationRepository.UpdateAsync(application);
        if (turn != null) await turn.CommitAsync();

        // A returning student never reaches here: they already have an account and a school
        // email, and the branch above sent them straight to Active.
        var approvedForm = await _formRepository.GetByApplicationIdAsync(applicationId);
        await NotifyAsync(application.ResponseID,
            EnrollmentNotices.Accepted(approvedForm?.FirstName, approvedForm?.AcademicYear, application.SchoolEmail),
            applicationId, reviewedByUserId, application.StudentUserID);
    }

    public async Task RejectApplicationAsync(Guid applicationId, Guid reviewedByUserId, string? reason)
    {
        var (application, turn) = await LockApplicationAsync(applicationId);
        await using var _ = turn;
        if (application == null)
        {
            throw new KeyNotFoundException($"EnrollmentApplication with ID '{applicationId}' was not found.");
        }

        if (application.Status != EnrollmentApplicationStatus.Pending) // 1 = Pending
        {
            throw new InvalidOperationException($"Application cannot be rejected because its current status is not Pending (Status: {application.Status}).");
        }

        // UAT-005: a rejection without a reason cannot be explained to the applicant later.
        var trimmed = reason?.Trim();
        if (string.IsNullOrEmpty(trimmed))
        {
            throw new InvalidOperationException("Give a reason for rejecting this application.");
        }
        if (trimmed.Length > 1000)
        {
            throw new InvalidOperationException("The reason is too long. Keep it under 1000 characters.");
        }

        application.Status = EnrollmentApplicationStatus.Rejected; // 3 = Rejected
        application.ReviewedByUserID = reviewedByUserId;
        application.RejectedAt = DateTime.UtcNow;
        application.RejectionReason = trimmed;
        await _applicationRepository.UpdateAsync(application);
        if (turn != null) await turn.CommitAsync();
    }

    public async Task<EnrollmentApplicationResponseDto> LinkAccountAsync(Guid applicationId, string email, Guid reviewedByUserId)
    {
        var (application, turn) = await LockApplicationAsync(applicationId);
        await using var _ = turn;
        if (application == null)
        {
            throw new KeyNotFoundException($"EnrollmentApplication with ID '{applicationId}' was not found.");
        }

        if (application.Status != EnrollmentApplicationStatus.Approved) // 2 = Approved
        {
            throw new InvalidOperationException($"Application cannot be linked because its current status is not Approved (Status: {application.Status}).");
        }

        // The login is the school email issued on this application, and nothing else: any account
        // with no profile used to do, a staff member's or another applicant's included.
        var wanted = email.Trim().ToLowerInvariant();
        if (!string.IsNullOrWhiteSpace(application.SchoolEmail) &&
            !string.Equals(application.SchoolEmail.Trim(), wanted, StringComparison.OrdinalIgnoreCase))
        {
            throw new InvalidOperationException(
                $"This application's school email is {application.SchoolEmail}. Create the login with that address.");
        }

        var user = await _userRepository.GetByEmailAsync(wanted);
        if (user == null)
        {
            throw new InvalidOperationException("No account found for this email. The student must log in at least once before linking.");
        }
        if (user.Role != RoleUtils.Student)
        {
            throw new InvalidOperationException("That email belongs to a staff account, not a student.");
        }
        if (await _context.EnrollmentApplications.AnyAsync(a => a.StudentUserID == user.UserID && a.ApplicationID != applicationId))
        {
            throw new InvalidOperationException("That account already belongs to another application.");
        }

        var existingUserDetails = await _userDetailsRepository.GetByUserIdAsync(user.UserID);
        if (existingUserDetails != null)
        {
            throw new InvalidOperationException($"A student profile (UserDetails) already exists for user account '{email}'.");
        }

        var form = await _formRepository.GetByApplicationIdAsync(applicationId);
        if (form == null)
        {
            throw new InvalidOperationException($"Linked EnrollmentForm for application '{applicationId}' was not found.");
        }

        string? studentLrn = null;
        if (!string.IsNullOrWhiteSpace(form.LRN))
        {
            var lrnResult = LrnHelper.Normalize(form.LRN);
            if (lrnResult.IsValid && lrnResult.Lrn != null)
            {
                var existingWithLrn = await _userDetailsRepository.GetByLrnAsync(lrnResult.Lrn);
                if (existingWithLrn != null && existingWithLrn.UserID != user.UserID)
                {
                    throw new InvalidOperationException("This LRN is already assigned to another student.");
                }
                studentLrn = lrnResult.Lrn;
            }
        }

        // New students get the curriculum of their batch: the newest one in effect when they start.
        var termYear = CurriculumService.StartYear(await _context.AcademicTerms.AsNoTracking()
            .Where(t => t.TermID == application.TermID).Select(t => t.SchoolYear).FirstOrDefaultAsync()) ?? DateTime.UtcNow.Year;
        Guid? curriculumId = await new CurriculumService(_context)
            .ForBatchAsync(application.ProgramID, CurriculumService.BatchYear(termYear, form.YearLevel));

        var transaction = turn ?? await _context.Database.BeginTransactionAsync();
        try
        {
            var userDetails = new UserDetails
            {
                UserDetailID = Guid.NewGuid(),
                UserID = user.UserID,
                Firstname = form.FirstName,
                Lastname = form.LastName,
                LRN = studentLrn,
                ProgramID = application.ProgramID,
                CurriculumID = curriculumId,
                // New, or a transferee as the form says: the Transferees report lists them from day one.
                StudentType = form.StudentType == 3 ? 3 : 1,
                StudentStatus = 1, // Enrolled
                YearLevel = form.YearLevel, // Read from form (may have been overridden by registrar at approval time)
                IsRegular = true
            };
            await _userDetailsRepository.AddAsync(userDetails);

            application.StudentUserID = user.UserID;
            application.Status = EnrollmentApplicationStatus.Active; // 4 = Active
            application.ReviewedByUserID = reviewedByUserId;
            await _applicationRepository.UpdateAsync(application);

            // The fee Accounting ticked while there was no account now belongs to the student, still
            // under the name of whoever recorded it. After the update above on purpose: the security
            // policy allows this row only once the application names this student (rls_12).
            var fee = await _context.ApplicationFees.AsNoTracking()
                .FirstOrDefaultAsync(f => f.ApplicationID == applicationId);
            if (fee != null && !await _context.PaymentStatuses
                    .AnyAsync(p => p.UserID == user.UserID && p.TermID == application.TermID))
            {
                _context.PaymentStatuses.Add(new PaymentStatus
                {
                    PaymentStatusID = Guid.NewGuid(),
                    UserID = user.UserID,
                    TermID = application.TermID,
                    EnrollmentFeePaid = true,
                    RecordedByUserID = fee.RecordedByUserID,
                    RecordedAt = fee.RecordedAt
                });
                await _context.SaveChangesAsync();
            }

            await transaction.CommitAsync();
        }
        catch
        {
            await transaction.RollbackAsync();
            throw;
        }

        var updated = await GetApplicationByIdAsync(applicationId);
        return updated!;
    }

    public async Task<EnrollmentApplicationResponseDto?> GetApplicationByIdAsync(Guid applicationId)
    {
        var application = await _applicationRepository.GetByIdAsync(applicationId);
        if (application == null)
        {
            return null;
        }

        var dto = await MapToDtoAsync(application);
        dto.EnrollmentFeePaid = await EnrollmentFeePaidAsync(application);
        return dto;
    }

    public async Task<EnrollmentApplicationResponseDto?> GetLatestFormForStudentAsync(Guid studentUserId)
    {
        var applicationId = await _context.EnrollmentForms.AsNoTracking()
            .Where(f => f.Application != null && f.Application.StudentUserID == studentUserId)
            .OrderByDescending(f => f.Application!.CreatedAt)
            .Select(f => (Guid?)f.ApplicationID)
            .FirstOrDefaultAsync();
        return applicationId == null ? null : await GetApplicationByIdAsync(applicationId.Value);
    }

    public async Task<List<EnrollmentApplicationResponseDto>> GetApprovedApplicationsAsync()
    {
        return await GetApplicationsAsync(EnrollmentApplicationStatus.Approved);
    }

    public async Task<List<EnrollmentApplicationResponseDto>> GetApplicationsAsync(int? status = null)
    {
        var applications = status.HasValue
            ? await _applicationRepository.GetByStatusAsync(status.Value)
            : await _applicationRepository.GetAllAsync();

        return await MapListAsync(applications);
    }

    public async Task<List<EnrollmentApplicationResponseDto>> GetApplicationsAsync(EnrollmentListFilterDto filter)
    {
        return await MapListAsync(await _applicationRepository.GetFilteredAsync(filter));
    }

    /// <summary>
    /// Maps a page of applications, and marks which students Accounting is holding.
    ///
    /// <para>
    /// The hold lookup is ONE query for the whole page rather than one per row. Mapping a row
    /// already costs three queries, so a per-row hold check would add a fourth to every line of
    /// a 45-row screen to answer a question that one <c>IN</c> can answer for all of them.
    /// </para>
    /// </summary>
    private async Task<List<EnrollmentApplicationResponseDto>> MapListAsync(List<EnrollmentApplication> applications)
    {
        var result = new List<EnrollmentApplicationResponseDto>();
        foreach (var app in applications)
        {
            result.Add(await MapToDtoAsync(app));
        }

        var studentIds = result
            .Where(r => r.StudentUserID.HasValue && r.StudentUserID.Value != Guid.Empty)
            .Select(r => r.StudentUserID!.Value)
            .Distinct()
            .ToList();

        if (studentIds.Count > 0)
        {
            var held = await _applicationRepository.GetStudentsWithUnpaidBalanceAsync(studentIds);
            var feePaid = (await _context.PaymentStatuses.AsNoTracking()
                    .Where(p => p.EnrollmentFeePaid && studentIds.Contains(p.UserID))
                    .Select(p => new { p.UserID, p.TermID })
                    .ToListAsync())
                .Select(p => (p.UserID, p.TermID))
                .ToHashSet();
            foreach (var row in result)
            {
                row.HasUnpaidBalance = row.StudentUserID.HasValue && held.Contains(row.StudentUserID.Value);
                row.EnrollmentFeePaid = row.StudentUserID.HasValue && feePaid.Contains((row.StudentUserID.Value, row.TermID));
            }
        }

        var applicantIds = result.Where(r => !r.StudentUserID.HasValue).Select(r => r.ApplicationID).ToList();
        if (applicantIds.Count > 0)
        {
            var applicantsPaid = (await _context.ApplicationFees.AsNoTracking()
                    .Where(f => applicantIds.Contains(f.ApplicationID))
                    .Select(f => f.ApplicationID)
                    .ToListAsync())
                .ToHashSet();
            foreach (var row in result.Where(r => !r.StudentUserID.HasValue))
            {
                row.EnrollmentFeePaid = applicantsPaid.Contains(row.ApplicationID);
            }
        }

        return result;
    }

    /// <summary>
    /// Whether Accounting has ticked the enrollment fee: on the student's record for the term, or
    /// on the application itself while there is no account. Never both -- once there is an account,
    /// Accounting unticking it there has to count.
    /// </summary>
    private Task<bool> EnrollmentFeePaidAsync(EnrollmentApplication application) =>
        application.StudentUserID is { } id
            ? _context.PaymentStatuses.AsNoTracking()
                .AnyAsync(p => p.UserID == id && p.TermID == application.TermID && p.EnrollmentFeePaid)
            : _context.ApplicationFees.AsNoTracking()
                .AnyAsync(f => f.ApplicationID == application.ApplicationID);

    /// <summary>
    /// Refuses to go on without the enrollment fee, unless there is a written reason (a scholar,
    /// say). The reason is kept on the application, so one given at approval is not asked for again
    /// at Confirm. The caller saves the application.
    /// </summary>
    private async Task RequireFeeOrReasonAsync(EnrollmentApplication application, string? unpaidFeeReason)
    {
        if (application.UnpaidFeeReason != null || await EnrollmentFeePaidAsync(application)) return;

        var reason = unpaidFeeReason?.Trim();
        if (string.IsNullOrEmpty(reason))
        {
            throw new InvalidOperationException(
                "Accounting has not recorded this student's enrollment fee for this term yet. "
                + "Wait until the Accounting Office marks it paid, or give a reason for enrolling them without it.");
        }
        if (reason.Length > 500)
        {
            throw new InvalidOperationException("The reason is too long. Keep it under 500 characters.");
        }
        application.UnpaidFeeReason = reason;
    }

    /// <summary>
    /// Confirms this term's enrollment -- the Registrar's last step, and the one that produces
    /// the Enrollment Sheet.
    ///
    /// <para>
    /// It needs Accounting to have ticked "Enrollment fee paid" for this student and term
    /// (Kurt, 2026-12-11: Accounting verifies the fee before anyone is enrolled). That is a
    /// positive record, not the absence of a hold, so a new student is never enrolled just
    /// because nobody had recorded anything against them yet. The cost is waiting: a fee paid at
    /// the counter a minute ago needs Accounting's tick before Confirm works.
    /// </para>
    /// <para>
    /// The exception is a written reason, given here or at approval. The fee still reads Not paid
    /// afterwards. See <see cref="RequireFeeOrReasonAsync"/>.
    /// </para>
    /// <para>
    /// An unpaid-balance hold still does NOT block it on its own. Holds inform rather than block
    /// (the same choice as re-enrollment and Honorable Dismissal); the list shows them so the
    /// Registrar can see both.
    /// </para>
    /// </summary>
    public async Task<EnrollmentApplicationResponseDto> ConfirmEnrollmentAsync(
        Guid applicationId, Guid confirmedByUserId, string? unpaidFeeReason = null)
    {
        var (application, turn) = await LockApplicationAsync(applicationId);
        await using var _ = turn;
        if (application == null)
        {
            throw new KeyNotFoundException($"EnrollmentApplication with ID '{applicationId}' was not found.");
        }

        if (application.Status == EnrollmentApplicationStatus.Confirmed)
        {
            throw new InvalidOperationException("This enrollment is already confirmed.");
        }

        // Confirming is about a term, and only a student who exists can be enrolled in one. A
        // Pending or Approved application has not finished becoming a student yet.
        if (application.Status != EnrollmentApplicationStatus.Active)
        {
            throw new InvalidOperationException(
                application.Status == EnrollmentApplicationStatus.Withdrawn
                    ? "This enrollment was withdrawn. Enroll the student again instead of confirming it."
                    : "Only an active student's enrollment can be confirmed. Approve the application and create the login first.");
        }

        // Confirming is what the Enrollment Sheet is printed from, and it lists the subjects.
        if (!await _context.StudyLoads.AnyAsync(sl => sl.UserID == application.StudentUserID &&
                sl.LoadStatus == StudyLoadStatus.Enrolled && sl.Class != null && sl.Class.TermID == application.TermID))
        {
            throw new InvalidOperationException(
                "This student has no finalized subjects for this term. Finalize their study load first, then confirm.");
        }

        await RequireFeeOrReasonAsync(application, unpaidFeeReason);

        application.Status = EnrollmentApplicationStatus.Confirmed;
        application.ConfirmedAt = DateTime.UtcNow;
        application.ConfirmedByUserID = confirmedByUserId;
        await _applicationRepository.UpdateAsync(application);
        if (turn != null) await turn.CommitAsync();

        // Telling the student never undoes the confirmation: a mail failure is recorded in the
        // activity log, where the Registrar can see it and use Re-send.
        try
        {
            await SendConfirmationAsync(application, confirmedByUserId);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "The confirmation email failed. ApplicationID={ApplicationId}", applicationId);
        }

        return await GetApplicationByIdAsync(applicationId)
               ?? throw new KeyNotFoundException($"EnrollmentApplication with ID '{applicationId}' was not found.");
    }

    /// <summary>
    /// Sends the enrollment confirmation again -- the old system's "Re-send Enrollment
    /// Confirmation Email". Only a confirmed enrollment has one. Returns the addresses it reached;
    /// reaching none is an error the Registrar has to hear about, not a quiet success.
    /// </summary>
    public async Task<IReadOnlyList<string>> ResendConfirmationAsync(Guid applicationId, Guid callerUserId)
    {
        var application = await _applicationRepository.GetByIdAsync(applicationId)
            ?? throw new KeyNotFoundException($"EnrollmentApplication with ID '{applicationId}' was not found.");
        if (application.Status != EnrollmentApplicationStatus.Confirmed)
        {
            throw new InvalidOperationException("Only a confirmed enrollment has a confirmation email to send.");
        }

        var sent = await SendConfirmationAsync(application, callerUserId);
        if (sent.Count == 0)
        {
            throw new InvalidOperationException(
                "The confirmation email could not be sent. Check the student's email addresses, or tell them another way.");
        }
        return sent;
    }

    /// <summary>
    /// The enrollment confirmation, to every address the student might read: the school email
    /// they sign in with, and the personal address they applied with. Returns those it reached.
    /// </summary>
    private async Task<List<string>> SendConfirmationAsync(EnrollmentApplication application, Guid actorId)
    {
        var reached = new List<string>();
        if (_mailer == null) return reached;

        var studentId = application.StudentUserID;
        var term = await _context.AcademicTerms.AsNoTracking().FirstOrDefaultAsync(t => t.TermID == application.TermID);
        var termLabel = term == null ? "this term" : TermLabel.Format(term.SchoolYear, term.Semester);

        var details = studentId == null ? null : await _context.UserDetails.AsNoTracking()
            .Include(u => u.Program)
            .FirstOrDefaultAsync(u => u.UserID == studentId);
        var form = await _formRepository.GetByApplicationIdAsync(application.ApplicationID);

        var loads = studentId == null ? new List<StudyLoad>() : await _context.StudyLoads.AsNoTracking()
            .Include(sl => sl.Class).ThenInclude(c => c!.Subject)
            .Where(sl => sl.UserID == studentId && sl.Class != null && sl.Class.TermID == application.TermID
                         && sl.LoadStatus == StudyLoadStatus.Enrolled)
            .ToListAsync();
        var subjects = loads
            .Where(l => l.Class?.Subject != null)
            .Select(l => (l.Class!.Subject!.SubjectCode, l.Class.Subject.SubjectTitle,
                          l.Class.Subject.LecUnits + l.Class.Subject.LabUnits))
            .OrderBy(x => x.SubjectCode)
            .ToList();
        var yearLevel = loads.Select(l => l.YearLevel).FirstOrDefault(y => y != null) ?? details?.YearLevel ?? form?.YearLevel;

        var notice = EnrollmentNotices.Confirmed(
            details?.Firstname ?? form?.FirstName, termLabel, details?.Program?.FullName, yearLevel, subjects);

        var addresses = new List<string>();
        if (studentId is { } sid)
        {
            var user = await _context.Users.AsNoTracking().FirstOrDefaultAsync(u => u.UserID == sid);
            if (!string.IsNullOrWhiteSpace(user?.Email)) addresses.Add(user!.Email.Trim());
        }
        if (!string.IsNullOrWhiteSpace(application.SchoolEmail)) addresses.Add(application.SchoolEmail.Trim());
        var personal = await PersonalEmailAsync(application.ResponseID);
        if (personal != null) addresses.Add(personal.Trim());
        addresses = addresses.Distinct(StringComparer.OrdinalIgnoreCase).ToList();

        if (addresses.Count == 0)
        {
            await RecordAsync(actorId, studentId, $"\"{notice.Subject}\" was not sent: the student has no email address on file");
            return reached;
        }

        foreach (var to in addresses)
        {
            try
            {
                if (await _mailer.SendAsync(to, notice.Subject, notice.Body))
                {
                    reached.Add(to);
                    await RecordAsync(actorId, studentId, $"Emailed {to}: \"{notice.Subject}\"");
                }
                else
                {
                    await RecordAsync(actorId, studentId, $"Could not email {to}: \"{notice.Subject}\" — tell them another way");
                }
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Sending the confirmation failed. ApplicationID={ApplicationId}", application.ApplicationID);
                await RecordAsync(actorId, studentId, $"Could not email {to}: \"{notice.Subject}\"");
            }
        }
        return reached;
    }

    /// <summary>
    /// Withdraws this term's enrollment. The student keeps their account and their records: this
    /// is one term undone, not a student leaving the school (that is StudentStatus and the
    /// departure flow).
    /// </summary>
    public async Task<EnrollmentApplicationResponseDto> WithdrawEnrollmentAsync(
        Guid applicationId, string? reason, Guid withdrawnByUserId)
    {
        var (application, turn) = await LockApplicationAsync(applicationId);
        await using var _ = turn;
        if (application == null)
        {
            throw new KeyNotFoundException($"EnrollmentApplication with ID '{applicationId}' was not found.");
        }

        if (application.Status == EnrollmentApplicationStatus.Withdrawn)
        {
            throw new InvalidOperationException("This enrollment is already withdrawn.");
        }

        // A rejected application was never an enrollment, so there is nothing to withdraw.
        if (application.Status == EnrollmentApplicationStatus.Rejected)
        {
            throw new InvalidOperationException("A rejected application cannot be withdrawn.");
        }

        application.Status = EnrollmentApplicationStatus.Withdrawn;
        application.WithdrawnAt = DateTime.UtcNow;
        application.WithdrawnByUserID = withdrawnByUserId;
        var trimmed = reason?.Trim();
        application.WithdrawnReason = string.IsNullOrEmpty(trimmed) ? null : trimmed;
        await _applicationRepository.UpdateAsync(application);

        // The term's subjects go with the enrollment. Left Enrolled, the student stayed on the class
        // lists and grade sheets, and could not enroll again that term ("you already have a study
        // load"). Enrolled ones become Withdrawn, recorded for the Adding/Dropping form; pending
        // ones, never finalized, are rejected.
        if (application.StudentUserID is { } studentId)
        {
            var loads = await _context.StudyLoads
                .Where(sl => sl.UserID == studentId && sl.Class != null && sl.Class.TermID == application.TermID &&
                             (sl.LoadStatus == StudyLoadStatus.Enrolled || sl.LoadStatus == StudyLoadStatus.Pending))
                .ToListAsync();
            foreach (var load in loads)
            {
                if (load.LoadStatus == StudyLoadStatus.Enrolled)
                {
                    _context.StudyLoadChanges.Add(new StudyLoadChange
                    {
                        ChangeID = Guid.NewGuid(),
                        StudyLoadID = load.StudyLoadID,
                        UserID = studentId,
                        TermID = application.TermID,
                        Kind = StudyLoadChangeKinds.Withdrawn,
                        Reason = Truncate(application.WithdrawnReason is { } why ? $"Enrollment withdrawn: {why}" : "Enrollment withdrawn", 500),
                        ChangedByUserID = withdrawnByUserId,
                        ChangedAt = DateTime.UtcNow
                    });
                    load.LoadStatus = StudyLoadStatus.Withdrawn;
                }
                else
                {
                    load.LoadStatus = StudyLoadStatus.Rejected;
                }
            }
            await _context.SaveChangesAsync();
        }
        if (turn != null) await turn.CommitAsync();

        return await GetApplicationByIdAsync(applicationId)
               ?? throw new KeyNotFoundException($"EnrollmentApplication with ID '{applicationId}' was not found.");
    }

    public async Task<EnrollmentApplicationResponseDto> UpdateApplicationLrnAsync(Guid applicationId, string? rawLrn)
    {
        var application = await _applicationRepository.GetByIdAsync(applicationId);
        if (application == null)
        {
            throw new KeyNotFoundException($"EnrollmentApplication with ID '{applicationId}' was not found.");
        }

        if (application.Status != EnrollmentApplicationStatus.Pending && application.Status != EnrollmentApplicationStatus.Approved)
        {
            throw new InvalidOperationException("LRN cannot be edited on an active or rejected application. Please edit the student's profile LRN instead.");
        }

        var lrnResult = LrnHelper.Normalize(rawLrn);
        if (!lrnResult.IsValid)
        {
            throw new ArgumentException(lrnResult.ErrorMessage);
        }

        var form = await _formRepository.GetByApplicationIdAsync(applicationId);
        if (form == null)
        {
            throw new InvalidOperationException($"Linked EnrollmentForm for application '{applicationId}' was not found.");
        }

        form.LRN = lrnResult.Lrn;
        await _formRepository.UpdateAsync(form);

        var updated = await GetApplicationByIdAsync(applicationId);
        return updated!;
    }

    public async Task<EnrollmentApplicationResponseDto> UpdateSchoolEmailAsync(Guid applicationId, string? rawSchoolEmail, Guid callerUserId)
    {
        var application = await _applicationRepository.GetByIdAsync(applicationId);
        if (application == null)
        {
            throw new KeyNotFoundException($"EnrollmentApplication with ID '{applicationId}' was not found.");
        }

        if (application.StudentUserID.HasValue && application.StudentUserID.Value != Guid.Empty)
        {
            throw new InvalidOperationException("Cannot update school email on an application that has already been linked to a user account.");
        }

        if (application.Status != EnrollmentApplicationStatus.Pending && application.Status != EnrollmentApplicationStatus.Approved)
        {
            throw new InvalidOperationException($"Cannot update school email on an application with status {application.Status}. Must be Pending or Approved.");
        }

        // Kept so the applicant is only told when the address actually changes: the Registrar
        // re-saves this screen while correcting other details, and an identical "your school
        // email is X" arriving three times reads like something has gone wrong.
        var previousSchoolEmail = application.SchoolEmail;

        string action;
        if (string.IsNullOrWhiteSpace(rawSchoolEmail))
        {
            application.SchoolEmail = null;
            action = "cleared";
        }
        else
        {
            string configuredDomain = SchoolEmailValidator.GetAllowedDomain(_configuration);
            if (!SchoolEmailValidator.TryValidateSchoolEmail(rawSchoolEmail, configuredDomain, out var normalizedEmail, out var errorMessage))
            {
                throw new ArgumentException(errorMessage ?? "Invalid school email.");
            }

            var holders = await _context.EnrollmentApplications
                .Where(ea => ea.ApplicationID != applicationId && ea.SchoolEmail == normalizedEmail)
                .ToListAsync();

            // A rejected or withdrawn application that never got an account does not keep the
            // address: the same person applying again gets it on the new application. The old row
            // is the record of what happened and keeps everything else; the activity log keeps the
            // move. Anybody else holding it is still a duplicate.
            if (holders.Any(h => h.StudentUserID != null ||
                                 (h.Status != EnrollmentApplicationStatus.Rejected && h.Status != EnrollmentApplicationStatus.Withdrawn)))
            {
                throw new DuplicateSchoolEmailException(normalizedEmail);
            }
            foreach (var old in holders)
            {
                old.SchoolEmail = null;
            }
            if (holders.Count > 0)
            {
                await _context.SaveChangesAsync();
            }

            application.SchoolEmail = normalizedEmail;
            action = "set";
        }

        await _applicationRepository.UpdateAsync(application);

        _logger.LogInformation("School email {Action} for application {ApplicationId} by user {UserId}", action, applicationId, callerUserId);

        // This is the message with something in it the applicant can act on, so it is sent when
        // the address is issued rather than when the application was accepted -- at which point
        // there was usually nothing to tell them yet. Clearing an email tells nobody anything.
        var changed = !string.Equals(previousSchoolEmail, application.SchoolEmail, StringComparison.OrdinalIgnoreCase);
        // The address that owns a student's records changing is worth a trace of its own: this
        // endpoint was the one place a school email could be set without leaving one, while the
        // same action from the Students screen and the credits import both record it.
        if (_activityLog != null)
        {
            try
            {
                await _activityLog.LogAsync(callerUserId, ActivityActions.SchoolEmailSet,
                    action == "set"
                        ? $"School email {action} to {application.SchoolEmail} on application {applicationId}"
                        : $"School email cleared on application {applicationId}",
                    application.StudentUserID);
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Could not record the school email change.");
            }
        }

        if (action == "set" && changed && application.SchoolEmail is { } issued)
        {
            var form = await _formRepository.GetByApplicationIdAsync(applicationId);
            await NotifyAsync(application.ResponseID,
                EnrollmentNotices.SchoolEmailReady(form?.FirstName, issued),
                applicationId, callerUserId, application.StudentUserID);
        }

        var updated = await GetApplicationByIdAsync(applicationId);
        return updated!;
    }

    private async Task<EnrollmentApplicationResponseDto> MapToDtoAsync(EnrollmentApplication application)
    {
        var form = await _formRepository.GetByApplicationIdAsync(application.ApplicationID);
        List<Contact> contacts = new();
        if (form != null)
        {
            contacts = await _contactRepository.GetByEnrollmentIdAsync(form.EnrollmentID);
        }

        UserDetailsDto? userDetailsDto = null;
        if (application.StudentUserID.HasValue && application.StudentUserID.Value != Guid.Empty)
        {
            var ud = await _userDetailsRepository.GetByUserIdAsync(application.StudentUserID.Value);
            if (ud != null)
            {
                userDetailsDto = new UserDetailsDto
                {
                    UserDetailID = ud.UserDetailID,
                    UserID = ud.UserID,
                    Firstname = ud.Firstname,
                    Lastname = ud.Lastname,
                    LRN = ud.LRN,
                    StudentID = ud.StudentID,
                    ProgramID = ud.ProgramID,
                    StudentType = ud.StudentType,
                    StudentStatus = ud.StudentStatus,
                    YearLevel = ud.YearLevel,
                    EmployeeID = ud.EmployeeID,
                    PositionID = ud.PositionID,
                    IsRegular = ud.IsRegular
                };
            }
        }

        return new EnrollmentApplicationResponseDto
        {
            ApplicationID = application.ApplicationID,
            ResponseID = application.ResponseID,
            ProgramID = application.ProgramID,
            TermID = application.TermID,
            Status = application.Status,
            ReviewedByUserID = application.ReviewedByUserID,
            StudentUserID = application.StudentUserID,
            CreatedAt = application.CreatedAt,
            CreatedByUserID = application.CreatedByUserID,
            // A re-enrollment stores no school email of its own (the student's earlier application
            // already holds it, and the address is unique), so it shows the account's.
            SchoolEmail = application.SchoolEmail ?? (application.StudentUserID is { } owner
                ? await _context.Users.AsNoTracking().Where(u => u.UserID == owner).Select(u => u.Email).FirstOrDefaultAsync()
                : null),
            UnpaidFeeReason = application.UnpaidFeeReason,
            IsReturning = application.IsReturning,
            ConfirmedAt = application.ConfirmedAt,
            ConfirmedByUserID = application.ConfirmedByUserID,
            WithdrawnAt = application.WithdrawnAt,
            WithdrawnByUserID = application.WithdrawnByUserID,
            WithdrawnReason = application.WithdrawnReason,
            RejectedAt = application.RejectedAt,
            RejectionReason = application.RejectionReason,
            ChangedFields = string.IsNullOrEmpty(application.ChangedFields)
                ? new()
                : application.ChangedFields.Split(", ").ToList(),
            UserDetails = userDetailsDto,
            Form = form == null ? null : EnrollmentFormMapping.ToDto(form),
            Contacts = contacts.Select(EnrollmentFormMapping.ToDto).ToList()
        };
    }
}
