using System.Text.Json;
using Api.DTOs.Enrollment;
using Xunit;

namespace Api.Tests;

// The Registrar app sends these dates as typed or as they came from the Google Form.
public class EnrollmentFormDatesTests
{
    private static readonly JsonSerializerOptions Web = new(JsonSerializerDefaults.Web);

    private static string Payload(string dob, string yearGraduated, string? contactDob = null) => $$"""
    {"responseID":"7f6f3a4e-3e1b-4a44-9a51-111111111111","programID":1,"termID":"7f6f3a4e-3e1b-4a44-9a51-222222222222",
     "form":{"firstName":"Ana","middleName":"","lastName":"Cruz","suffix":"","dateOfBirth":"{{dob}}","placeOfBirth":"Cebu","sex":"Female",
       "civilStatus":"Single","nationality":"Filipino","mobileNumber":"0912","barangay":"b","cityMunicipality":"c","province":"p","zipCode":"6000",
       "lastSchoolAttended":"s","schoolAddress":"a","yearGraduated":"{{yearGraduated}}","previousCollege":"","previousCourse":"","yearLevel":1},
     "contacts":[{"firstName":"Mama","lastName":"Cruz","relationType":2,"occupation":"","contactNo":"0912"{{(contactDob == null ? "" : $",\"dateOfBirth\":\"{contactDob}\"")}}}]}
    """;

    [Theory]
    [InlineData("2007-05-01", "2024-05-30", 2007, 5, 1, 2024, 5, 30)]
    [InlineData("5/1/2007", "2024", 2007, 5, 1, 2024, 1, 1)]
    [InlineData("05/01/2007", "3/30/2024", 2007, 5, 1, 2024, 3, 30)]
    [InlineData("May 1, 2007", "2024-05", 2007, 5, 1, 2024, 5, 1)]
    public void FormDates_AcceptTheWaysPeopleWriteThem(string dob, string grad, int y, int m, int d, int gy, int gm, int gd)
    {
        var dto = JsonSerializer.Deserialize<CreateEnrollmentApplicationDto>(Payload(dob, grad), Web)!;

        Assert.Equal(new DateOnly(y, m, d), dto.Form.DateOfBirth);
        Assert.Equal(new DateOnly(gy, gm, gd), dto.Form.YearGraduated);
    }

    [Fact]
    public void EmptyDates_AreLeftEmpty()
    {
        var dto = JsonSerializer.Deserialize<CreateEnrollmentApplicationDto>(Payload("2007-05-01", "", ""), Web)!;

        Assert.Equal(default, dto.Form.YearGraduated);
        Assert.Null(dto.Contacts.Single().DateOfBirth);
    }

    [Fact]
    public void TheErrorShown_NamesTheProblem_NotTheDtoField()
    {
        var state = new Microsoft.AspNetCore.Mvc.ModelBinding.ModelStateDictionary();
        state.AddModelError("dto", "The dto field is required.");
        state.AddModelError("$.form.yearGraduated", "\"last year\" is not a date we can read.");
        Assert.Equal("\"last year\" is not a date we can read.", Api.Common.ValidationMessage.First(state));

        var plain = new Microsoft.AspNetCore.Mvc.ModelBinding.ModelStateDictionary();
        plain.AddModelError("Name", "The Name field is required.");
        Assert.Equal("The Name field is required.", Api.Common.ValidationMessage.First(plain));
        Assert.Equal("Invalid request.", Api.Common.ValidationMessage.First(new Microsoft.AspNetCore.Mvc.ModelBinding.ModelStateDictionary()));
    }

    [Fact]
    public void ADateThatCannotBeRead_SaysWhatToType()
    {
        var ex = Assert.Throws<JsonException>(() => JsonSerializer.Deserialize<CreateEnrollmentApplicationDto>(Payload("2007-05-01", "last year"), Web));

        Assert.Contains("last year", ex.Message);
        Assert.Contains("yearGraduated", ex.Path);
    }

    /// <summary>
    /// What the API writes for an unset date, it must be able to read back.
    ///
    /// <para>
    /// A student with no enrollment form on file is handed a seeded form, and every date nobody
    /// ever collected is the default <see cref="DateOnly"/>. The converter wrote that out as
    /// "0001-01-01" while its own reader rejected any year before 1900, so the form came back
    /// refused with *"0001-01-01" is not a date we can read* -- about a box the student had never
    /// touched. There was nothing they could type to get past it. Found in the live system on
    /// 2026-12-03, on Year Graduated.
    /// </para>
    /// </summary>
    [Fact]
    public void AnUnsetDate_SurvivesTheRoundTrip()
    {
        // A form with no year graduated, exactly as a seeded first form arrives.
        var form = JsonSerializer.Deserialize<CreateEnrollmentApplicationDto>(
            Payload("2007-05-01", ""), Web)!.Form;
        Assert.Equal(default, form.YearGraduated);

        // What the API hands the student.
        var json = JsonSerializer.Serialize(form, Web);

        // Not the bare default date: Read refuses anything before 1900.
        Assert.DoesNotContain("0001-01-01", json);

        // And what comes back when the student submits it unchanged.
        var back = JsonSerializer.Deserialize<EnrollmentFormDto>(json, Web)!;
        Assert.Equal(default, back.YearGraduated);
        Assert.Equal(new DateOnly(2007, 5, 1), back.DateOfBirth);
    }

    /// <summary>
    /// Accepted on the way in too, because older builds wrote it and a client handed one sends it
    /// straight back.
    /// </summary>
    [Theory]
    [InlineData("0001-01-01")]
    [InlineData("")]
    public void TheDefaultDateIsReadAsNotGiven(string text)
    {
        var dto = JsonSerializer.Deserialize<CreateEnrollmentApplicationDto>(
            Payload("2007-05-01", text), Web)!;

        Assert.Equal(default, dto.Form.YearGraduated);
        Assert.Equal(new DateOnly(2007, 5, 1), dto.Form.DateOfBirth);
    }

    /// <summary>A year the office could not have meant is still refused.</summary>
    [Theory]
    [InlineData("0002-01-01")]
    [InlineData("1899-12-31")]
    [InlineData("last year")]
    public void AnImpossibleDateIsStillRefused(string text) =>
        Assert.Throws<JsonException>(() => JsonSerializer.Deserialize<CreateEnrollmentApplicationDto>(
            Payload("2007-05-01", text), Web));
}
