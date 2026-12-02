using System.ComponentModel.DataAnnotations;
using System.Text.Json;
using Api.DTOs.Enrollment;
using Api.Services;
using Xunit;

namespace Api.Tests;

/// <summary>
/// Every locked field must survive being empty.
///
/// <para>
/// A field in <see cref="ReenrollmentService.LockedFields"/> is server-authoritative: whatever
/// the client sends is discarded and the value copied from the student's record. The student is
/// shown the API's own payload and cannot edit these, so a 400 on one is a dead end with nothing
/// to fix. Real records hold '' for "no suffix", "no middle name" and "never went to college",
/// and a student with no enrollment form on file has every one of them empty.
/// </para>
/// <para>
/// This was fixed once, field by field, and <c>LastSchoolAttended</c> was missed -- it refused a
/// first form in the live system on 2026-12-03 over a box the form did not even draw. Checking
/// the whole list at once is the only way that stays fixed as fields are added.
/// </para>
/// <para>
/// FirstName, LastName and Sex are deliberately excluded: '' there is broken data for the
/// Registrar to repair, not something to wave through.
/// </para>
/// </summary>
public class LockedFieldsAcceptEmptyTests
{
    private static readonly HashSet<string> StrictOnPurpose = new()
    {
        nameof(EnrollmentFormDto.FirstName),
        nameof(EnrollmentFormDto.LastName),
        nameof(EnrollmentFormDto.Sex),
    };

    /// <summary>Every locked string field at once, all empty: the first-form case exactly.</summary>
    [Fact]
    public void EveryLockedStringField_IsAcceptedEmpty()
    {
        var form = FormWithEverythingLockedEmpty();

        var results = new List<ValidationResult>();
        Validator.TryValidateObject(form, new ValidationContext(form), results, validateAllProperties: true);

        var refused = results.SelectMany(r => r.MemberNames).Distinct().OrderBy(n => n).ToList();
        Assert.True(refused.Count == 0,
            "These locked fields refuse an empty value, which a student cannot fix: " +
            string.Join(", ", refused));
    }

    /// <summary>Named one by one, so a failure says which field broke.</summary>
    [Theory]
    [MemberData(nameof(LockedStringFields))]
    public void ALockedStringField_IsAcceptedEmpty(string name)
    {
        var form = FormWithEverythingLockedEmpty();
        var refused = Problems(form).Contains(name);
        Assert.False(refused, $"{name} is locked but refuses an empty value.");
    }

    public static TheoryData<string> LockedStringFields()
    {
        var data = new TheoryData<string>();
        foreach (var name in ReenrollmentService.LockedFields)
        {
            if (StrictOnPurpose.Contains(name)) continue;
            if (typeof(EnrollmentFormDto).GetProperty(name)?.PropertyType == typeof(string)) data.Add(name);
        }
        return data;
    }

    private static List<string> Problems(EnrollmentFormDto form)
    {
        var results = new List<ValidationResult>();
        Validator.TryValidateObject(form, new ValidationContext(form), results, validateAllProperties: true);
        return results.SelectMany(r => r.MemberNames).Distinct().ToList();
    }

    /// <summary>A form that is valid apart from the locked fields, which are all empty.</summary>
    private static EnrollmentFormDto FormWithEverythingLockedEmpty()
    {
        const string json = """
        {"firstName":"Ana","middleName":"","lastName":"Cruz","suffix":"","dateOfBirth":"2007-05-01",
         "placeOfBirth":"","sex":"Female","civilStatus":"Single","nationality":"Filipino",
         "mobileNumber":"09171234567","barangay":"b","cityMunicipality":"c","province":"p","zipCode":"6000",
         "lastSchoolAttended":"","schoolAddress":"","yearGraduated":"","programTrackStrand":"",
         "previousCollege":"","previousCourse":"","previousStudentID":"","lrn":"","yearLevel":1}
        """;
        return JsonSerializer.Deserialize<EnrollmentFormDto>(
            json, new JsonSerializerOptions(JsonSerializerDefaults.Web))!;
    }
}
