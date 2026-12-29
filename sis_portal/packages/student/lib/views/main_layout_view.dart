import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/auth_bloc.dart';
import '../blocs/clearance_bloc.dart';
import '../blocs/grades_bloc.dart';
import '../blocs/profile_bloc.dart';
import '../blocs/schedule_bloc.dart';
import '../injection.dart';
import '../theme/app_theme.dart';
import 'clearance_status_view.dart';
import 'enrollment_view.dart';
import 'grades_view.dart';
import 'profile_view.dart';
import 'schedule_view.dart';
import 'widgets/idle_sign_out.dart';

/// Width breakpoint that separates mobile (bottom nav) from
/// tablet/desktop (left sidebar) layouts.
const double _kSidebarBreakpoint = 700.0;

/// Below this width the left menu shows icons only, as in the staff apps.
const double _kCompactBelow = 1280.0;

/// Signed out after this long with no taps, clicks or typing (shared or lab computers).
const Duration idleTimeout = Duration(minutes: 15);

/// How long before that the student is asked whether they are still there.
const Duration idleWarning = Duration(minutes: 1);

class MainLayoutView extends StatefulWidget {
  final AuthenticatedState auth;

  const MainLayoutView({super.key, required this.auth});

  /// Only the pages in [permissions] are listed. Profile is everyone's.
  static List<Map<String, dynamic>> buildNavItems(Set<String> permissions) {
    return [
      if (permissions.contains('own-schedule')) {
        'title': 'My Schedule',
        'label': 'Schedule', // short label for BottomNavigationBar
        'icon': Icons.calendar_today_outlined,
        'activeIcon': Icons.calendar_today_rounded,
      },
      if (permissions.contains('own-grades')) {
        'title': 'My Grades',
        'label': 'Grades',
        'icon': Icons.grade_outlined,
        'activeIcon': Icons.grade_rounded,
      },
      if (permissions.contains('own-clearance')) {
        'title': 'Clearance Status',
        'label': 'Clearance',
        'icon': Icons.verified_user_outlined,
        'activeIcon': Icons.verified_user_rounded,
      },
      if (permissions.contains('own-enrollment')) {
        'title': 'Enrollment',
        'label': 'Enroll',
        'icon': Icons.how_to_reg_outlined,
        'activeIcon': Icons.how_to_reg_rounded,
      },
      {
        'title': 'Profile',
        'label': 'Profile',
        'icon': Icons.person_outline_rounded,
        'activeIcon': Icons.person_rounded,
      },
    ];
  }

  @override
  State<MainLayoutView> createState() => _MainLayoutViewState();
}

class _MainLayoutViewState extends State<MainLayoutView> {
  int _selectedIndex = 0;

  List<Map<String, dynamic>> get _navItems => MainLayoutView.buildNavItems(widget.auth.permissions);

