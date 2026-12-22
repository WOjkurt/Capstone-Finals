using Api.Auth;
using Api.Domain.Enrollment;
using Api.DTOs.Grading;
using Api.DTOs.StudyLoad;
using Api.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Api.Tests;

/// <summary>
/// Two people working on one student's load at the same moment. Only a real database shows these:
/// the in-memory one runs everything one after another and has no transactions.
/// </summary>
public partial class SchoolYearPostgresTests
{
    private Task<List<(string Code, int Status)>> LoadRows() => Step(async sp =>
        (await Svc<AppDbContext>(sp).StudyLoads.AsNoTracking()
            .Where(l => l.UserID == _student)
            .Select(l => new { l.Class!.Subject!.SubjectCode, l.LoadStatus })
            .ToListAsync())
        .Select(x => (x.SubjectCode, x.LoadStatus)).ToList());

    [PostgresFact]
    public async Task TwoStaffSavingTheSameSubjectsAtOnce_SaveThemOnce()
    {
        await Seed();
        await Admit();
        await Enroll(_term1, "MJ 103");

        // Both checked "not on the load yet" before either had saved, and both saved.
        await Task.WhenAll(Enroll(_term1, "MJ 101", "MJ 102"), Enroll(_term1, "MJ 101", "MJ 102"));

        var rows = await LoadRows();
        Assert.Equal(3, rows.Count(r => r.Status == StudyLoadStatus.Enrolled));
        Assert.Single(rows, r => r.Code == "MJ 101");
    }

    [PostgresFact]
    public async Task TwoStaffAddingOneSubjectAtOnce_SaveItOnce()
    {
        await Seed();
        await Admit();
        Task<EnrollSingleResponseDto> Add() => Step(sp => Svc<IStudyLoadService>(sp).EnrollSingleAsync(
            new EnrollSingleRequestDto { UserId = _student, ClassId = _class[("MJ 101", _term1)], AsPending = true }, _registrar, RoleUtils.Registrar));

        var results = await Task.WhenAll(Add(), Add());

        Assert.All(results, r => Assert.True(r.Success));
        Assert.Single(await LoadRows());
    }

    /// <summary>Lets something happen in the middle of Finalize: after it has read the loads, before it saves.</summary>
    private sealed class MeanwhileClearance(IGradeClearanceService inner, Func<Task> meanwhile) : IGradeClearanceService
    {
        public Task<GradeClearanceResponseDto> SetClearanceAsync(Guid a, Guid b, bool c, Guid d) => inner.SetClearanceAsync(a, b, c, d);
        public Task<GradeClearanceResponseDto> CreateClearanceAsync(Guid a, Guid b, bool c, Guid d) => inner.CreateClearanceAsync(a, b, c, d);
        public Task EnsureClearanceAsync(Guid a, Guid b) => inner.EnsureClearanceAsync(a, b);
        public async Task<bool> IsClearedAsync(Guid a, Guid b) { await meanwhile(); return true; }
        public Task<List<GradeClearanceResponseDto>> GetByStudentAsync(Guid a) => inner.GetByStudentAsync(a);
    }

    [PostgresFact]
    public async Task Finalize_DoesNotUndoAColleaguesChangeToTheClass()
    {
        await Seed();
        await Admit();
        await Enroll(_term1, "MJ 101");
        await Step(sp => Svc<IGradeClearanceService>(sp).SetClearanceAsync(_student, _term1, true, _registrar));
        var classId = _class[("MJ 102", _term2)];
        await Step(sp => Svc<IStudyLoadService>(sp).EnrollBatchAsync(
            new EnrollBatchRequestDto { UserId = _student, TermId = _term2, ClassIds = { classId }, AsPending = true }, _registrar, RoleUtils.Registrar));

        // While the Registrar finalizes, the College Head gives the class a teacher and a new room.
        await Step(async sp =>
        {
            var meanwhile = new MeanwhileClearance(Svc<IGradeClearanceService>(sp), () => Step(async other =>
            {
                var db = Svc<AppDbContext>(other);
                var cls = await db.Classes.Include(c => c.ClassSchedules).SingleAsync(c => c.ClassID == classId);
                cls.UserID = _collegeHead;
                cls.ClassSchedules.First().Room = "NEW ROOM";
                await db.SaveChangesAsync();
            }));
            var service = new StudyLoadService(Svc<AppDbContext>(sp), Svc<Api.Repositories.IStudyLoadRepository>(sp), meanwhile,
                NullLogger<StudyLoadService>.Instance);
            Assert.True((await service.FinalizeBatchAsync(new FinalizeStudyLoadsRequestDto { UserId = _student, TermId = _term2 }, _registrar, RoleUtils.Registrar)).Success);
        });

        var after = await Step(sp => Svc<AppDbContext>(sp).Classes.AsNoTracking().Include(c => c.ClassSchedules).SingleAsync(c => c.ClassID == classId));
        Assert.Equal(_collegeHead, after.UserID);
        Assert.Equal("NEW ROOM", after.ClassSchedules.Single().Room);
    }
}
