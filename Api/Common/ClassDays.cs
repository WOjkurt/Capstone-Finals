using Api.Domain.Enrollment;

namespace Api.Common;

/// <summary>
/// When two class meetings clash. The one rule behind every schedule check: a student's load, a
/// teacher's classes, a room, and a class's own meeting times.
/// </summary>
public static class ClassDays
{
    // Longest first, so "TTH" reads as Tuesday and Thursday and never as T, T, H.
    private static readonly string[] Codes = ["TH", "SU", "M", "T", "W", "F", "S"];

    /// <summary>
    /// The days in "M/W/F", which is what the schedule screen saves, and in the run-together "MWF"
    /// or "TTH" that people also write. Anything else is kept as written, so it still matches itself.
    /// </summary>
    public static HashSet<string> Parse(string daysOfWeek)
    {
        var days = new HashSet<string>();
        foreach (var part in daysOfWeek.Split(['/', ',', ' '], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
        {
            var text = part.ToUpperInvariant();
            var found = new List<string>();
            var rest = text;
            while (rest.Length > 0 && Codes.FirstOrDefault(c => rest.StartsWith(c, StringComparison.Ordinal)) is { } code)
            {
                found.Add(code);
                rest = rest[code.Length..];
            }
            if (rest.Length == 0) days.UnionWith(found);
            else days.Add(text);
        }
        return days;
    }

    /// <summary>"M/W/F 8:00 AM-9:00 AM": how a meeting time is written in messages to the office.</summary>
    public static string Describe(string daysOfWeek, TimeOnly start, TimeOnly end) =>
        $"{daysOfWeek} {Time(start)}-{Time(end)}";

    public static string Describe(ClassSchedule s) => Describe(s.DaysOfWeek, s.StartTime, s.EndTime);

    /// <summary>12-hour time, as the office writes it: "8:00 AM", "1:30 PM".</summary>
    public static string Time(TimeOnly t) => t.ToString("h:mm tt", System.Globalization.CultureInfo.InvariantCulture);

    /// <summary>True when they share a day and their times cross. Ending as the other starts is fine.</summary>
    public static bool Clash(ClassSchedule a, ClassSchedule b) =>
        a.StartTime < b.EndTime && a.EndTime > b.StartTime && Parse(a.DaysOfWeek).Overlaps(Parse(b.DaysOfWeek));
}
