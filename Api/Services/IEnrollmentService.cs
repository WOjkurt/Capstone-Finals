using Api.DTOs.Enrollment;

namespace Api.Services;

public interface IEnrollmentService
{
    Task<Guid> CreateResponseAsync(CreateEnrollmentResponseDto dto);
    Task<List<EnrollmentResponseDto>> GetUnprocessedResponsesAsync();
    Task<EnrollmentResponseDto?> GetResponseByIdAsync(Guid responseId);
    Task<Guid> CreateApplicationAsync(CreateEnrollmentApplicationDto dto, Guid createdByUserId);
    Task ApproveApplicationAsync(Guid applicationId, Guid reviewedByUserId, int? yearLevelOverride = null, string? unpaidFeeReason = null);
    Task RejectApplicationAsync(Guid applicationId, Guid reviewedByUserId, string? reason);
    Task<EnrollmentApplicationResponseDto> LinkAccountAsync(Guid applicationId, string email, Guid reviewedByUserId);
    Task<EnrollmentApplicationResponseDto?> GetApplicationByIdAsync(Guid applicationId);
    /// <summary>The student's newest application that has an enrollment form (null when none).</summary>
    Task<EnrollmentApplicationResponseDto?> GetLatestFormForStudentAsync(Guid studentUserId);
    Task<List<EnrollmentApplicationResponseDto>> GetApprovedApplicationsAsync();
    Task<List<EnrollmentApplicationResponseDto>> GetApplicationsAsync(int? status = null);

    /// <summary>The Enrollment list as the Registrar narrowed it, with each row's paid state.</summary>
    Task<List<EnrollmentApplicationResponseDto>> GetApplicationsAsync(EnrollmentListFilterDto filter);
    /// <summary>Confirms this term's enrollment: the step that produces the Enrollment Sheet.</summary>
    Task<EnrollmentApplicationResponseDto> ConfirmEnrollmentAsync(Guid applicationId, Guid confirmedByUserId, string? unpaidFeeReason = null);
    Task<IReadOnlyList<string>> ResendConfirmationAsync(Guid applicationId, Guid callerUserId);

    /// <summary>Withdraws this term's enrollment. The student keeps their account.</summary>
    Task<EnrollmentApplicationResponseDto> WithdrawEnrollmentAsync(Guid applicationId, string? reason, Guid withdrawnByUserId);

    Task<EnrollmentApplicationResponseDto> UpdateApplicationLrnAsync(Guid applicationId, string? rawLrn);
    Task<EnrollmentApplicationResponseDto> UpdateSchoolEmailAsync(Guid applicationId, string? rawSchoolEmail, Guid callerUserId);
}
