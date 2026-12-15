import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/auth_bloc.dart';
import '../blocs/dashboard_bloc.dart';
import '../services/current_term.dart';
import '../theme/app_theme.dart';
import 'accounting_view.dart';
import '../blocs/clearance_bloc.dart';
import 'enrollment_view.dart';
import 'clearance_view.dart';
import 'dashboard_view.dart';
import 'grades_view.dart';
import 'grade_certification_view.dart';
import 'residency_view.dart';
import 'grading_system_view.dart';
import 'pending_loads_view.dart';
import 'profile_view.dart';
import 'reports_view.dart';
import 'setup_view.dart';
import 'staff_management_view.dart';

/// A page from another part of the portal, listed in this menu for whoever holds [permission].
class ExtraPage {
  final String permission;
  final String title;
  final IconData icon;
  final IconData activeIcon;
  final Widget page;

  const ExtraPage({
    required this.permission,
    required this.title,
    required this.icon,
    required this.activeIcon,
    required this.page,
  });
}

class MainLayoutView extends StatefulWidget {
  final AuthenticatedState auth;

  /// An Admin also gets the College Head's teacher pages.
  final List<ExtraPage> extraPages;

  const MainLayoutView({super.key, required this.auth, this.extraPages = const []});

  /// Menu items in display order: only places to go, nothing else. 'gapBefore' adds a little
  /// space to separate groups; 'badge' names the count shown next to the item.
  ///
  /// Only the pages in [permissions] are listed, so Accounting gets one page and nothing else --
  /// not a Registrar menu with items greyed out, because a menu full of things you may not touch
  /// invites people to try. The API and the row-level security policies refuse the rest regardless.
  static List<Map<String, dynamic>> buildNavItems(Set<String> permissions, {List<ExtraPage> extraPages = const []}) {
    final all = <Map<String, dynamic>>[
      {
        'permission': 'dashboard',
        'title': 'Dashboard',
        'icon': Icons.dashboard_outlined,
        'activeIcon': Icons.dashboard_rounded,
      },
      {
        'permission': 'enrollment',
        'title': 'Enrollment',
        'icon': Icons.how_to_reg_outlined,
        'activeIcon': Icons.how_to_reg_rounded,
        'badge': 'enrollment',
      },
      {
        'permission': 'students',
        'title': 'Students',
        'icon': Icons.people_outline_rounded,
        'activeIcon': Icons.people_rounded,
      },
      {
        'permission': 'pending-loads',
        'title': 'Pending loads',
        'icon': Icons.pending_actions_outlined,
        'activeIcon': Icons.pending_actions_rounded,
        'badge': 'pendingLoads',
      },
      // Everything the office does with grades, gathered under one heading. These used to be
      // scattered: the final report lived in Reports, the grading scale was a number in the
      // code with no screen at all, and certification was reachable only by finding a student
      // first. The group mirrors the headings the Registrar already knows from the old system.
      {
        'permission': 'grades',
        'title': 'Grades',
        'icon': Icons.grading_outlined,
        'activeIcon': Icons.grading_rounded,
        'group': true,
      },
      {'permission': 'grades', 'title': 'Grading System', 'icon': Icons.straighten_outlined, 'activeIcon': Icons.straighten, 'child': true},
      {'permission': 'grades', 'title': 'Grade Sheets', 'icon': Icons.table_chart_outlined, 'activeIcon': Icons.table_chart, 'child': true},
      {'permission': 'grades', 'title': 'Grade Sheets Final Report', 'icon': Icons.summarize_outlined, 'activeIcon': Icons.summarize, 'child': true},
      {'permission': 'grades', 'title': 'Grade Releasing', 'icon': Icons.lock_open_outlined, 'activeIcon': Icons.lock_open_rounded, 'child': true},
      {'permission': 'grades', 'title': 'Grade Certification', 'icon': Icons.workspace_premium_outlined, 'activeIcon': Icons.workspace_premium, 'child': true},
      // The old system's "Residency Status Monitoring": one student's record, read on screen.
      {'permission': 'grades', 'title': 'Residency', 'icon': Icons.history_edu_outlined, 'activeIcon': Icons.history_edu, 'child': true},
      {'permission': 'grades', 'title': 'Grade Sheets Verification', 'icon': Icons.fact_check_outlined, 'activeIcon': Icons.fact_check, 'child': true},
      {'permission': 'grades', 'title': 'Grade Modification', 'icon': Icons.edit_note_outlined, 'activeIcon': Icons.edit_note, 'child': true},
      {
        'permission': 'reports',
        'title': 'Reports',
        'icon': Icons.bar_chart_outlined,
        'activeIcon': Icons.bar_chart_rounded,
        'gapBefore': true,
      },
      // The Registrar reads what Accounting entered, on the same screen Accounting uses -- one
      // record, not a copy that drifts. The API lets the Registrar correct it too, which is the
      // existing rule for holds and is what makes the office workable when Accounting is out.
      {
        'permission': 'accounts',
        'title': 'Student accounts',
        'icon': Icons.account_balance_wallet_outlined,
        'activeIcon': Icons.account_balance_wallet_rounded,
      },
      {
        'permission': 'setup',
        'title': 'Setup',
        'icon': Icons.settings_outlined,
        'activeIcon': Icons.settings_rounded,
      },
      for (final p in extraPages)
        {'permission': p.permission, 'title': p.title, 'icon': p.icon, 'activeIcon': p.activeIcon},
      {
        'permission': 'staff',
        'title': 'Staff Management',
        'icon': Icons.admin_panel_settings_outlined,
        'activeIcon': Icons.admin_panel_settings_rounded,
      },
    ];
    return all.where((i) => permissions.contains(i['permission'])).toList();
  }

