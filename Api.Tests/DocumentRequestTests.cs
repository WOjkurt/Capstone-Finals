using Api.Auth;
using Api.Domain.Enrollment;
using Api.Domain.IdentityAccess;
using Api.DTOs.Documents;
using Api.Repositories;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Api.Tests;

/// <summary>
/// The log of documents the office was asked for and handed out. Before it, releasing a
/// transcript left no trace anywhere: the documents are built in the browser, so nothing about a
/// release ever reached the server.
/// </summary>
public class DocumentRequestTests : IDisposable
{
    private readonly AppDbContext _context;
    private readonly DocumentRequestService _service;
    private readonly Guid _student = Guid.NewGuid();
    private readonly Guid _other = Guid.NewGuid();
    private readonly Guid _clerk = Guid.NewGuid();
    private readonly Guid _registrar = Guid.NewGuid();

    public DocumentRequestTests()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(databaseName: Guid.NewGuid().ToString())
            .Options;
        _context = new TestAppDbContext(options);
        _service = new DocumentRequestService(_context);

        AddPerson(_student, "Ana", "Cruz", RoleUtils.Student, "2024-00001");
        AddPerson(_other, "Ben", "Reyes", RoleUtils.Student, "2024-00002");
        AddPerson(_clerk, "Cita", "Lim", RoleUtils.Registrar, null);
        AddPerson(_registrar, "Dina", "Ong", RoleUtils.Registrar, null);
        _context.SaveChanges();
    }

    private void AddPerson(Guid id, string first, string last, int role, string? studentId)
    {
        _context.Users.Add(new User { UserID = id, FirebaseUID = "fb" + id, Email = $"{first}@dbtc-cebu.edu.ph", Role = role, IsActive = true });
        _context.UserDetails.Add(new UserDetails { UserDetailID = Guid.NewGuid(), UserID = id, Firstname = first, Lastname = last, StudentID = studentId });
    }

    public void Dispose()
    {
        _context.Database.EnsureDeleted();
        _context.Dispose();
    }

    private static RecordDocumentRequestDto Request(string kind = DocumentKinds.TranscriptOfRecords) => new()
    {
        DocumentKind = kind,
        RequestedBy = "The student",
        Purpose = "for employment",
        Copies = 1,
    };

    // ── Taking the request down ──────────────────────────────────────────────

    [Fact]
    public async Task ARequestIsRecordedAgainstTheStudent_AndStartsOutstanding()
    {
        var row = await _service.RecordAsync(_student, Request(), _clerk);

        Assert.Equal(DocumentKinds.TranscriptOfRecords, row.DocumentKind);
        Assert.Equal("Transcript of Records", row.DocumentLabel);
        Assert.Equal(_student, row.StudentUserId);
        Assert.Equal("Ana Cruz", row.StudentName);
        Assert.Equal("2024-00001", row.StudentNumber);
        Assert.Equal("Cita Lim", row.RecordedByName);
        Assert.False(row.IsReleased);
        Assert.Null(row.ReleasedAt);
        Assert.Null(row.ReleasedByName);
    }

    /// <summary>
    /// The counter case: asked for and printed in the same breath. If that took two entries the
    /// log would simply stop being kept.
    /// </summary>
    [Fact]
    public async Task RecordedAndReleasedAtOnce_IsBothInOneRow()
    {
        var dto = Request();
        dto.ReleaseNow = true;
        dto.ReleaseNote = "Printed, picked up at the counter";

        var row = await _service.RecordAsync(_student, dto, _clerk);

        Assert.True(row.IsReleased);
        Assert.Equal("Cita Lim", row.ReleasedByName);
        Assert.Equal("Printed, picked up at the counter", row.ReleaseNote);
        Assert.Equal(row.RecordedAt, row.ReleasedAt);
    }

    [Fact]
    public async Task ADocumentForSomebodyWhoIsNotAStudent_IsRefused()
    {
        await Assert.ThrowsAsync<KeyNotFoundException>(() => _service.RecordAsync(_registrar, Request(), _clerk));
        await Assert.ThrowsAsync<KeyNotFoundException>(() => _service.RecordAsync(Guid.NewGuid(), Request(), _clerk));
    }

    [Fact]
    public async Task TheNotesAreTrimmed_AndBlankOnesStoredAsNothing()
    {
        var dto = Request();
        dto.RequestedBy = "   ";
        dto.Purpose = "  for transfer to USC  ";
        dto.Note = "";

        var row = await _service.RecordAsync(_student, dto, _clerk);

        Assert.Null(row.RequestedBy);
        Assert.Null(row.Note);
        Assert.Equal("for transfer to USC", row.Purpose);
    }

    // ── Handing it over ──────────────────────────────────────────────────────

    [Fact]
    public async Task ReleasingRecordsWhoHandedItOver_AndWhen()
    {
        var row = await _service.RecordAsync(_student, Request(), _clerk);
        var before = DateTime.UtcNow;

        var released = await _service.ReleaseAsync(row.RequestId, new ReleaseDocumentRequestDto { Note = "2 copies" }, _registrar);

        Assert.True(released.IsReleased);
        Assert.Equal("Dina Ong", released.ReleasedByName);
        Assert.Equal("Cita Lim", released.RecordedByName);  // whoever took it down is kept
        Assert.Equal("2 copies", released.ReleaseNote);
        Assert.True(released.ReleasedAt >= before);
    }

    /// <summary>
    /// Releasing twice would overwrite the date and the name of whoever did it first, which is
    /// the one fact the office is asked to account for. A second copy is a second request.
    /// </summary>
    [Fact]
    public async Task ReleasingTwice_IsRefused_AndKeepsTheFirstRelease()
    {
        var row = await _service.RecordAsync(_student, Request(), _clerk);
        var first = await _service.ReleaseAsync(row.RequestId, new ReleaseDocumentRequestDto(), _clerk);

        var ex = await Assert.ThrowsAsync<InvalidOperationException>(
            () => _service.ReleaseAsync(row.RequestId, new ReleaseDocumentRequestDto(), _registrar));

        Assert.Contains("already released", ex.Message);
        var stored = await _context.DocumentRequests.AsNoTracking().SingleAsync(d => d.RequestID == row.RequestId);
        Assert.Equal(_clerk, stored.ReleasedByUserID);
        Assert.Equal(first.ReleasedAt, stored.ReleasedAt);
    }

    [Fact]
    public async Task ReleasingSomethingNotOnFile_IsRefused()
        => await Assert.ThrowsAsync<KeyNotFoundException>(
            () => _service.ReleaseAsync(Guid.NewGuid(), new ReleaseDocumentRequestDto(), _clerk));

    // ── The two lists the office works from ──────────────────────────────────

    [Fact]
    public async Task OneStudentsList_IsNewestFirst_AndOnlyTheirs()
    {
        await _service.RecordAsync(_student, Request(DocumentKinds.CertificateOfEnrollment), _clerk);
        await _service.RecordAsync(_other, Request(DocumentKinds.TranscriptOfRecords), _clerk);
        await _service.RecordAsync(_student, Request(DocumentKinds.ResidencySheet), _clerk);

        var list = await _service.GetByStudentAsync(_student);

        Assert.Equal(2, list.Count);
        Assert.All(list, r => Assert.Equal(_student, r.StudentUserId));
        Assert.True(list[0].RecordedAt >= list[1].RecordedAt);
    }

    [Fact]
    public async Task TheOfficeWideList_PutsOutstandingAheadOfHistory()
    {
        var done = await _service.RecordAsync(_student, Request(DocumentKinds.CertificateOfGrades), _clerk);
        await _service.ReleaseAsync(done.RequestId, new ReleaseDocumentRequestDto(), _clerk);
        var waiting = await _service.RecordAsync(_other, Request(DocumentKinds.TranscriptOfRecords), _clerk);

        var all = await _service.GetAllAsync(outstandingOnly: false, kind: null, limit: 100);

        Assert.Equal(waiting.RequestId, all[0].RequestId);
        Assert.Equal(done.RequestId, all[1].RequestId);
    }

    [Fact]
    public async Task TheOutstandingQueue_LeavesOutWhatHasGoneOut()
    {
        var done = await _service.RecordAsync(_student, Request(), _clerk);
        await _service.ReleaseAsync(done.RequestId, new ReleaseDocumentRequestDto(), _clerk);
        var waiting = await _service.RecordAsync(_other, Request(), _clerk);

        var queue = await _service.GetAllAsync(outstandingOnly: true, kind: null, limit: 100);

        Assert.Single(queue);
        Assert.Equal(waiting.RequestId, queue[0].RequestId);
    }

    [Fact]
    public async Task TheListCanBeNarrowedToOneDocument_AndAnUnknownKindIsIgnoredRatherThanEmptying()
    {
        await _service.RecordAsync(_student, Request(DocumentKinds.TranscriptOfRecords), _clerk);
        await _service.RecordAsync(_student, Request(DocumentKinds.ResidencySheet), _clerk);

        Assert.Single(await _service.GetAllAsync(false, DocumentKinds.TranscriptOfRecords, 100));
        Assert.Equal(2, (await _service.GetAllAsync(false, "NotADocument", 100)).Count);
    }

    [Fact]
    public async Task TheListIsCapped_SoItCannotAskForTheWholeTable()
    {
        for (var i = 0; i < 5; i++) await _service.RecordAsync(_student, Request(), _clerk);

        Assert.Equal(2, (await _service.GetAllAsync(false, null, 2)).Count);
        // A nonsense limit is clamped into range rather than returning nothing or everything.
        Assert.Single(await _service.GetAllAsync(false, null, 0));
        Assert.Single(await _service.GetAllAsync(false, null, -10));
        Assert.True((await _service.GetAllAsync(false, null, int.MaxValue)).Count <= DocumentRequestService.MaxLimit);
    }

    // ── Printing records itself ──────────────────────────────────────────────
    //
    // The documents are built in the browser, so a release is only ever something the app
    // reports. These are the two shapes that report takes.

    /// <summary>The counter case: printed without anybody having asked in advance.</summary>
    [Fact]
    public async Task PrintingWithNothingOutstanding_RecordsAReleaseOfItsOwn()
    {
        var row = await _service.RecordPrintedAsync(_student, DocumentKinds.TranscriptOfRecords, null, "Printed", _clerk);

        Assert.True(row.IsReleased);
        Assert.Equal("Cita Lim", row.ReleasedByName);
        Assert.Equal(1, await _context.DocumentRequests.CountAsync());
    }

    /// <summary>
    /// Asked for on Monday, printed on Thursday. That has to close the Monday request rather
    /// than file a second row beside it, or the counter's queue fills with things already handed
    /// over and stops being worth looking at.
    /// </summary>
    [Fact]
    public async Task PrintingSomethingAlreadyAskedFor_ClosesThatRequest_RatherThanAddingAnother()
    {
        var asked = await _service.RecordAsync(_student, Request(), _clerk);

        var released = await _service.RecordPrintedAsync(_student, DocumentKinds.TranscriptOfRecords, null, null, _registrar);

        Assert.Equal(asked.RequestId, released.RequestId);
        Assert.True(released.IsReleased);
        Assert.Equal("Dina Ong", released.ReleasedByName);
        Assert.Equal("for employment", released.Purpose);   // what they asked for is kept
        Assert.Equal(1, await _context.DocumentRequests.CountAsync());
        Assert.Empty(await _service.GetAllAsync(outstandingOnly: true, kind: null, limit: 100));
    }

    [Fact]
    public async Task PrintingClosesTheOldestOutstandingRequest_AndLeavesTheRestAlone()
    {
        var first = await _service.RecordAsync(_student, Request(), _clerk);
        var second = await _service.RecordAsync(_student, Request(), _clerk);

        var released = await _service.RecordPrintedAsync(_student, DocumentKinds.TranscriptOfRecords, null, null, _clerk);

        Assert.Equal(first.RequestId, released.RequestId);
        var stillWaiting = await _service.GetAllAsync(outstandingOnly: true, kind: null, limit: 100);
        Assert.Single(stillWaiting);
        Assert.Equal(second.RequestId, stillWaiting[0].RequestId);
    }

    /// <summary>A different document's outstanding request is not somebody else's to close.</summary>
    [Fact]
    public async Task PrintingOneDocument_DoesNotCloseARequestForAnother()
    {
        var residency = await _service.RecordAsync(_student, Request(DocumentKinds.ResidencySheet), _clerk);

        var released = await _service.RecordPrintedAsync(_student, DocumentKinds.TranscriptOfRecords, null, null, _clerk);

        Assert.NotEqual(residency.RequestId, released.RequestId);
        Assert.Equal(2, await _context.DocumentRequests.CountAsync());
        Assert.Single(await _service.GetAllAsync(outstandingOnly: true, kind: null, limit: 100));
    }

    /// <summary>Nor another student's, even for the same document.</summary>
    [Fact]
    public async Task PrintingForOneStudent_DoesNotCloseAnotherStudentsRequest()
    {
        var bens = await _service.RecordAsync(_other, Request(), _clerk);

        var released = await _service.RecordPrintedAsync(_student, DocumentKinds.TranscriptOfRecords, null, null, _clerk);

        Assert.NotEqual(bens.RequestId, released.RequestId);
        var waiting = await _service.GetAllAsync(outstandingOnly: true, kind: null, limit: 100);
        Assert.Single(waiting);
        Assert.Equal(_other, waiting[0].StudentUserId);
    }

    [Fact]
    public async Task PrintingADocumentThisOfficeDoesNotIssue_IsRefused()
        => await Assert.ThrowsAsync<InvalidOperationException>(
            () => _service.RecordPrintedAsync(_student, "Diploma", null, null, _clerk));

    // ── What the office may ask for ──────────────────────────────────────────

    [Fact]
    public void EveryDocumentThisOfficeAlreadyPrinted_IsOnTheList()
    {
        // The six that could be printed before this log existed, so an old release can be
        // recorded under the right name rather than lumped in as "other".
        Assert.Contains(DocumentKinds.CertificateOfEnrollment, DocumentKinds.All);
        Assert.Contains(DocumentKinds.CertificateOfGrades, DocumentKinds.All);
        Assert.Contains(DocumentKinds.TranscriptOfRecords, DocumentKinds.All);
        Assert.Contains(DocumentKinds.EnrollmentSheet, DocumentKinds.All);
        Assert.Contains(DocumentKinds.EvaluationChecklist, DocumentKinds.All);
        Assert.Contains(DocumentKinds.ResidencySheet, DocumentKinds.All);
    }

    /// <summary>
    /// Good moral is issuable and loggable like any other document. The system holds no conduct
    /// data at all -- the certificate's claim is the office's own word, under the Registrar's
    /// signature -- but the fact that one went out is still recorded here.
    /// </summary>
    [Fact]
    public async Task ACertificateOfGoodMoralIsIssuable_AndIsLoggedLikeAnyOther()
    {
        Assert.True(DocumentKinds.IsKnown(DocumentKinds.CertificateOfGoodMoral));
        Assert.Equal("Certificate of Good Moral Character", DocumentKinds.Label(DocumentKinds.CertificateOfGoodMoral));

        var row = await _service.RecordPrintedAsync(
            _student, DocumentKinds.CertificateOfGoodMoral, "for employment", null, _clerk);

        Assert.True(row.IsReleased);
        Assert.Equal("Certificate of Good Moral Character", row.DocumentLabel);
        Assert.Equal("for employment", row.Purpose);
    }

    [Fact]
    public void EveryKindHasALabel_AndAnUnknownOneReadsAsItself()
    {
        Assert.All(DocumentKinds.All, k => Assert.NotEqual(k, DocumentKinds.Label(k)));
        Assert.Equal("Whatever", DocumentKinds.Label("Whatever"));
        Assert.False(DocumentKinds.IsKnown(null));
        Assert.False(DocumentKinds.IsKnown("CertificateOfSomething"));
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    [InlineData(21)]
    public void AnImpossibleNumberOfCopies_IsRefused(int copies)
    {
        var dto = Request();
        dto.Copies = copies;
        Assert.Contains("Copies", Validate(dto));
    }

    [Fact]
    public void ADocumentThisOfficeDoesNotIssue_IsRefused()
    {
        var dto = Request();
        dto.DocumentKind = "Diploma";
        Assert.Contains("document this office issues", Validate(dto));
    }

    private static string Validate(RecordDocumentRequestDto dto)
    {
        var results = new List<System.ComponentModel.DataAnnotations.ValidationResult>();
        System.ComponentModel.DataAnnotations.Validator.TryValidateObject(
            dto, new System.ComponentModel.DataAnnotations.ValidationContext(dto), results, validateAllProperties: true);
        return string.Join(" | ", results.Select(r => r.ErrorMessage));
    }
}

