namespace Api.Domain.IdentityAccess;

/// <summary>
/// Where a student stands: still being taught, finished, or gone before finishing.
///
/// <para>
/// Derived from the <c>GraduatedOn</c> and <c>LeftOn</c> dates on <c>UserDetails</c>, which is
/// how every "active student" sweep in this system already defines active. Deliberately NOT
/// <c>UserDetails.StudentStatus</c>: that is an untyped int whose only documented value is
/// "1 // Enrolled", hardcoded in two services, so filtering on it would mean guessing at what
/// the imported records hold and offering the Registrar labels nobody can stand behind.
/// </para>
///
/// <para>
/// Graduated wins over left if both dates are somehow set: finishing is the outcome that counts,
/// and a record with both is a data error the Registrar should see as "Graduated", not lose.
/// </para>
/// </summary>
public static class StudentStandings
{
    public const string Studying = "Studying";
    public const string Graduated = "Graduated";
    public const string Left = "Left";

    public static readonly string[] All = { Studying, Graduated, Left };

    public static bool IsValid(string? value) =>
        value is not null && All.Contains(value, StringComparer.OrdinalIgnoreCase);

    public static string For(DateOnly? graduatedOn, DateOnly? leftOn) =>
        graduatedOn.HasValue ? Graduated : leftOn.HasValue ? Left : Studying;
}
