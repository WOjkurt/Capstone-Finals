namespace Api.Services.Mail;

/// <summary>
/// What the school says to an applicant, kept apart from the sending of it so the wording can be
/// read and tested without a mail server.
///
/// These go to a personal address, because an applicant has no school email until the Registrar
/// issues one -- that is the whole reason they need telling. Plain text on purpose: it renders
/// the same everywhere, cannot leak a tracking pixel, and reads fine on a cheap phone.
///
/// Nothing here promises a place. Approval of an application is not enrollment, and the messages
/// say what the next step is rather than implying there is none.
/// </summary>
public static class EnrollmentNotices
{
    private const string Signature =
        "\n\n—\nOffice of the Registrar\nDon Bosco Technical College, Cebu\n\n"
        + "This message was sent automatically. Please do not reply to it; contact the "
        + "Registrar's Office if you need help.";

    private static string Greeting(string? firstName) =>
        string.IsNullOrWhiteSpace(firstName) ? "Hello," : $"Hello {firstName.Trim()},";

    /// <summary>
    /// Sent the moment the public form is submitted: proof they applied, with the reference the
    /// Registrar's Enrollment list shows, so quoting it finds them. It promises nothing more.
    /// </summary>
    public static (string Subject, string Body) Received(string? firstName, string termLabel, string reference)
    {
        return ("We received your DBTC-Cebu application",
            $"{Greeting(firstName)}\n\n"
            + $"We received your application to Don Bosco Technical College, Cebu for {termLabel.Trim()}.\n\n"
            + $"Your reference is:\n\n    {reference.Trim()}\n\n"
            + "Quote it if you need to ask about your application. The Registrar's Office reviews "
            + "every application by hand and will contact you on this email address and the mobile "
            + "number you gave."
            + Signature);
    }

    /// <summary>
    /// Sent when the Registrar accepts an application. The school email usually does not exist
    /// yet at this point, so the message says one is coming rather than inventing a next step the
    /// applicant cannot take.
    /// </summary>
    public static (string Subject, string Body) Accepted(string? firstName, string? schoolYear, string? schoolEmail)
    {
        var forYear = string.IsNullOrWhiteSpace(schoolYear) ? "" : $" for {schoolYear.Trim()}";

        var next = string.IsNullOrWhiteSpace(schoolEmail)
            ? "The Registrar's Office will issue your DBTC school email address. Watch this inbox: "
              + "we will send it to you here, and you will use it to sign in to the DBTC-Cebu portal."
            : "Your DBTC school email address is:\n\n"
              + $"    {schoolEmail.Trim()}\n\n"
              + "Go to the DBTC-Cebu portal, choose Sign Up, and create your password using that "
              + "address. Your records are waiting under it.";

        return ($"Your DBTC-Cebu application has been accepted",
            $"{Greeting(firstName)}\n\n"
            + $"Good news — your application to Don Bosco Technical College, Cebu{forYear} has been accepted.\n\n"
            + $"{next}\n\n"
            + "Keep in mind that accepting your application is not the same as being enrolled. "
            + "The Registrar's Office will tell you what else is needed to complete your enrollment."
            + Signature);
    }

    /// <summary>
    /// Sent when the Registrar issues the school email. This is the message with something in it
    /// the applicant can act on, which is why it exists separately from the one above.
    /// </summary>
    public static (string Subject, string Body) SchoolEmailReady(string? firstName, string schoolEmail)
    {
        return ("Your DBTC-Cebu school email address",
            $"{Greeting(firstName)}\n\n"
            + "Your DBTC school email address has been issued:\n\n"
            + $"    {schoolEmail.Trim()}\n\n"
            + "Go to the DBTC-Cebu portal, choose Sign Up, and create your password using that "
            + "address. Only this address can reach your records, so keep it somewhere safe.\n\n"
            + "If you have trouble signing in, use \"Forgot password?\" on the sign-in page, or "
            + "contact the Registrar's Office."
            + Signature);
    }

    /// <summary>
    /// Sent when the Registrar confirms a term's enrollment -- the old system's "Enrollment
    /// Confirmation Email". This is the message that does say the student is enrolled, so it
    /// names the term and lists the subjects, which is what a student checks it for.
    /// </summary>
    public static (string Subject, string Body) Confirmed(
        string? firstName,
        string termLabel,
        string? programName,
        int? yearLevel,
        IReadOnlyList<(string Code, string Title, decimal Units)> subjects)
    {
        var lines = new System.Text.StringBuilder();
        if (!string.IsNullOrWhiteSpace(programName))
            lines.Append($"    Program:    {programName.Trim()}\n");
        if (yearLevel is >= 1 and <= 5)
            lines.Append($"    Year level: {YearWord(yearLevel.Value)} Year\n");
        lines.Append($"    Term:       {termLabel}\n");

        string subjectBlock;
        if (subjects.Count == 0)
        {
            subjectBlock = "Your subjects for this term will appear in the DBTC-Cebu portal under My Schedule "
                           + "once your study load is finalized.";
        }
        else
        {
            var sb = new System.Text.StringBuilder("Your subjects:\n\n");
            foreach (var (code, title, units) in subjects)
                sb.Append($"    {code} — {title} ({FormatUnits(units)} units)\n");
            sb.Append($"\n    Total: {FormatUnits(subjects.Sum(x => x.Units))} units");
            subjectBlock = sb.ToString();
        }

        return ($"Enrollment confirmed — {termLabel}",
            $"{Greeting(firstName)}\n\n"
            + $"Your enrollment at Don Bosco Technical College, Cebu for {termLabel} has been confirmed.\n\n"
            + lines
            + "\n"
            + subjectBlock + "\n\n"
            + "You can see your schedule and grades in the DBTC-Cebu portal using your DBTC school email. "
            + "If anything above is wrong, please see the Registrar's Office."
            + Signature);
    }

    private static string YearWord(int y) => y switch
    {
        1 => "1st", 2 => "2nd", 3 => "3rd", _ => $"{y}th",
    };

    private static string FormatUnits(decimal u) => u % 1 == 0 ? u.ToString("0") : u.ToString("0.#");
}
