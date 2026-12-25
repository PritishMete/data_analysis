import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _shellSource() => File('lib/features/auth/management_shell.dart')
    .readAsStringSync()
    .replaceAll('\r\n', '\n');

void main() {
  test('responsive overview keeps datasets and analyses in the vertical page', () {
    final source = _shellSource();
    final start = source.indexOf('Widget _figmaResponsiveOverview(');
    final end = source.indexOf('Widget _figmaManagementOverviewDetails(', start);
    final overview = source.substring(start, end);
    expect(overview, contains('OverviewDatasetGrid('));
    expect(overview, contains('_figmaRecentAnalyses()'));
    expect(overview, isNot(contains('Axis.horizontal')));
  });


  test('Desktop uses full width with equal content gutters', () {
    final source =
        _shellSource();

    expect(source, contains('static const double _figmaWorkspaceHeight = 1040;'));
    expect(source, contains('static const double _figmaDesktopBreakpoint = 1280;'));
    expect(source, contains('static const double _figmaTabletBreakpoint = 768;'));

    expect(source, contains('return Drawer(\n      width: 216,'));
    expect(source, contains('left: 0,\n      top: 0,\n      right: 0,\n      height: 72'));
    expect(source, contains('drawer: _buildNavigationDrawer(),'));
    expect(source, contains("(ManagementSection.overview, 'Overview', '⌂')"));

    expect(source, contains('left: 32,\n          top: 112'));
    expect(source, contains('right: 40,\n          top: 112'));
    expect(source, contains('left: 32,\n          top: 216,\n          right: 32,\n          height: 176'));
    expect(source, contains('final contentWidth = viewportWidth - 64;'));
    expect(source, contains('final cardWidth = (contentWidth - 48) / 3;'));
    expect(source, contains('left: 32 + index * (cardWidth + 24)'));
    expect(source, contains('top: 504,'));
    expect(source, contains('width: cardWidth'));
    expect(source, contains('top: 704,'));
    expect(source, contains('_figmaRecentAnalyses(width: contentWidth)'));

    expect(source, contains('width: width,\n      height: 168'));
    expect(source, contains('width: width,\n      height: 296'));
    expect(source, contains('right: 32,\n      bottom: 0,\n      child: WorkspaceRefresh(onRefresh: _pullRefresh, child: SingleChildScrollView'));
  });

  test('Management Cell workspace home uses exact Figma design tokens', () {
    final source =
        _shellSource();

    expect(source, contains('Color(0xFF0B0D12)'));
    expect(source, contains('Color(0xFF151922)'));
    expect(source, contains('Color(0xFF1C2230)'));
    expect(source, contains('Color(0xFF2B3344)'));
    expect(source, contains('Color(0xFFF3F5FA)'));
    expect(source, contains('Color(0xFFA6B0C3)'));
    expect(source, contains('Color(0xFFA995FF)'));
    expect(source, contains('Color(0xFF66DFE8)'));
    expect(source, contains('Color(0xFF78DEAF)'));
    expect(source, contains('GoogleFonts.interTextTheme'));
    expect(source, contains('BorderRadius.circular(16)'));
    expect(source, contains('height: 48'));
  });

  test('Management Cell workspace home preserves Figma content hierarchy', () {
    final source =
        _shellSource();

    for (final copy in <String>[
      '◈ InsightFlow',
      'Overview',
      'People',
      'Organization',
      'Datasets & Access',
      'Invitations',
      'Audit Activity',
      'AI Analytics',
      'Workspace /',
      'Your next insight is already waiting.',
      'TURN QUESTIONS INTO CONFIDENCE',
      'Your data has a story. Find it.',
      'Ask a question in plain language. Get answers grounded in your data.',
      'Your datasets',
      'View all datasets →',
      'Recent analyses',
      '● Complete',
    ]) {
      expect(source, contains(copy), reason: 'Missing Figma copy: $copy');
    }

    expect(source, contains('left: 24,\n                  top: 24'));
    expect(source, contains('left: 24,\n                  top: 52'));
    expect(source, contains('left: 24,\n                  top: 104'));
    expect(source, contains('right: 64,\n                  top: 64'));
  });

  test('Management Cell keeps live authorization and dataset wiring', () {
    final source =
        _shellSource();

    expect(source, contains("request('/data-access/catalog')"));
    expect(source, contains('workspaceDatasets = maps(value[\'datasets\']);'));
    expect(source, contains('List<ManagementSection>? _parseAllowedSections'));
    expect(source, contains('bool _canUi(String capability)'));
    expect(source, contains('_sectionAllowed(ManagementSection.dataAccess)'));
    expect(source, contains("initialView: 'AI_ANALYTICS'"));
    expect(source, contains('body()'));
  });

  test('active Management Cell build removes animated tech background', () {
    final source =
        _shellSource();
    final buildStart = source.lastIndexOf('Widget build(BuildContext context)');
    expect(buildStart, greaterThanOrEqualTo(0));
    final activeBuild = source.substring(buildStart);

    expect(activeBuild, contains('ColoredBox(color: _figmaBackground)'));
    expect(activeBuild, isNot(contains('TechAnimatedBackground')));
    expect(activeBuild, contains('viewport.maxWidth >= _figmaDesktopBreakpoint'));
    expect(activeBuild, isNot(contains('SingleChildScrollView(')));
    expect(activeBuild, isNot(contains('FittedBox(')));
    expect(activeBuild, contains('SizedBox.expand('));
    expect(activeBuild, contains("ValueKey('management-desktop-viewport')"));
    expect(activeBuild, isNot(contains('viewport.maxWidth >= _figmaWorkspaceWidth')));
    expect(activeBuild, isNot(contains('width: _figmaWorkspaceWidth')));
  });

  test('Every Management Cell viewport uses a hamburger and a single drawer', () {
    final source =
        _shellSource();

    expect(source, contains('static const double _figmaDesktopBreakpoint = 1280;'));
    expect(source, contains('static const double _figmaTabletBreakpoint = 768;'));
    expect(source, isNot(contains('_buildFigmaTabletRail(')));
    expect(source, isNot(contains('_buildFigmaDesktopSidebar(')));
    expect(source, contains('drawer: _buildNavigationDrawer(),'));
    expect(source, contains('Drawer('));
    expect('ManagementMenuButton()'.allMatches(source), hasLength(3));
    expect(source, contains('viewport.maxWidth >= _figmaDesktopBreakpoint'));
    expect(source, contains('viewport.maxWidth >= _figmaTabletBreakpoint'));
    expect(source, contains('_buildFigmaTabletViewport(viewport)'));
    expect(source, contains('_buildFigmaMobileViewport(viewport)'));
  });

  test('Side panels use Premium cards and top bars remain square', () {
    final source =
        _shellSource();

    String region(String start, String end) {
      final first = source.indexOf(start);
      final last = source.indexOf(end, first + start.length);
      expect(first, greaterThanOrEqualTo(0));
      expect(last, greaterThan(first));
      return source.substring(first, last);
    }

    final desktopFrame = region(
      'Widget _buildFigmaDesktopFrame(',
      'ManagementDrawerDestination _drawerItem(',
    );
    expect(desktopFrame, contains('return ClipRect('));
    expect(desktopFrame, isNot(contains('ClipRRect(')));

    final desktopNavbar = region(
      'Widget _buildFigmaDesktopTopBar(',
      'Widget _figmaDatasetCard(',
    );
    expect(desktopNavbar, isNot(contains('borderRadius:')));
    expect(desktopNavbar, contains('ManagementMenuButton()'));
    expect(desktopNavbar, contains('_navbarSearch()'));

    final tabletNavbar = region(
      'Widget _buildFigmaTabletViewport(',
      'Widget _buildFigmaMobileViewport(',
    );
    expect(tabletNavbar, isNot(contains('borderRadius:')));
    expect(tabletNavbar, contains('ManagementMenuButton()'));
    expect(tabletNavbar, contains('_navbarSearch()'));

    final mobileDrawer = region(
      'Widget _buildNavigationDrawer(',
      'child: SafeArea(',
    );
    expect(mobileDrawer, contains('ManagementSidePanel('));
    expect(mobileDrawer, contains('borderRadius: BorderRadius.zero'));

    final mobileNavbar = region(
      'Widget _buildFigmaMobileViewport(',
      '  @override',
    );
    expect(mobileNavbar, isNot(contains('borderRadius:')));
    expect(mobileNavbar, contains('ManagementMenuButton()'));
    expect(mobileNavbar, contains('_navbarSearch('));
    expect(mobileNavbar, contains('collapsedContent: Row('));
    // The bell and compact account menu stay outside the expanding search field.
    expect(
      mobileNavbar.replaceAll(RegExp(r'\s+'), ''),
      contains('],),),),constSizedBox(width:8),_workspaceBell(),constSizedBox(width:8),_workspaceAccountActions(),'),
    );
  });


  test('all seven historical destinations use one role-filtered responsive navigation', () {
    final source = _shellSource();
    final start = source.indexOf('static const _figmaNavigation =');
    final end = source.indexOf('Widget _workspaceBell(', start);
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));
    final model = source.substring(start, end);
    for (final entry in <String>[
      "(ManagementSection.overview, 'Overview',",
      "(ManagementSection.people, 'People',",
      "(ManagementSection.organization, 'Organization',",
      "(ManagementSection.dataAccess, 'Datasets & Access',",
      "(ManagementSection.invitations, 'Invitations',",
      "(ManagementSection.audit, 'Audit Activity',",
      "(null, 'AI Analytics',",
    ]) {
      expect(model, contains(entry));
    }
    expect(RegExp(r'\(ManagementSection\.').allMatches(model).length, 6);
    expect(model, contains("_canUi('analysis.run')"));
    expect(model, contains('_sectionAllowed(target)'));
    expect(model, contains('_figmaSectionTap(target)'));
    expect(model, contains("initialView: 'AI_ANALYTICS'"));
    expect(model, contains('target != null && section == target'));

    final first = source.indexOf('Widget _buildNavigationDrawer(');
    final last = source.indexOf('\n  Widget ', first + 1);
    final view = source.substring(first, last);
    expect(view, contains('final navigation = _figmaNavigationItems();'));
    expect(view, contains(r'_figmaNavigationTap(item.$1)'));
    expect(view, contains(r'_figmaNavigationActive(item.$1)'));
    expect(view, contains('ListView'));
    expect(view, contains('ManagementDrawerMenu('));
    expect(view, contains('Settings & help'));
    expect(view, contains('View datasets'));
    expect(view, isNot(contains('insightsActive')));
  });

  test('historical role-aware overview and real management workflows stay reachable', () {
    final source = _shellSource();
    expect(source, contains('Widget _figmaManagementOverviewDetails()'));
    expect(source, contains('overviewView(),'));
    expect(RegExp(r'_figmaManagementOverviewDetails\(\)').allMatches(source).length,
        greaterThanOrEqualTo(3));
    for (final feature in <String>[
      'organizationView()', 'peopleView()', 'invitationView()', 'auditView()',
      'ManagedDatasetAccessWorkspace(', 'actions()', 'assignmentList()',
      'CREATE LOCATION', 'CREATE SECTION', 'ASSIGN MANAGER', 'REPLACE MANAGER',
      'TEAM LEAD REQUESTS', 'Manage Permissions', 'Recent Activity',
      'Quick Actions', 'View invitation details',
    ]) {
      expect(source, contains(feature));
    }
    expect(source, contains("RefreshNavigation.write('dataset_panel', 'access');"));
    expect(source, contains('Widget _managementPanel('));
    expect(source, contains('color: _figmaPanel'));
    expect(source, contains('Border.all(color: _figmaLine)'));
  });

}