/// <summary>
/// Every table the API can reach has to be named in the policy script.
///
/// <para>
/// Row-level security is off until it is switched on per table, and a table with it off is fully
/// readable and writable by dbtc_api -- the role every signed-in session runs as, students
/// included. So a new table added by a migration is wide open until somebody remembers rls_02,
/// and nothing in this suite noticed: the other tests use the InMemory provider, which has no
/// policies, and the Postgres-backed ones connect as the table owner, which Postgres exempts.
/// </para>
///
/// <para>
/// This reads the model rather than a list, so it covers tables added after it was written. It
/// is a guard, not proof -- it checks the script says the right thing, not that any database has
/// had it run. RLS_DEPLOYMENT.md is where the running-it part lives.
/// </para>
/// </summary>
public class RowLevelSecurityCoverageTests
{
    /// <summary>EF's own bookkeeping, which holds no data about anybody.</summary>
    private static readonly string[] NotStudentData = { "__EFMigrationsHistory" };

    private static string PolicyScript()
    {
        var dir = AppContext.BaseDirectory;
        while (dir != null && !Directory.Exists(Path.Combine(dir, "Api", "Migrations", "Scripts")))
        {
            dir = Directory.GetParent(dir)?.FullName;
        }
        Assert.NotNull(dir);
        return File.ReadAllText(Path.Combine(dir!, "Api", "Migrations", "Scripts", "rls_02_policies.sql"));
    }

