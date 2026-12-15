import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/auth_bloc.dart';
import '../blocs/faculty_bloc.dart';
import '../theme/app_theme.dart';
import 'assign_teachers_view.dart';
import 'pending_loads_view.dart';
import 'profile_view.dart';
import 'students_view.dart';
import 'teaching_staff_view.dart';

/// Says when a teacher was assigned, whichever faculty page it was done on.
class FacultyMessages extends StatelessWidget {
  final Widget child;

  const FacultyMessages({super.key, required this.child});

  @override
  Widget build(BuildContext context) => BlocListener<FacultyBloc, FacultyState>(
        listenWhen: (prev, curr) =>
            curr.successMessage != null && curr.successMessage != prev.successMessage,
        listener: (context, state) => ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(state.successMessage!), backgroundColor: AppColors.success),
        ),
        child: child,
      );
}

class MainLayoutView extends StatefulWidget {
  final AuthenticatedState auth;

  const MainLayoutView({super.key, required this.auth});

  /// Menu items in display order: only places to go, and only the ones in [permissions].
  /// Profile is everyone's.
  static List<Map<String, dynamic>> buildNavItems(Set<String> permissions) {
    return [
      if (permissions.contains('students'))
        {'title': 'Students', 'icon': Icons.school_outlined, 'activeIcon': Icons.school_rounded},
      if (permissions.contains('pending-loads'))
        {'title': 'Pending loads', 'icon': Icons.pending_actions_outlined, 'activeIcon': Icons.pending_actions_rounded},
      if (permissions.contains('teaching-staff'))
        {'title': 'Teaching staff', 'icon': Icons.groups_outlined, 'activeIcon': Icons.groups_rounded},
      if (permissions.contains('assign-teachers'))
        {'title': 'Assign teachers', 'icon': Icons.assignment_ind_outlined, 'activeIcon': Icons.assignment_ind_rounded},
      {'title': 'Profile', 'icon': Icons.person_outline_rounded, 'activeIcon': Icons.person_rounded, 'gapBefore': true},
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

  static const double _compactBelow = 1280;

  /// Looked up by menu title rather than by position, so the nav list and the
  /// pages behind it cannot drift apart when a page is added.
  Widget _pageFor(String title) {
    switch (title) {
      case 'Students':
        return const StudentsView();
      case 'Pending loads':
        return const PendingLoadsView();
      case 'Teaching staff':
        return const TeachingStaffView();
      case 'Assign teachers':
        return const AssignTeachersView();
      case 'Profile':
        return ProfileView(auth: widget.auth);
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    final navItems = _navItems;
    final currentIndex = _selectedIndex < navItems.length ? _selectedIndex : 0;
    final compact = MediaQuery.sizeOf(context).width < _compactBelow;

    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSidebar(navItems, currentIndex, compact: compact),
          Expanded(
            // Said here, once: both faculty tabs are alive at the same time, and each saying
            // "Teacher assigned" would show it twice.
            child: FacultyMessages(
              child: IndexedStack(
                index: currentIndex,
                children: [
                  for (final item in navItems) _pageFor(item['title'] as String),
                ],
              ),
            ),
          ),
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
        : 'C';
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
                        const Text(
                          'College Head',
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
            child: compact
                ? Column(
                    children: [
                      Tooltip(
                        message:
                            '${widget.auth.displayName} (${widget.auth.roleName})',
                        child: avatar,
                      ),
                    ],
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
}
