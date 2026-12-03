using System.ComponentModel.DataAnnotations;
using Api.Auth;
using Api.DTOs.Admin;

namespace Api.Tests;

/// <summary>
/// The Accounting role existed in the API, the row-level security policies and the Registrar
/// app's navigation long before staff management could create one: the create and update DTOs
/// capped Role at 6, so a role-7 request failed model validation before any service saw it, and
/// an Accounting account could only be made by editing the database by hand. These tests pin the
/// range open, since the cap was the whole defect.
/// </summary>
public class AccountingStaffCreationTests
{
    private static List<ValidationResult> Problems(object dto)
    {
        var results = new List<ValidationResult>();
        Validator.TryValidateObject(dto, new ValidationContext(dto), results, validateAllProperties: true);
        return results;
    }

    private static bool RoleRejected(List<ValidationResult> problems) =>
        problems.Any(r => r.MemberNames.Contains("Role"));

    private static CreateStaffDto NewStaff(int role) => new()
    {
        Email = "accounting@dbtc-cebu.edu.ph",
        Firstname = "Ana",
        Lastname = "Cruz",
        Role = role
    };

    [Fact]
    public void CreateStaffDto_AcceptsAccounting()
    {
        Assert.False(RoleRejected(Problems(NewStaff(RoleUtils.Accounting))));
    }

    [Fact]
    public void UpdateStaffDto_AcceptsAccounting()
    {
        var dto = new UpdateStaffDto { Role = RoleUtils.Accounting };
        Assert.False(RoleRejected(Problems(dto)));
    }

    [Fact]
    public void CreateStaffDto_StillRejectsRolesAboveAccounting()
    {
        // 7 is the last role there is. Widening the range must not open it to anything beyond.
        Assert.True(RoleRejected(Problems(NewStaff(8))));
        Assert.True(RoleRejected(Problems(NewStaff(0))));
    }

    [Fact]
    public void UpdateStaffDto_StillRejectsRolesAboveAccounting()
    {
        Assert.True(RoleRejected(Problems(new UpdateStaffDto { Role = 8 })));
        Assert.True(RoleRejected(Problems(new UpdateStaffDto { Role = 0 })));
    }
}
