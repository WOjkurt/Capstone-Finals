/// What /api/Me sends for each role. The table itself is Api/Auth/Permissions.cs.
const teacherPermissions = {'my-classes', 'grade-entry'};
const programHeadPermissions = {...teacherPermissions, 'program-overview', 'program-faculty'};
