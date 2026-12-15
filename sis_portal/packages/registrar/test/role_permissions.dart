/// What /api/Me sends for each role. The table itself is Api/Auth/Permissions.cs.
const registrarPermissions = {
  'dashboard', 'enrollment', 'students', 'pending-loads', 'grades', 'reports', 'accounts', 'setup',
};
const adminPermissions = {...registrarPermissions, 'staff', 'teaching-staff', 'assign-teachers'};
const accountingPermissions = {'accounts'};