    /// <summary>
    /// The model is built against the Npgsql provider so the table names are the real ones. No
    /// connection is opened -- building a model does not need a database.
    /// </summary>
    private static List<string> TableNames()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql("Host=localhost;Database=none")
            .Options;
        using var context = new AppDbContext(options);
        return context.Model.GetEntityTypes()
            .Select(e => e.GetTableName())
            .Where(t => t != null && !NotStudentData.Contains(t))
            .Select(t => t!)
            .Distinct()
            .OrderBy(t => t)
            .ToList();
    }

    /// <summary>
    /// The tables handled in bulk. rls_02 switches the reference and staff-only tables on inside
    /// <c>FOREACH t IN ARRAY ARRAY[...] LOOP</c> blocks that build the statements with format(),
    /// so their names never appear in an ALTER TABLE line and matching only on literals reports
    /// ten tables as unprotected when they are not.
    /// </summary>
    private static HashSet<string> TablesCoveredByALoop(string sql)
    {
        var covered = new HashSet<string>(StringComparer.Ordinal);
        foreach (var block in sql.Split("FOREACH t IN ARRAY ARRAY[").Skip(1))
        {
            var list = block[..block.IndexOf("] LOOP", StringComparison.Ordinal)];
            foreach (var name in System.Text.RegularExpressions.Regex.Matches(list, @"'([A-Za-z]+)'"))
            {
                covered.Add(((System.Text.RegularExpressions.Match)name).Groups[1].Value);
            }
        }
        return covered;
    }

    [Fact]
    public void EveryTable_HasRowLevelSecurityTurnedOn()
    {
        var sql = PolicyScript();
        var byLoop = TablesCoveredByALoop(sql);

        var missing = TableNames()
            .Where(t => !sql.Contains($"ALTER TABLE \"{t}\" ENABLE ROW LEVEL SECURITY") && !byLoop.Contains(t))
            .ToList();

        Assert.True(missing.Count == 0,
            "rls_02_policies.sql never enables row-level security on: " + string.Join(", ", missing)
            + ". Until it does, dbtc_api can read and write those tables from any signed-in session.");
    }

    [Fact]
    public void EveryTable_HasAtLeastAReadPolicy()
    {
        var sql = PolicyScript();
        var byLoop = TablesCoveredByALoop(sql);

        var missing = TableNames()
            .Where(t => !sql.Contains($"ON \"{t}\" FOR SELECT") && !sql.Contains($"ON \"{t}\" FOR ALL") && !byLoop.Contains(t))
            .ToList();

        Assert.True(missing.Count == 0,
            "rls_02_policies.sql enables row-level security but defines no readable policy for: "
            + string.Join(", ", missing) + ". With RLS on and no policy, every query returns nothing.");
    }

    /// <summary>
    /// The loop lists are the thing this test trusts, so they have to be real tables. A typo
    /// there would silently excuse a table from both checks above.
    /// </summary>
    [Fact]
    public void TheLoopListsNameRealTables()
    {
        var tables = TableNames().ToHashSet(StringComparer.Ordinal);

        var unknown = TablesCoveredByALoop(PolicyScript()).Where(t => !tables.Contains(t)).ToList();

        Assert.True(unknown.Count == 0,
            "rls_02_policies.sql loops over tables that are not in the model: " + string.Join(", ", unknown));
    }
}
