namespace Api.Domain.Enrollment;

public static class EnrollmentApplicationStatus
{
    public const int Pending = 1;
    public const int Approved = 2;
    public const int Rejected = 3;

    /// <summary>The student exists in the system: a login was created, or a returning student
    /// already had one. It does NOT mean they are enrolled for the term.</summary>
    public const int Active = 4;

    /// <summary>
    /// The Registrar confirmed this term's enrollment, which is the step that produces the
    /// Enrollment Sheet. It comes after <see cref="Active"/> and after Accounting shows the
    /// student as paid; being in the system and being enrolled for a term are not the same fact.
    /// </summary>
    public const int Confirmed = 5;

    /// <summary>This term's enrollment was withdrawn. The student stays in the system and keeps
    /// their account: this is one term undone, not a student leaving the school.</summary>
    public const int Withdrawn = 6;

    /// <summary>The highest status in use. Anything comparing against a literal 4 is stale.</summary>
    public const int Highest = Withdrawn;

    public static bool TryParse(string? input, out int status)
    {
        status = 0;
        if (string.IsNullOrWhiteSpace(input))
        {
            return false;
        }

        var trimmed = input.Trim();
        if (int.TryParse(trimmed, out int intVal) && intVal >= Pending && intVal <= Highest)
        {
            status = intVal;
            return true;
        }

        switch (trimmed.ToLowerInvariant())
        {
            case "pending":
                status = Pending;
                return true;
            case "approved":
                status = Approved;
                return true;
            case "rejected":
                status = Rejected;
                return true;
            case "active":
                status = Active;
                return true;
            case "confirmed":
                status = Confirmed;
                return true;
            case "withdrawn":
                status = Withdrawn;
                return true;
            default:
                return false;
        }
    }

    public static string GetName(int status)
    {
        return status switch
        {
            Pending => "Pending",
            Approved => "Approved",
            Rejected => "Rejected",
            Active => "Active",
            Confirmed => "Confirmed",
            Withdrawn => "Withdrawn",
            _ => "Unknown"
        };
    }
}