  @override
  State<MainLayoutView> createState() => _MainLayoutViewState();
}

class _MainLayoutViewState extends State<MainLayoutView> {
  int _selectedIndex = 0;

  /// The term every page works in. Pages show their own picker, all bound to this one choice.
  final _currentTerm = CurrentTerm();

  /// Ctrl+K puts the cursor in the Students page search.
  final _studentSearchFocus = FocusNode();

  /// Which tab Enrollment and Reports open on, so links (e.g. from the dashboard) land on the right one.
  final _enrollmentTab = ValueNotifier<int>(0);
  final _reportsTab = ValueNotifier<int>(0);
  final _gradesTab = ValueNotifier<int>(GradesView.sheetsTab);

  /// Set when the Registrar comes in from Grade Sheets Verification, so that heading opens the
  /// sheets still waiting to be checked instead of the whole term.
  final _gradesUnverifiedOnly = ValueNotifier<bool>(false);

  /// Which Grades heading is showing, so the page can name the job rather than calling every
  /// one of them "Grades".
  final _gradesHeading = ValueNotifier<String>('Grade Sheets');
  final _reportKind = ValueNotifier<ReportKind>(ReportKind.enrollment);

  /// Whether the Grades group is showing its headings.
  ///
  /// Closed to begin with. It used to open on every sign-in, on the reasoning that the office
  /// should see what is in the group -- but seven headings unfolded under one item pushes the
  /// rest of the menu down the sidebar every single session, and the office already knows what
  /// is in there. Opening it is one click, and it stays open while the session lasts.
  bool _gradesOpen = false;

  static const double _compactBelow = 1280;

  @override
  void initState() {
    super.initState();
    _currentTerm.load();
  }

