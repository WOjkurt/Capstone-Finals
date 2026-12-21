using System.Reflection;
using Api.Auth;
using Api.Controllers;
using Api.Domain.IdentityAccess;
using Api.Repositories;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Abstractions;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.AspNetCore.Routing;
using Microsoft.Extensions.DependencyInjection;
using Moq;
using Xunit;

namespace Api.Tests;

/// <summary>The portal's menu comes from this table, so a change to it has to be made on purpose.</summary>
public class RolePermissionsTests
{
    private static readonly int[] Roles = Enumerable.Range(RoleUtils.Admin, RoleUtils.Accounting).ToArray();

    [Theory]
    [InlineData(RoleUtils.Admin, "accounts,dashboard,enrollment,grades,pending-loads,reports,setup,staff,students")]
    [InlineData(RoleUtils.Registrar, "accounts,dashboard,enrollment,grades,pending-loads,reports,setup,students")]
    [InlineData(RoleUtils.Teacher, "grade-entry,my-classes")]
    [InlineData(RoleUtils.ProgramHead, "grade-entry,my-classes,program-faculty,program-overview")]
    [InlineData(RoleUtils.Student, "own-clearance,own-enrollment,own-grades,own-schedule")]
    [InlineData(RoleUtils.CollegeHead, "assign-teachers,pending-loads,students,teaching-staff")]
    [InlineData(RoleUtils.Accounting, "accounts")]
    [InlineData(0, "")]
    [InlineData(RoleUtils.PublicApplicant, "")]
    public void EachRoleHoldsExactlyThese(int role, string expected) =>
        Assert.Equal(expected, string.Join(",", RolePermissions.For(role).Order(StringComparer.Ordinal)));

    /// <summary>
    /// The menu and the server must agree: the endpoint a page is built on lets in the roles that
    /// are offered the page. <paramref name="alsoAllowed"/> names roles the endpoint lets in for
    /// another page's sake.
    /// </summary>
    [Theory]
    [InlineData(Permissions.Dashboard, typeof(EnrollmentResponsesController), nameof(EnrollmentResponsesController.GetUnprocessedResponses))]
    [InlineData(Permissions.Enrollment, typeof(EnrollmentApplicationsController), nameof(EnrollmentApplicationsController.GetAll))]
    [InlineData(Permissions.Students, typeof(StudentsController), nameof(StudentsController.Search))]
    [InlineData(Permissions.PendingLoads, typeof(StudyLoadsController), nameof(StudyLoadsController.GetPendingSummary))]
    [InlineData(Permissions.Grades, typeof(GradesController), nameof(GradesController.Modify))]
    [InlineData(Permissions.Reports, typeof(ReportsController), nameof(ReportsController.GradeSheets))]
    [InlineData(Permissions.Accounts, typeof(EnrollmentHoldsController), nameof(EnrollmentHoldsController.Add))]
    [InlineData(Permissions.Setup, typeof(AcademicTermsController), nameof(AcademicTermsController.Create))]
    [InlineData(Permissions.Staff, typeof(AdminStaffController), nameof(AdminStaffController.GetAllStaff))]
    // The Program Head assigns teachers too, from their own Faculty page. An Admin is let in but has no page for it.
    [InlineData(Permissions.AssignTeachers, typeof(ClassesController), nameof(ClassesController.AssignTeacher), RoleUtils.Admin, RoleUtils.ProgramHead)]
    [InlineData(Permissions.ProgramFaculty, typeof(ClassesController), nameof(ClassesController.AssignTeacher), RoleUtils.Admin, RoleUtils.CollegeHead)]
    [InlineData(Permissions.ProgramOverview, typeof(ClassesController), nameof(ClassesController.CreateSchedule), RoleUtils.Admin, RoleUtils.CollegeHead)]
    [InlineData(Permissions.GradeEntry, typeof(GradesController), nameof(GradesController.SubmitGradeBatch))]
    [InlineData(Permissions.OwnGrades, typeof(MeController), nameof(MeController.GetGradeVisibility))]
    [InlineData(Permissions.OwnClearance, typeof(MeController), nameof(MeController.GetOwnPaymentStatuses))]
    [InlineData(Permissions.OwnEnrollment, typeof(ReenrollmentController), nameof(ReenrollmentController.GetStatus))]
    public async Task ThePagesEndpoint_LetsInTheRolesOfferedThePage(
        string permission, Type controller, string action, params int[] alsoAllowed)
    {
        var expected = Roles.Where(r => RolePermissions.For(r).Contains(permission)).Union(alsoAllowed).Order();

        var allowed = new List<int>();
        foreach (var role in Roles)
        {
            if (await AllowsAsync(controller, action, role)) allowed.Add(role);
        }

        Assert.Equal(expected, allowed);
    }

    private static async Task<bool> AllowsAsync(Type controller, string action, int role)
    {
        var id = Guid.NewGuid();
        var users = new Mock<IUserRepository>();
        users.Setup(u => u.GetByIdAsync(id)).ReturnsAsync(new User
        {
            UserID = id, Email = "x@dbtc-cebu.edu.ph", FirebaseUID = "x", Role = role, IsActive = true
        });
        var http = new DefaultHttpContext
        {
            RequestServices = new ServiceCollection().AddSingleton(users.Object).BuildServiceProvider()
        };
        http.Items["user_id"] = id;
        http.Items["role"] = role;

        var filters = controller.GetCustomAttributes().Concat(controller.GetMethod(action)!.GetCustomAttributes())
            .OfType<IAsyncActionFilter>().ToList();
        Assert.NotEmpty(filters);

        foreach (var filter in filters)
        {
            var context = new ActionExecutingContext(
                new ActionContext(http, new RouteData(), new ActionDescriptor()), [], new Dictionary<string, object?>(), new object());
            bool passed = false;
            await filter.OnActionExecutionAsync(context, () =>
            {
                passed = true;
                return Task.FromResult(new ActionExecutedContext(context, [], new object()));
            });
            if (!passed) return false;
        }
        return true;
    }
}
