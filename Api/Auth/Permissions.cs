namespace Api.Auth;

/// <summary>
/// What a signed-in person may open in the portal, one per menu page. GET /api/Me sends the caller's
/// list and the portal shows only those pages.
///
/// <para>
/// This decides what is OFFERED. What is allowed is still decided on each endpoint by its role
/// attribute, and again by row-level security, so a page shown by mistake would open empty rather
/// than leak. RolePermissionsTests checks that the two agree.
/// </para>
/// </summary>
public static class Permissions
{
    // The Registrar's office
    public const string Dashboard = "dashboard";
    public const string Enrollment = "enrollment";
    public const string Students = "students";
    public const string PendingLoads = "pending-loads";
    public const string Grades = "grades";
    public const string Reports = "reports";
    public const string Accounts = "accounts";
    public const string Setup = "setup";
    public const string Staff = "staff";

    // The College Head's teacher pages
    public const string TeachingStaff = "teaching-staff";
    public const string AssignTeachers = "assign-teachers";

    // Teachers and Program Heads
    public const string MyClasses = "my-classes";
    public const string GradeEntry = "grade-entry";
    public const string ProgramOverview = "program-overview";
    public const string ProgramFaculty = "program-faculty";

    // A student's own pages
    public const string OwnSchedule = "own-schedule";
    public const string OwnGrades = "own-grades";
    public const string OwnClearance = "own-clearance";
    public const string OwnEnrollment = "own-enrollment";
}

/// <summary>The role table: which permissions each role holds.</summary>
public static class RolePermissions
{
    private static readonly string[] Registrar =
    [
        Permissions.Dashboard, Permissions.Enrollment, Permissions.Students, Permissions.PendingLoads,
        Permissions.Grades, Permissions.Reports, Permissions.Accounts, Permissions.Setup,
    ];

    private static readonly string[] Teacher = [Permissions.MyClasses, Permissions.GradeEntry];

    private static readonly Dictionary<int, string[]> ByRole = new()
    {
        [RoleUtils.Admin] = [.. Registrar, Permissions.Staff, Permissions.TeachingStaff, Permissions.AssignTeachers],
        [RoleUtils.Registrar] = Registrar,
        [RoleUtils.Accounting] = [Permissions.Accounts],
        [RoleUtils.CollegeHead] =
            [Permissions.Students, Permissions.PendingLoads, Permissions.TeachingStaff, Permissions.AssignTeachers],
        [RoleUtils.ProgramHead] = [.. Teacher, Permissions.ProgramOverview, Permissions.ProgramFaculty],
        [RoleUtils.Teacher] = Teacher,
        [RoleUtils.Student] =
            [Permissions.OwnSchedule, Permissions.OwnGrades, Permissions.OwnClearance, Permissions.OwnEnrollment],
    };

    /// <summary>Empty for a role that is not in the table, which shows nothing.</summary>
    public static IReadOnlyList<string> For(int role) => ByRole.GetValueOrDefault(role, []);
}
