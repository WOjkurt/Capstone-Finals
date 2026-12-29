using System.ComponentModel.DataAnnotations;
using Api.Common;
using Api.Constants;
using Api.DTOs.Enrollment;

namespace Api.Services;

/// <summary>
/// What an application from the public page must hold, the same as the page itself asks for. The
/// endpoint is open, so anything can be posted to it, and whatever is missing here reaches the
/// Registrar as a form they cannot save and an applicant who is no longer there to ask.
///
/// Not on the DTO: the Google Forms webhook posts the same shape, and nobody is waiting behind it
/// to correct an answer.
/// </summary>
public static class PublicApplicationRules
{
    private const int YoungestApplicant = 12;
    private const int MostSiblings = 20;

    private sealed record Rule<T>(string Label, Func<T, string?> Get, int Max, bool Required = false, ValidationAttribute? Check = null);

    private static readonly Rule<ResponseFormDataDto>[] Personal =
    {
        new("Last name", f => f.LastName, ValidationConstants.NameMax, true, new PersonNameAttribute()),
        new("First name", f => f.FirstName, ValidationConstants.NameMax, true, new PersonNameAttribute()),
        new("Middle name", f => f.MiddleName, ValidationConstants.ShortMax, Check: new PersonNameAttribute()),
        new("Suffix", f => f.Suffix, ValidationConstants.ShortMax, Check: new PersonNameAttribute()),
        new("Place of birth", f => f.PlaceOfBirth, ValidationConstants.AddressMax),
        new("Sex", f => f.Sex, ValidationConstants.ShortMax, true),
        new("Gender", f => f.Gender, ValidationConstants.ShortMax),
        new("Civil status", f => f.CivilStatus, ValidationConstants.ShortMax, true),
        new("Nationality", f => f.Nationality, ValidationConstants.ShortMax, true),
        new("Religion", f => f.Religion, ValidationConstants.ShortMax),
        new("Blood type", f => f.BloodType, ValidationConstants.ShortMax),
        new("Facebook name", f => f.FacebookName, ValidationConstants.NameMax),
    };

    private static readonly Rule<ResponseFormDataDto>[] Address =
    {
        new("Mobile number", f => f.MobileNumber, ValidationConstants.PhoneMax, true, new MobileNumberAttribute()),
        new("House no. / street", f => f.HouseStreet, ValidationConstants.LongAddressMax),
        new("Province", f => f.Province, ValidationConstants.AddressMax, true),
        new("City / municipality", f => f.CityOfMunicipality, ValidationConstants.AddressMax, true),
        new("Barangay", f => f.Barangay, ValidationConstants.AddressMax, true),
        new("ZIP code", f => f.ZipCode, ValidationConstants.ZipCodeMax, true, new ZipCodeAttribute()),
        new("Provincial house no. / street", f => f.ProvHouseStreet, ValidationConstants.AddressMax),
        new("Provincial province", f => f.ProvProvince, ValidationConstants.AddressMax),
        new("Provincial city / municipality", f => f.ProvCityMunicipality, ValidationConstants.AddressMax),
        new("Provincial barangay", f => f.ProvBarangay, ValidationConstants.AddressMax),
        new("Provincial ZIP code", f => f.ProvZipCode, ValidationConstants.ZipCodeMax, Check: new ZipCodeAttribute()),
    };

    private static readonly Rule<ResponseFormDataDto>[] Schooling =
    {
        new("Last school attended", f => f.LastSchoolAttended, ValidationConstants.LongAddressMax, true),
        new("School address", f => f.SchoolAddress, ValidationConstants.LongAddressMax),
        new("Track / strand", f => f.ProgramTrackStrand, ValidationConstants.AddressMax),
        new("Birth order", f => f.BirthOrder, ValidationConstants.ShortMax),
        new("Family status", f => f.FamilyStatus, ValidationConstants.ShortMax),
        new("Medicines you take now", f => f.OngoingMedications, ValidationConstants.NotesMax),
        new("Developmental conditions", f => f.DevelopmentalConditions, ValidationConstants.NotesMax),
        new("Other medical diagnosis", f => f.OtherMedicalDiagnosis, ValidationConstants.NotesMax),
        new("Family medical history notes", f => f.FamilyMedicalConditionsNotes, ValidationConstants.NotesMax),
    };

    private static readonly Rule<ResponseFormDataDto>[] Transferring =
    {
        new("Previous college", f => f.PreviousCollege, ValidationConstants.AddressMax, true),
        new("Previous course", f => f.PreviousCourse, ValidationConstants.AddressMax, true),
        new("Previous student number", f => f.PreviousStudentID, ValidationConstants.ShortMax),
    };

