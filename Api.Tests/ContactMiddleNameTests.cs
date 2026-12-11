using Api.Domain.Enrollment;
using Api.DTOs.Enrollment;
using Api.Services;
using Xunit;

namespace Api.Tests;

/// <summary>
/// A father's, mother's or guardian's middle name, asked for on both enrollment forms: it is kept
/// when saved, read back the same, and a change to it counts as a change to that contact.
/// </summary>
public class ContactMiddleNameTests
{
    private static ContactDto Father(string? middle) => new()
    {
        FirstName = "Juan", MiddleName = middle, LastName = "Reyes", RelationType = 1, ContactNo = "09171234567",
    };

    [Fact]
    public void MiddleName_IsSavedAndReadBack()
    {
        var entity = EnrollmentFormMapping.ToEntity(Father(" Dolores "), Guid.NewGuid());
        Assert.Equal("Dolores", entity.MiddleName);
        Assert.Equal("Dolores", EnrollmentFormMapping.ToDto(entity).MiddleName);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    public void NoMiddleName_IsStoredAsNothing(string? middle)
    {
        Assert.Null(EnrollmentFormMapping.ToEntity(Father(middle), Guid.NewGuid()).MiddleName);
    }

    [Fact]
    public void ChangingOnlyTheMiddleName_IsAChangeToThatContact()
    {
        var form = System.Text.Json.JsonSerializer.Deserialize<EnrollmentFormDto>(
            """
            {"firstName":"Ana","middleName":"","lastName":"Cruz","suffix":"","dateOfBirth":"2007-05-01",
             "placeOfBirth":"","sex":"Female","civilStatus":"Single","nationality":"Filipino",
             "mobileNumber":"09171234567","barangay":"b","cityMunicipality":"c","province":"p","zipCode":"6000",
             "lastSchoolAttended":"","schoolAddress":"","yearGraduated":"","programTrackStrand":"",
             "previousCollege":"","previousCourse":"","previousStudentID":"","lrn":"","yearLevel":1}
            """,
            new System.Text.Json.JsonSerializerOptions(System.Text.Json.JsonSerializerDefaults.Web))!;
        var before = new List<Contact> { EnrollmentFormMapping.ToEntity(Father(null), Guid.NewGuid()) };

        Assert.Empty(ReenrollmentService.ChangedFields(form, form, before, [Father(null)]));
        Assert.Equal(new[] { "Father" }, ReenrollmentService.ChangedFields(form, form, before, [Father("Dolores")]));
    }

    [Fact]
    public void MiddleName_FollowsTheNameRule()
    {
        var bad = Father("D0l0res!");
        var results = new List<System.ComponentModel.DataAnnotations.ValidationResult>();
        var ok = System.ComponentModel.DataAnnotations.Validator.TryValidateObject(
            bad, new System.ComponentModel.DataAnnotations.ValidationContext(bad), results, validateAllProperties: true);
        Assert.False(ok);
        Assert.Contains(results, r => r.MemberNames.Contains(nameof(ContactDto.MiddleName)));
    }
}