  void _onSelectTab(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  /// Looked up by menu title rather than by position, so the nav list and the
  /// pages behind it cannot drift apart.
  Widget _pageFor(String title) {
    switch (title) {
      case 'My Schedule':
        return BlocProvider<ScheduleBloc>(
          create: (_) => getIt<ScheduleBloc>(),
          child: ScheduleView(userId: widget.auth.userId),
        );
      case 'My Grades':
        return BlocProvider<GradesBloc>(
          create: (_) => getIt<GradesBloc>(),
          child: GradesView(userId: widget.auth.userId),
        );
      case 'Clearance Status':
        return BlocProvider<ClearanceBloc>(
          create: (_) => getIt<ClearanceBloc>(),
          child: ClearanceStatusView(userId: widget.auth.userId),
        );
      case 'Enrollment':
        return EnrollmentView(userId: widget.auth.userId);
      case 'Profile':
        return BlocProvider<ProfileBloc>(
          create: (_) => getIt<ProfileBloc>(),
          child: ProfileView(email: widget.auth.email),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  /// Moves the open pages between the two layouts. Without it, turning a phone or resizing the
  /// window past the menu's breakpoint made every page again, and a half-filled form was lost.
  final _pagesKey = GlobalKey();

  /// The shared content area — same for both layouts.
  Widget _buildContentStack(int currentIndex) {
    return IndexedStack(
      key: _pagesKey,
      index: currentIndex,
      children: [for (final item in _navItems) _pageFor(item['title'] as String)],
    );
  }

  @override
  Widget build(BuildContext context) {
    final navItems = _navItems;
    final currentIndex = _selectedIndex < navItems.length ? _selectedIndex : 0;

    return IdleSignOut(
      timeout: idleTimeout,
      warnBefore: idleWarning,
      store: PrefsLastActivityStore(),
      restored: widget.auth.restored,
      onTimeout: () => context.read<AuthBloc>().add(IdleTimedOut(idleTimeout)),
      onSignOut: () => context.read<AuthBloc>().add(LogoutRequested()),
      child: LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= _kSidebarBreakpoint;

        if (isWide) {
          return _buildWideLayout(
            context,
            navItems,
            currentIndex,
            compact: constraints.maxWidth < _kCompactBelow,
          );
        } else {
          return _buildNarrowLayout(context, navItems, currentIndex);
        }
      },
      ),
    );
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Wide layout: left menu (≥ 700 px), icons only below 1280 px
  // ──────────────────────────────────────────────────────────────────────────

  Widget _buildWideLayout(
    BuildContext context,
    List<Map<String, dynamic>> navItems,
    int currentIndex, {
    required bool compact,
  }) {
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSidebar(navItems, currentIndex, compact: compact),
          Expanded(child: _buildContentStack(currentIndex)),
        ],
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
        : 'S';
    final avatar = CircleAvatar(
      radius: 17,
      backgroundColor: AppColors.sidebarBorder,
      foregroundColor: Colors.white,
      child: Text(initial, style: const TextStyle(fontWeight: FontWeight.w700)),
    );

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
                      children: const [
                        Text(
                          'DBTC-CEBU',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          'Student',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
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
            child: ListView(
              padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 14),
              children: [
                for (var i = 0; i < navItems.length; i++) ...[
                  if (navItems[i]['gapBefore'] == true)
                    const SizedBox(height: 20),
                  _navItem(
                    navItems[i],
                    i == currentIndex,
                    () => _onSelectTab(i),
                    compact,
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              compact ? 0 : 20,
              12,
              compact ? 0 : 12,
              18,
            ),
            // Just who is signed in. Signing out lives on the Profile page.
            child: compact
                ? Center(
                    child: Tooltip(
                      message:
                          '${widget.auth.displayName} (${widget.auth.roleName})',
                      child: avatar,
                    ),
                  )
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
                              widget.auth.roleName,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.sidebarTextMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _navItem(
    Map<String, dynamic> item,
    bool selected,
    VoidCallback onTap,
    bool compact,
  ) {
    final title = item['title'] as String;
    final icon = Icon(
      selected ? item['activeIcon'] as IconData : item['icon'] as IconData,
      size: 22,
      color: selected ? Colors.white : const Color(0xFFB4C0D6),
    );
    final tile = InkWell(
      key: ValueKey('nav_$title'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 46,
        margin: const EdgeInsets.only(bottom: 4),
        padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 14),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: compact
            ? Center(child: icon)
            : Row(
                children: [
                  icon,
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      title,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: selected
                            ? Colors.white
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
    return compact ? Tooltip(message: title, child: tile) : tile;
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Narrow layout: top AppBar + bottom NavigationBar (< 700 px)
  // ──────────────────────────────────────────────────────────────────────────

  Widget _buildNarrowLayout(
    BuildContext context,
    List<Map<String, dynamic>> navItems,
    int currentIndex,
  ) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      appBar: _buildTopAppBar(
        context,
        navItems[currentIndex]['title'] as String,
      ),
      body: _buildContentStack(currentIndex),
      bottomNavigationBar: _buildBottomNav(navItems, currentIndex),
    );
  }

  /// On phones the bar names the page you are on; the brand lives on the
  /// sign-in screen and the desktop menu, so it is not repeated here.
  PreferredSizeWidget _buildTopAppBar(BuildContext context, String title) {
    return AppBar(
      backgroundColor: AppColors.sidebarBg,
      elevation: 0,
      titleSpacing: 16,
      title: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(7),
            ),
            padding: const EdgeInsets.all(2),
            child: Image.asset(
              'assets/images/dbtc_logo.png',
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNav(
    List<Map<String, dynamic>> navItems,
    int currentIndex,
  ) {
    // Match the sidebar's navy on phones too, with labels that read clearly on it.
    return NavigationBarTheme(
      data: NavigationBarThemeData(
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? Colors.white : const Color(0xFFB4C0D6),
          ),
        ),
      ),
      child: NavigationBar(
      selectedIndex: currentIndex,
      onDestinationSelected: _onSelectTab,
      backgroundColor: AppColors.sidebarBg,
      indicatorColor: AppColors.primary,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      destinations: navItems.map((item) {
        return NavigationDestination(
          icon: Icon(
            item['icon'] as IconData,
            color: const Color(0xFFB4C0D6),
          ),
          selectedIcon: Icon(
            item['activeIcon'] as IconData,
            color: Colors.white,
          ),
          label: item['label'] as String,
        );
      }).toList(),
      ),
    );
  }
}