    private static readonly Rule<ResponseContactDto>[] Contact =
    {
        new("last name", c => c.LastName, ValidationConstants.NameMax, true, new PersonNameAttribute()),
        new("first name", c => c.FirstName, ValidationConstants.NameMax, true, new PersonNameAttribute()),
        new("middle name", c => c.MiddleName, ValidationConstants.NameMax, Check: new PersonNameAttribute()),
        new("contact number", c => c.ContactNo, ValidationConstants.PhoneMax, true, new PhoneNumberAttribute()),
        new("occupation", c => c.Occupation, ValidationConstants.AddressMax),
        new("email", c => c.Email, 320),
        new("workplace", c => c.Workplace, ValidationConstants.AddressMax),
        new("Facebook account", c => c.FacebookAccount, ValidationConstants.NameMax),
        new("relationship to you", c => c.GuardianRelationshipDescription, ValidationConstants.AddressMax),
    };

    /// <summary>Throws the first problem found, in the order the page asks the questions.</summary>
    public static void Check(ResponseFormDataDto form, IEnumerable<ResponseContactDto> contacts, bool transferee, DateOnly today)
    {
        Clean(form);
        Apply(Personal, form, "");

        var born = DateOnly.Parse(form.DateOfBirth!);
        if (born > today) throw new InvalidOperationException("Date of birth cannot be in the future.");
        if (Ages.On(form.DateOfBirth, today) is not (>= YoungestApplicant and <= 100))
        {
            throw new InvalidOperationException("Date of birth does not look right. Please check the year.");
        }

        var lrn = LrnHelper.Normalize(form.LRN);
        if (!lrn.IsValid) throw new InvalidOperationException($"{lrn.ErrorMessage} Correct it, or leave it empty.");

        Apply(Address, form, "");

        var seen = new HashSet<int>();
        foreach (var contact in contacts)
        {
            var who = contact.RelationType switch
            {
                1 => "Father",
                2 => "Mother",
                3 => "Guardian",
                _ => throw new InvalidOperationException("Say whether each contact is your father, mother or guardian."),
            };
            if (!seen.Add(contact.RelationType))
            {
                throw new InvalidOperationException($"{who} is given twice. Please keep one.");
            }
            contact.FirstName = Name(contact.FirstName) ?? "";
            contact.MiddleName = Name(contact.MiddleName);
            contact.LastName = Name(contact.LastName) ?? "";
            contact.ContactNo = PhoneAndZip.CleanPhone(contact.ContactNo) ?? "";
            Apply(Contact, contact, $"{who}'s ");
            if (contact.DateOfBirth is { Length: > 0 } date && DateOnly.Parse(date) > today)
            {
                throw new InvalidOperationException($"{who}'s date of birth cannot be in the future.");
            }
        }

        Apply(Schooling, form, "");
        // The school year is stored as the year it ends, and the one running now ends next year.
        var lastYear = DateOnly.Parse(form.YearGraduated!).Year;
        if (lastYear > today.Year + 1 || lastYear <= born.Year)
        {
            throw new InvalidOperationException("Year of last school attended does not look right. Please check it.");
        }
        if (form.NumberOfSiblings is < 0 or > MostSiblings)
        {
            throw new InvalidOperationException($"Number of siblings must be from 0 to {MostSiblings}.");
        }
        if (transferee) Apply(Transferring, form, "");
    }

    /// <summary>Anything written in this contact's card. An untouched one is not a contact.</summary>
    public static bool IsBlank(ResponseContactDto contact) =>
        Contact.All(rule => string.IsNullOrWhiteSpace(rule.Get(contact))) && string.IsNullOrWhiteSpace(contact.DateOfBirth);

    // Checked in the spelling that will be saved: "José" is fine, "+63 917…" is a mobile number.
    private static void Clean(ResponseFormDataDto form)
    {
        form.FirstName = Name(form.FirstName) ?? "";
        form.MiddleName = Name(form.MiddleName);
        form.LastName = Name(form.LastName) ?? "";
        form.Suffix = Name(form.Suffix);
        form.MobileNumber = PhoneAndZip.CleanPhone(form.MobileNumber);
        form.ZipCode = PhoneAndZip.CleanZip(form.ZipCode);
        form.ProvZipCode = PhoneAndZip.CleanZip(form.ProvZipCode);
    }

    private static string? Name(string? value) => value is null ? null : PersonNameText.Plain(value).Trim();

    private static void Apply<T>(IEnumerable<Rule<T>> rules, T form, string whose)
    {
        foreach (var rule in rules)
        {
            var label = whose + rule.Label;
            var value = rule.Get(form)?.Trim() ?? "";
            if (value.Length == 0)
            {
                if (rule.Required) throw new InvalidOperationException($"{label} is required.");
                continue;
            }
            if (value.Length > rule.Max)
            {
                throw new InvalidOperationException($"{label} is too long. Use {rule.Max} characters or fewer.");
            }
            if (rule.Check is { } check && !check.IsValid(value))
            {
                throw new InvalidOperationException(check.FormatErrorMessage(label));
            }
        }
    }
}