  @override
  void dispose() {
    _currentTerm.dispose();
    _studentSearchFocus.dispose();
    _enrollmentTab.dispose();
    _reportsTab.dispose();
    _gradesTab.dispose();
    _gradesUnverifiedOnly.dispose();
    _gradesHeading.dispose();
    _reportKind.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _navItems => MainLayoutView.buildNavItems(
    widget.auth.permissions,
    extraPages: widget.extraPages,
  );

  /// Where a Grades heading lands. Several share one screen on purpose -- checking a sheet,
  /// fixing a mark and releasing a term are one piece of work -- so what differs between them is
  /// the tab it opens on and what it opens showing.
  void _applyGradesLink(String title) {
    if (title.startsWith('Grade')) _gradesHeading.value = title;
    switch (title) {
      case 'Grade Modification':
        _gradesTab.value = GradesView.correctionsTab;
        _gradesUnverifiedOnly.value = false;
      case 'Grade Sheets Verification':
        _gradesTab.value = GradesView.sheetsTab;
        _gradesUnverifiedOnly.value = true;
      case 'Grade Sheets' || 'Grade Releasing':
        _gradesTab.value = GradesView.sheetsTab;
        _gradesUnverifiedOnly.value = false;
      case 'Grade Sheets Final Report':
        _reportsTab.value = ReportsView.termReportsTab;
        _reportKind.value = ReportKind.gradeSheets;
    }
  }

  void _onSelectTab(int index) {
    // Profile sits past the end of the menu list, so it has no menu item to look up.
    if (index >= _navItems.length) {
      setState(() => _selectedIndex = index);
      return;
    }
    final item = _navItems[index];
    // A heading is not a page. Tapping it opens or closes the group; the pages are its children.
    if (item['group'] == true) {
      setState(() => _gradesOpen = !_gradesOpen);
      return;
    }
    final title = item['title'] as String;
    // Clicking a heading comes through here, not through _openPage, so the link behaviour has
    // to be applied on this path too -- otherwise every heading opens the same default view.
    _applyGradesLink(title);
    setState(() => _selectedIndex = index);
  }

  /// The Profile page sits after the menu pages: reachable, but not a menu item.
  int get _profileIndex => _navItems.length;

  /// Opens a page by name. Reports names open that tab; the three enrollment stage names
  /// still work as links and all open Enrollment, which is now one list rather than three tabs.
  void _openPage(String title) {
    const enrollmentStages = ['Form responses', 'Applications', 'Create logins'];
    if (enrollmentStages.contains(title)) {
      title = 'Enrollment';
    } else if (title == 'Activity log') {
      _reportsTab.value = ReportsView.activityLogTab;
      title = 'Reports';
    } else if (title == 'Reports') {
      _reportsTab.value = ReportsView.termReportsTab;
    } else {
      _applyGradesLink(title);
    }
    final index = _navItems.indexWhere((i) => i['title'] == title);
    if (index >= 0) _onSelectTab(index);
  }

  /// Opens one student's record on the Students page, from wherever they were clicked.
  ///
  /// The page is switched first and the student asked for afterwards, so the panel is already on
  /// screen when the search comes back rather than appearing under a page the Registrar has
  /// since navigated away from.
  void _openStudentRecord(String userId, String name) {
    _openPage('Students');
    context.read<ClearanceBloc>().add(OpenStudentByIdEvent(userId, name));
  }

  void _focusStudentSearch() {
    _openPage('Students');
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _studentSearchFocus.requestFocus(),
    );
  }

  Widget _pageFor(String title) {
    switch (title) {
      case 'Dashboard':
        return DashboardView(onNavigate: _openPage);
      case 'Enrollment':
        return EnrollmentView(tab: _enrollmentTab, onOpenStudent: _openStudentRecord);
      case 'Students':
        return ClearanceView(searchFocus: _studentSearchFocus);
      case 'Pending loads':
        return const PendingLoadsView();
      case 'Grades':
      case 'Grade Sheets':
      case 'Grade Releasing':
      case 'Grade Sheets Verification':
      case 'Grade Modification':
        // Checking a sheet, fixing a mark and releasing a term are one piece of work and share
        // one screen; the headings differ in which tab they open on, not in where they go.
        return GradesView(tab: _gradesTab, unverifiedOnly: _gradesUnverifiedOnly, heading: _gradesHeading);
      case 'Grading System':
        return const GradingSystemView();
      case 'Grade Certification':
        return const GradeCertificationView();
      case 'Residency':
        return const ResidencyView();
      case 'Grade Sheets Final Report':
        return ReportsView(tab: _reportsTab, reportKind: _reportKind);
      case 'Reports':
        return ReportsView(tab: _reportsTab);
      case 'Setup':
        return const SetupView();
      case 'Staff Management':
        return const StaffManagementView();
      case 'Student accounts':
        return AccountingView(role: widget.auth.role);
    }
    for (final p in widget.extraPages) {
      if (p.title == title) return p.page;
    }
    return const SizedBox.shrink();
  }

