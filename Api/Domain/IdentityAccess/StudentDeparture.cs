using System.Linq.Expressions;

namespace Api.Domain.IdentityAccess;

/// <summary>Why a student stopped being one before finishing.</summary>
public static class StudentDeparture
{
    /// <summary>Gone to another school. The one that earns an Honorable Dismissal.</summary>
    public const string Transferred = "Transferred";

    /// <summary>Stopped coming, without transferring anywhere the school knows of.</summary>
    public const string Dropped = "Dropped";

    /// <summary>Anything else -- illness, work, family. The Registrar writes the rest in the note.</summary>
    public const string Other = "Other";

    public static readonly string[] All = { Transferred, Dropped, Other };

    public static bool IsKnown(string? reason) => reason != null && All.Contains(reason);

    public static string Label(string reason) => reason switch
    {
        Transferred => "Transferred to another school",
        Dropped => "Dropped out",
        _ => "Left for another reason",
    };
}

/// <summary>
/// Who still counts as a student the school is teaching.
///
/// <para>
/// There are two ways of ceasing to be one -- graduating and leaving -- and every sweep that
/// means "current students" has to exclude both. Written once, as an expression EF can translate,
/// because the alternative is each query remembering for itself: that is how graduates stayed in
/// promotion, the candidate list and the irregular list for as long as they did.
/// </para>
/// </summary>
public static class StudentLifecycle
{
    public static readonly Expression<Func<UserDetails, bool>> StillStudying =
        d => d.GraduatedOn == null && d.LeftOn == null;

    /// <summary>The same question about one record already in memory.</summary>
    public static bool IsStillStudying(UserDetails d) => d.GraduatedOn == null && d.LeftOn == null;
}
