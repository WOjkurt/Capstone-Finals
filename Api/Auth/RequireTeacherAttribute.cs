using Api.Repositories;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;

namespace Api.Auth;

/// <summary>
/// Lets in whoever can be put in front of a class: a Teacher (3) or a Program Head (4). A Program
/// Head can be assigned to a class (ClassesController.AssignTeacher lets them take one of their
/// own program's majors), and once assigned they have to be able to grade it. This only opens the
/// door; GradeService still refuses anyone who is not the class's assigned teacher.
/// </summary>
[AttributeUsage(AttributeTargets.Class | AttributeTargets.Method, AllowMultiple = false)]
public class RequireTeacherAttribute : Attribute, IAsyncActionFilter, IOrderedFilter
{
    public int Order => AuthFilterOrder.RoleCheck;

    public async Task OnActionExecutionAsync(ActionExecutingContext context, ActionExecutionDelegate next)
    {
        var httpContext = context.HttpContext;

        if (!httpContext.Items.TryGetValue("user_id", out var userIdObj) || userIdObj is not Guid userId || userId == Guid.Empty)
        {
            context.Result = new ObjectResult(new { message = "Authentication required." })
            {
                StatusCode = StatusCodes.Status401Unauthorized
            };
            return;
        }

        var userRepo = httpContext.RequestServices.GetRequiredService<IUserRepository>();
        var user = await userRepo.GetByIdAsync(userId);

        if (user is null || (user.Role != RoleUtils.Teacher && user.Role != RoleUtils.ProgramHead))
        {
            context.Result = new ObjectResult(new { message = "Access denied. Only a class's assigned teacher can submit its grades." })
            {
                StatusCode = StatusCodes.Status403Forbidden
            };
            return;
        }

        await next();
    }
}