  /// Counts shown next to menu items, from the dashboard's data.
  int _badgeCount(String? badge, DashboardState state) {
    if (badge == null || state is! DashboardLoaded) return 0;
    return switch (badge) {
      'enrollment' =>
        state.unprocessedResponsesCount +
            state.pendingApplicationsCount +
            state.approvedApplicationsCount,
      'pendingLoads' => state.pendingLoadsCount,
      _ => 0,
    };
  }

  @override
  Widget build(BuildContext context) {
    final navItems = _navItems;
    final currentIndex = _selectedIndex <= navItems.length ? _selectedIndex : 0;
    final compact = MediaQuery.sizeOf(context).width < _compactBelow;

    return CurrentTermScope(
      term: _currentTerm,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyK, control: true):
              _focusStudentSearch,
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
              _focusStudentSearch,
        },
        // Shortcuts only fire while something below has focus, so the page itself takes focus at start.
        child: Focus(
          autofocus: true,
          child: Scaffold(
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildSidebar(navItems, currentIndex, compact: compact),
                Expanded(
                  child: IndexedStack(
                    index: currentIndex,
                    children: [
                      for (final item in navItems)
                        _pageFor(item['title'] as String),
                      ProfileView(auth: widget.auth),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The menu: logo, the page links, and who is signed in. On smaller (laptop) screens it shows
  /// icons only, with each name on hover.
  Widget _buildSidebar(
    List<Map<String, dynamic>> navItems,
    int currentIndex, {
    required bool compact,
  }) {
    final logo = Container(
      width: 40,
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Image.asset('assets/images/dbtc_logo.png', fit: BoxFit.contain),
    );
    final initial = widget.auth.displayName.isNotEmpty
        ? widget.auth.displayName[0].toUpperCase()
        : 'R';

    return Container(
      key: compact
          ? const ValueKey('compact_sidebar')
          : const ValueKey('full_sidebar'),
      width: compact ? 76 : 248,
      color: AppColors.sidebarBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(compact ? 18 : 22, 22, 18, 26),
            child: Row(
              children: [
                logo,
                if (!compact) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'DBTC-CEBU',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          widget.auth.roleName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.sidebarTextMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: BlocBuilder<DashboardBloc, DashboardState>(
              // Keep the last counts while the dashboard reloads, so badges don't flicker.
              buildWhen: (prev, next) =>
                  next is DashboardLoaded || next is DashboardError,
              builder: (context, dashboard) => ListView(
                padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 14),
                children: [
                  for (var i = 0; i < navItems.length; i++)
                    if (navItems[i]['child'] != true || _gradesOpen) ...[
                      if (navItems[i]['gapBefore'] == true)
                        const SizedBox(height: 20),
                      _navItem(
                        navItems[i],
                        // A closed group wears its child's highlight, so the sidebar still says
                        // where you are instead of looking as though nothing is selected.
                        navItems[i]['group'] == true
                            ? (!_gradesOpen && currentIndex < navItems.length && navItems[currentIndex]['child'] == true)
                            : i == currentIndex,
                        _badgeCount(navItems[i]['badge'] as String?, dashboard),
                        () => _onSelectTab(i),
                        compact,
                        expanded: _gradesOpen,
                      ),
                    ],
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(compact ? 12 : 14, 12, compact ? 12 : 14, 18),
            child: _profileTile(initial, compact, currentIndex == _profileIndex),
          ),
        ],
      ),
    );
  }

  /// Who is signed in, as a link to their own page. Changing the password and signing out
  /// live there, in words, instead of as icons down here.
  Widget _profileTile(String initial, bool compact, bool selected) {
    final avatar = CircleAvatar(
      radius: 17,
      backgroundColor: selected ? Colors.white : AppColors.sidebarBorder,
      foregroundColor: selected ? AppColors.primary : Colors.white,
      child: Text(initial, style: const TextStyle(fontWeight: FontWeight.w700)),
    );

    final tile = InkWell(
      key: const ValueKey('nav_Profile'),
      onTap: () => _onSelectTab(_profileIndex),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: compact
            ? Center(child: avatar)
            : Row(
                children: [
                  avatar,
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.auth.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          'Profile',
                          style: TextStyle(
                            fontSize: 12,
                            color: selected
                                ? Colors.white
                                : AppColors.sidebarTextMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: selected ? Colors.white : AppColors.sidebarTextMuted,
                  ),
                ],
              ),
      ),
    );

    return compact
        ? Tooltip(message: '${widget.auth.displayName} · Profile', child: tile)
        : tile;
  }

  Widget _navItem(
    Map<String, dynamic> item,
    bool selected,
    int count,
    VoidCallback onTap,
    bool compact, {
    bool expanded = false,
  }) {
    final title = item['title'] as String;
    final isGroup = item['group'] == true;
    final isChild = item['child'] == true;
    final icon = Icon(
      selected ? item['activeIcon'] as IconData : item['icon'] as IconData,
      size: item['child'] == true ? 18 : 22,
      color: selected ? Colors.white : const Color(0xFFB4C0D6),
    );
    final badge = count > 0
        ? Container(
            key: ValueKey('nav_badge_$title'),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: BoxDecoration(
              color: selected ? Colors.white : AppColors.accentAmber,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              count > 99 ? '99+' : '$count',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? AppColors.primary : const Color(0xFF0A192F),
              ),
            ),
          )
        : null;

    final tile = InkWell(
      key: ValueKey('nav_$title'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: isChild ? 38 : 46,
        margin: EdgeInsets.only(bottom: isChild ? 2 : 4),
        padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 14),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: compact
            ? Stack(
                alignment: Alignment.center,
                children: [
                  icon,
                  if (badge != null)
                    Positioned(
                      top: 7,
                      right: 9,
                      child: Container(
                        key: ValueKey('nav_dot_$title'),
                        width: 9,
                        height: 9,
                        decoration: const BoxDecoration(
                          color: AppColors.accentAmber,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              )
            : Row(
                children: [
                  // A child is indented under its heading and wears a smaller icon, so the
                  // group reads as one thing rather than eight items of equal weight.
                  if (isChild) const SizedBox(width: 14),
                  icon,
                  SizedBox(width: isChild ? 10 : 14),
                  Expanded(
                    child: Text(
                      title,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: isChild ? 13.5 : 15,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: selected
                            ? Colors.white
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                  ),
                  if (badge != null) ...[const SizedBox(width: 8), badge],
                  // The heading is a dropdown, so it has to look like one: a chevron that
                  // points down when open and right when shut.
                  if (isGroup)
                    AnimatedRotation(
                      key: const ValueKey('nav_grades_chevron'),
                      turns: expanded ? 0.25 : 0,
                      duration: const Duration(milliseconds: 150),
                      child: Icon(Icons.chevron_right_rounded,
                          size: 20, color: selected ? Colors.white : AppColors.sidebarTextMuted),
                    ),
                ],
              ),
      ),
    );
    return compact
        ? Tooltip(message: count > 0 ? '$title ($count)' : title, child: tile)
        : tile;
  }
}
