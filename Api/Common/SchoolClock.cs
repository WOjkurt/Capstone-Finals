namespace Api.Common;

/// <summary>Today's date at the school (Philippine time, UTC+8), whatever time zone the server runs in.</summary>
public static class SchoolClock
{
    private static readonly TimeSpan Offset = TimeSpan.FromHours(8);

    public static DateOnly Today(DateTime? utcNow = null) =>
        DateOnly.FromDateTime((utcNow ?? DateTime.UtcNow) + Offset);

    /// <summary>
    /// The moment a day begins at the school, in UTC, for comparing with a stored time. A date from
    /// a query string has no time zone, and Postgres refuses to compare one of those with a
    /// timestamp at all, so it is always made UTC here.
    /// </summary>
    public static DateTime StartOfDayUtc(DateTime day) =>
        DateTime.SpecifyKind(day.Date, DateTimeKind.Utc) - Offset;
}
