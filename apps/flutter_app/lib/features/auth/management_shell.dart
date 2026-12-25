import 'swipe_actions.dart';
import 'package:liquid_glass_widgets/widgets/overlays/app_toast.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../app_colors.dart';
import 'management_control_glass.dart';
import '../../theme/flat_glass_settings.dart';
import 'management_exit_icon.dart';
import 'management_drawer_menu.dart';
import 'management_account_actions.dart';
import 'management_dashboard_card.dart';
import 'management_navigation_surface.dart';
import 'management_navbar_search.dart';
import '../../core/auth/authenticated_http.dart';
import '../../core/auth/supabase_auth_service.dart';
import '../../core/navigation/refresh_navigation.dart';
import 'management_navigation.dart';
import 'workspace_refresh.dart';
import 'management_overview_skeleton.dart';
import 'workspace_notifications.dart';
import 'particle_feedback.dart';
import 'management_recent_analyses.dart';
import 'management_shimmer.dart';
import '../dashboard/navigation_tabs.dart' show kInsightFlowNavigationGlassSettings;
import 'managed_dataset_access_workspace.dart';

enum ManagementSection { overview, organization, people, invitations, dataAccess, audit }

enum ManagementRead { locations, sections, people, assignments, activity, catalog }

/// Fetch shared resources once per refresh. Each pass checks the active tab
/// again so a user selection can jump ahead of the background queue.
class ManagementTabPlan {
  ManagementTabPlan(this.allowed);
  final List<ManagementSection> allowed;
  final completed = <ManagementRead>{};

  static const _structure = {
    ManagementRead.locations, ManagementRead.sections,
    ManagementRead.people, ManagementRead.assignments,
  };

  static Set<ManagementRead> needs(ManagementSection tab) => switch (tab) {
    ManagementSection.dataAccess => const {},
    ManagementSection.audit => const {ManagementRead.activity},
    ManagementSection.invitations => const {
      ManagementRead.activity, ManagementRead.people,
      ManagementRead.locations, ManagementRead.sections,
    },
    ManagementSection.organization => _structure,
    ManagementSection.people => const {..._structure, ManagementRead.activity},
    ManagementSection.overview => const {
      ..._structure, ManagementRead.activity, ManagementRead.catalog,
    },
  };

  bool ready(ManagementSection tab) => completed.containsAll(needs(tab));

  final failed = <ManagementRead>{};

  bool blocked(ManagementSection tab) => needs(tab).any(failed.contains);

  // Finish the selected tab first. Among background tabs, prefer the one
  // closest to ready, retaining policy order for ties.
  List<ManagementRead> next(ManagementSection active) {
    var pending = <ManagementRead>{};
    for (final tab in {active, ...allowed}) {
      if (!allowed.contains(tab) || ready(tab) || blocked(tab)) continue;
      final missing = needs(tab).difference(completed);
      if (tab == active) return missing.take(3).toList();
      if (pending.isEmpty || missing.length < pending.length) pending = missing;
    }
    return pending.take(3).toList();
  }

  // Keep up to three reads in flight, publishing each result independently.
  // A slow read must not hold up a different tab that has all its data.
  final _running = <ManagementRead, Future<ManagementRead>>{};

  Future<void> advance(ManagementSection active,
      Future<void> Function(ManagementRead) fetch) async {
    for (final resource in next(active)) {
      if (_running.length >= 3) break;
      _running.putIfAbsent(resource, () => fetch(resource).then((_) => resource));
    }
    if (_running.isEmpty) return;
    final done = await Future.any(_running.values);
    _running.remove(done);
    if (!failed.contains(done)) completed.add(done);
  }

  bool hasWork(ManagementSection active) =>
      _running.isNotEmpty || next(active).isNotEmpty;
}

class _ManagementGlassDialog extends StatelessWidget {
  const _ManagementGlassDialog({
    required this.title,
    required this.content,
    required this.actions,
  });

  final Widget title;
  final Widget content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: kAppBackgroundColor,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: GlassContainer(
          useOwnLayer: true,
          quality: GlassQuality.standard,
          settings: TechColors.panelGlass,
          shape: const LiquidRoundedSuperellipse(borderRadius: 20),
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
          child: DefaultTextStyle(
            style: const TextStyle(color: TechColors.textPrimary),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.tune,
                      size: 16,
                      color: TechColors.borderActive,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: DefaultTextStyle.merge(
                        style: const TextStyle(
                          color: TechColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                        child: title,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.62,
                  ),
                  child: SingleChildScrollView(
                    child: content,
                  ),
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    runAlignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: actions,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


class _TemporaryReadFailure extends StateError {
  _TemporaryReadFailure(super.message);
}

class _AccessDenied extends StateError {
  _AccessDenied(super.message);
}

class ManagementShell extends StatefulWidget {
  const ManagementShell({super.key});
  @override
  State<ManagementShell> createState() => _ManagementShellState();
}

class _ManagementShellState extends State<ManagementShell> with WidgetsBindingObserver {
  // Keep in-flight transfers attached across responsive layout changes.
  var _datasetPanelKey = GlobalKey<ManagedDatasetAccessWorkspaceState>();
  bool _refreshing = false;
  String? _snapshotScope;
  String? _snapshotWorkspace;

  Future<void> _pullRefresh() async {
    if (section == ManagementSection.dataAccess) {
      await _datasetPanelKey.currentState?.refreshData();
    } else {
      await loadAll();
    }
  }

  ManagementSection _section = ManagementSection.overview;
  ManagementSection get section => _section;
  set section(ManagementSection value) {
    _section = value;
    if (!loading && _sectionAllowed(value)) {
      RefreshNavigation.write('management_section', value.name);
      if (_needsDetails) _releaseDatasetWait();
      if (value == ManagementSection.dataAccess) _keepDatasetPanel = true;
      // A new explicit section selection closes any profile overlay so the
      // refresh destination cannot unexpectedly reopen an older page.
      if (_selectedAssignmentProfile != null) {
        _selectedAssignmentProfile = null;
        _assignmentProfileFuture = null;
        _showIdProof = false;
        _isCurrentUserProfile = false;
        RefreshNavigation.write('management_profile', null);
      }
    }
  }
  bool _restoredNavigation = false;
  bool loading = true;
  final _readyTabs = <ManagementSection>{};
  bool _keepDatasetPanel = false;
  Completer<void>? _datasetWait;
  void _releaseDatasetWait() {
    final wait = _datasetWait;
    _datasetWait = null;
    if (wait != null && !wait.isCompleted) wait.complete();
  }

  bool get _detailsPending => _needsDetails && !_readyTabs.contains(section) && _detailsError == null;
  final _failedTabs = <ManagementSection>{};
  String? _loadError;
  String? get _detailsError => _loadError ?? (_failedTabs.contains(section)
      ? 'Could not load this section. Please retry.' : null);
  bool get _needsDetails => section != ManagementSection.dataAccess;
  bool get _waitingForContent => loading || (_needsDetails && _detailsPending);
  String? get _contentError => error ?? (_needsDetails && !_readyTabs.contains(section) ? _detailsError : null);

  bool _showLoadingSkeleton = false;
  int _loadGeneration = 0;
  String _loadingManagementTier = '';
  bool _loadingReadOnlyWorkspace = false;
  Set<String> _loadingCapabilities = const <String>{};
  String? error;
  Map<String, dynamic> overview = const {};
  List<Map<String, dynamic>> locations = [];
  List<Map<String, dynamic>> sections = [];
  List<Map<String, dynamic>> people = [];
  List<Map<String, dynamic>> assignments = [];
  List<Map<String, dynamic>> audit = [];
  List<Map<String, dynamic>> invitations = [];
  List<Map<String, dynamic>> workspaceDatasets = [];
  String auditSearch = '';
  String? auditCategory;
  String invitationSearch = '';
  String? invitationStatus;
  final _notifications = WorkspaceNotifications();
  final _navbarQuery = TextEditingController();
  final _peopleQuery = TextEditingController();
  String get search => _peopleQuery.text;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _releaseDatasetWait();
    _notifications.dispose();
    _navbarQuery.dispose();
    _peopleQuery.dispose();
    super.dispose();
  }
  String? selectedLocation;
  String? selectedSection;
  String? selectedRole;
  Map<String, dynamic>? _selectedAssignmentProfile;
  Future<Map<String, dynamic>>? _assignmentProfileFuture;
  bool _showIdProof = false;
  bool _isCurrentUserProfile = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    loadAll();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(loadAll());
    }
  }

  void _discardDeniedAccess(String message) {
    _loadGeneration++;
    _refreshFuture = null;
    _releaseDatasetWait();
    setState(() {
      overview = const {};
      _clearDetails();
      _failedTabs.clear();
      _refreshing = false;
      loading = false;
      _showLoadingSkeleton = false;
      error = message;
    });
  }

  List<Map<String, dynamic>> maps(dynamic v) => v is List
      ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : <Map<String, dynamic>>[];

  static const _managementRequestTimeout = Duration(seconds: 45);
  // A cold Lambda environment may need to verify the database schema first.
  static const _managementReadAttemptTimeout = Duration(seconds: 45);
  Future<void>? _refreshFuture;

  Future<http.Response> _sendManagementRequest(
    Uri uri,
    Map<String, String> headers, {
    required String method,
    Map<String, dynamic>? body,
  }) async {
    if (method != 'GET') {
      try {
        return await http.post(uri, headers: headers, body: jsonEncode(body))
            .timeout(_managementRequestTimeout);
      } on TimeoutException catch (error) {
        debugPrint('[management] timeout ${method.toUpperCase()} ${uri.path}: ${error.runtimeType}');
        throw StateError(
          'Management service timed out while saving ${uri.path}. '
          'The result is unknown; refresh before trying again.',
        );
      }
    }

    final scope = RefreshNavigation.scope;
    final workspace = insightFlowWorkspaceId;
    for (var attempt = 0; attempt < 2; attempt++) {
      if (!mounted || scope != RefreshNavigation.scope || workspace != insightFlowWorkspaceId) {
        throw StateError('The active workspace changed.');
      }
      final abort = Completer<void>();
      final client = http.Client();
      final request = http.AbortableRequest(
        'GET',
        uri,
        abortTrigger: abort.future,
      )..headers.addAll(headers);
      try {
        final response = await client
            .send(request)
            .then(http.Response.fromStream)
            .timeout(_managementReadAttemptTimeout, onTimeout: () {
          if (!abort.isCompleted) abort.complete();
          throw TimeoutException('Management read timed out.');
        });
        if (attempt == 1 || !const {502, 503, 504}.contains(response.statusCode)) {
          return response;
        }
      } on http.ClientException {
        if (attempt == 1) rethrow;
      } on TimeoutException {
        debugPrint('[management] timeout GET ${uri.path} attempt ${attempt + 1}');
        if (attempt == 1) {
          throw _TemporaryReadFailure(
            'Management service timed out while loading ${uri.path}. '
            'Please retry. If this continues, contact support.',
          );
        }
      } finally {
        client.close();
      }
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    throw StateError('Management service could not complete the request.');
  }

  Future<Map<String, dynamic>> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    final requestScope = RefreshNavigation.scope;
    final requestWorkspace = insightFlowWorkspaceId;
    final session = await InsightFlowSupabaseAuthService.ensureSession(
      timeout: const Duration(seconds: 8),
    );
    bool sameScope() => mounted && requestScope == RefreshNavigation.scope &&
        requestWorkspace == insightFlowWorkspaceId;
    if (!sameScope()) throw _AccessDenied('Workspace changed.');
    if (session == null || session.accessToken.isEmpty) {
      const message = 'Your authenticated session could not be restored. Please retry.';
      _discardDeniedAccess(message);
      throw _AccessDenied(message);
    }
    // ensureSession() already resolved the authoritative session above.
    // Build the bearer header from that exact session instead of resolving the
    // session a second time for every one of the six startup requests.
    final headers = <String, String>{
      'Authorization': 'Bearer ${session.accessToken}',
    };
    if (insightFlowWorkspaceId.isNotEmpty) {
      headers['X-InsightFlow-Workspace-ID'] = insightFlowWorkspaceId;
    }
    if (body != null) {
      headers['Content-Type'] = 'application/json';
    }
    final uri = Uri.parse('$insightFlowBackendBaseUrl/v1/authz/management$path');
    final response = await _sendManagementRequest(
      uri,
      headers,
      method: method,
      body: body,
    );
    dynamic data;
    try { data = jsonDecode(response.body); } catch (_) {}
    if (!sameScope()) throw _AccessDenied('Workspace changed.');
    if (response.statusCode == 401 || response.statusCode == 403) {
      final expired = response.statusCode == 401;
      final message = expired
          ? 'Your session is no longer authorized.'
          : 'Your access has changed. Refresh to verify your workspace.';
      _discardDeniedAccess(message);
      if (expired) await InsightFlowSupabaseAuthService.signOut();
      throw _AccessDenied(message);
    }
    if (method == 'GET' && const {429, 502, 503, 504}.contains(response.statusCode)) {
      throw _TemporaryReadFailure('Management service temporarily unavailable.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        data is Map && data['detail'] != null
            ? data['detail'].toString()
            : 'Management request failed.',
      );
    }
    if (data is! Map) {
      throw StateError('Management service returned an invalid response.');
    }
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> _loadWorkspaceDatasetPreview() async {
    try {
      return await request('/data-access/catalog');
    } on _AccessDenied {
      rethrow;
    } catch (error) {
      debugPrint('[management] workspace dataset preview unavailable: $error');
      return const <String, dynamic>{'datasets': <Map<String, dynamic>>[]};
    }
  }

  Future<Map<String, dynamic>> _loadAuditSnapshot() async {
    try {
      return await request('');
    } on _AccessDenied {
      rethrow;
    } catch (error) {
      // Audit and invitation history are secondary to the management shell.
      // A slow legacy snapshot must not block the authorized workspace from
      // rendering its overview, people, or dataset access controls.
      debugPrint('[management] audit snapshot unavailable: $error');
      return const <String, dynamic>{
        'audit': <Map<String, dynamic>>[],
        'invitations': <Map<String, dynamic>>[],
      };
    }
  }

  Future<void> loadAll() {
    final active = _refreshFuture;
    if (active != null) {
      return active;
    }
    final future = _loadAll();
    _refreshFuture = future;
    return future.whenComplete(() {
      if (identical(_refreshFuture, future)) {
        _refreshFuture = null;
      }
    });
  }

  Future<void> _loadAll() async {
    _releaseDatasetWait();
    final generation = ++_loadGeneration;
    final workspace = insightFlowWorkspaceId;
    final requestedSection = RefreshNavigation.read('management_section') ?? section.name;
    final navigationScope = RefreshNavigation.scope;
    bool current() => mounted && generation == _loadGeneration &&
        navigationScope == RefreshNavigation.scope && workspace == insightFlowWorkspaceId;
    final inPlace = !loading && !_detailsPending && _contentError == null &&
        overview.isNotEmpty && _snapshotWorkspace == workspace &&
        navigationScope == _snapshotScope && _sectionAllowed(section);
    if (inPlace) {
      setState(() => _refreshing = true);
    } else if (mounted) {
      final previousPolicy = _uiPolicy();
      final previousCapabilities = _uiCapabilities();
      setState(() {
        loading = true;
        _refreshing = false;
        _loadError = null;
        _failedTabs.clear();
        _showLoadingSkeleton = false;
        error = null;
        // Cold starts and scope changes cannot reuse a previous snapshot.
        _section = ManagementSection.overview;
        // Retain only presentation metadata for the loading placeholder.
        // It never authorizes navigation or actions; the actual policy is
        // cleared and all controls remain unavailable until the new response.
        _loadingManagementTier = previousPolicy['management_tier']?.toString() ?? '';
        _loadingReadOnlyWorkspace = previousPolicy['read_only'] == true;
        _loadingCapabilities = previousCapabilities;
        overview = const {};
        _clearDetails();
      });
      // Delay the full skeleton briefly so fast authorization responses do not
      // flash a placeholder. The generation guard prevents an old timer from
      // changing the loading state of a newer request.
      unawaited(Future<void>.delayed(const Duration(milliseconds: 180), () {
        if (mounted && loading && generation == _loadGeneration &&
            !_showLoadingSkeleton) {
          setState(() => _showLoadingSkeleton = true);
        }
      }));
    }
    try {
      // The dataset panel owns its catalog and checks access independently.
      // Verify navigation before requesting any organization details.
      final r = [await request('/overview')];
      if (!current()) return;
      // The server's UI policy is the single source of truth for the
      // Management Cell navigation. Never infer permissions from a role when
      // this contract is missing, malformed, or contains unknown sections.
      final policySections = _parseAllowedSections(r[0]['ui_policy']);
      final actor = r[0]['actor'];
      final roleId = actor is Map ? actor['role_id']?.toString().trim() ?? '' : '';
      if (roleId.isEmpty || policySections == null) {
        throw StateError(
          'Management permissions could not be verified. Please refresh or contact your administrator.',
        );
      }
      final keepContent = inPlace && sameManagementAccess(overview, r[0]);
      final target = inPlace ? section.name : requestedSection;
      setState(() {
        if (!keepContent) {
          _clearDetails();
          _refreshing = false;
        }
        overview = r[0];
        _snapshotScope = navigationScope;
        _snapshotWorkspace = workspace;
        _loadingManagementTier = _uiPolicy()['management_tier']?.toString() ?? '';
        _loadingReadOnlyWorkspace = _uiPolicy()['read_only'] == true;
        _loadingCapabilities = _uiCapabilities();
        loading = false;
        _showLoadingSkeleton = false;
        _section = policySections.firstWhere(
          (candidate) => candidate.name == target,
          orElse: () => ManagementSection.overview,
        );
        _loadError = null;
        _failedTabs.clear();
        if (section == ManagementSection.dataAccess) _keepDatasetPanel = true;
      });
      if (navigationScope != null && navigationScope == RefreshNavigation.scope) {
        RefreshNavigation.write('management_section', section.name);
      }
      final plan = ManagementTabPlan(policySections);
      if (overview['locations'] is List) {
        locations = maps(overview['locations']);
        plan.completed.add(ManagementRead.locations);
      }
      if (section == ManagementSection.dataAccess && !keepContent) {
        _restoreOnce(navigationScope);
        // Start background reads after the catalogue has painted, or as soon
        // as the user explicitly selects a different screen.
        _datasetWait = Completer<void>();
        await _datasetWait!.future;
        if (!current()) return;
      }

      Future<Map<String, dynamic>> read(ManagementRead resource) => switch (resource) {
        ManagementRead.locations => request('/locations'),
        ManagementRead.sections => request('/sections'),
        ManagementRead.people => request('/people'),
        ManagementRead.assignments => request('/assignments'),
        ManagementRead.activity => _loadAuditSnapshot(),
        ManagementRead.catalog => _loadWorkspaceDatasetPreview(),
      };

      _AccessDenied? denied;
      Future<void> fetch(ManagementRead resource) async {
        try {
          final value = await read(resource);
          if (!current() || denied != null) return;
          switch (resource) {
            case ManagementRead.locations: locations = maps(value['locations']);
            case ManagementRead.sections: sections = maps(value['sections']);
            case ManagementRead.people: people = maps(value['people']);
            case ManagementRead.assignments: assignments = maps(value['assignments']);
            case ManagementRead.activity:
              audit = maps(value['audit']);
              invitations = maps(value['invitations']);
            case ManagementRead.catalog: workspaceDatasets = maps(value['datasets']);
          }
        } on _AccessDenied catch (e) {
          denied = e;
        } catch (_) {
          plan.failed.add(resource);
        }
      }

      Future<bool> advance() async {
        await plan.advance(section, fetch);
        if (!current()) return false;
        if (denied != null) {
          setState(() {
            _refreshing = false;
            overview = const {};
            _clearDetails();
            error = denied!.message;
          });
          return false;
        }
        setState(() {
          _readyTabs.addAll(policySections.where(plan.ready));
          _failedTabs.addAll(policySections.where(plan.blocked));
        });
        return true;
      }

      while (current() && !plan.ready(section) && !plan.blocked(section)) {
        if (!await advance()) return;
      }
      if (!current()) return;
      if (_refreshing && plan.blocked(section)) {
        feedback('Refresh interrupted. Showing the last available data.', GlassToastType.warning);
      }
      setState(() => _refreshing = false);
      _restoreOnce(navigationScope);

      Future<void> warmRemaining() async {
        await WidgetsBinding.instance.endOfFrame;
        while (current() && plan.hasWork(section)) {
          if (!await advance()) return;
          if (plan.ready(section)) await WidgetsBinding.instance.endOfFrame;
        }
        if (current() && !_keepDatasetPanel && _sectionAllowed(ManagementSection.dataAccess)) {
          setState(() => _keepDatasetPanel = true);
        }
      }
      unawaited(warmRemaining());
    } catch (e) {
      if (!current()) return;
      if (_refreshing && (e is http.ClientException || e is TimeoutException ||
          e is _TemporaryReadFailure)) {
        setState(() => _refreshing = false);
        feedback('Refresh interrupted. Showing the last available data.', GlassToastType.warning);
        return;
      }
      setState(() {
        final message = e.toString().replaceFirst('Bad state: ', '');
        if (loading || _refreshing || e is _AccessDenied) {
          _refreshing = false;
          overview = const {};
          _clearDetails();
          error = message;
        } else {
          _loadError = message;
        }
        loading = false;
        _showLoadingSkeleton = false;
      });
    }
  }

  void _clearDetails() {
    _notifications.clear();
    _readyTabs.clear();
    _keepDatasetPanel = false;
    if (_datasetPanelKey.currentState != null) {
      _datasetPanelKey = GlobalKey<ManagedDatasetAccessWorkspaceState>();
    }
    locations = [];
    sections = [];
    people = [];
    assignments = [];
    audit = [];
    invitations = [];
    workspaceDatasets = [];
    _selectedAssignmentProfile = null;
    _assignmentProfileFuture = null;
    _showIdProof = false;
    _isCurrentUserProfile = false;
    selectedLocation = null;
    selectedSection = null;
    selectedRole = null;
    auditCategory = null;
  }

  void _restoreOnce(String? navigationScope) {
    if (_restoredNavigation || navigationScope == null ||
        navigationScope != RefreshNavigation.scope) return;
    _restoredNavigation = true;
    _restoreNavigation(navigationScope);
  }

  void _restoreNavigation(String? scope) {
    if (scope == null || scope != RefreshNavigation.scope) return;
    final route = RefreshNavigation.read('analysis_route');
    final profile = RefreshNavigation.read('management_profile');
    final datasetId = RefreshNavigation.read('analysis_dataset');
    final versionId = RefreshNavigation.read('analysis_version');
    final workingCopyId = RefreshNavigation.read('analysis_working_copy');
    final view = RefreshNavigation.read('analysis_view') ?? 'AI_ANALYTICS';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || loading || error != null ||
          scope != RefreshNavigation.scope ||
          ModalRoute.of(context)?.isFirst != true) return;
      if (route == 'analysis') {
        if (!_canUi('analysis.run')) {
          clearInsightFlowAnalysisNavigation();
          return;
        }
        openInsightFlowAnalysis(
          context,
          authorized: _canUi('analysis.run'),
          initialView: view,
          managedDatasetId: datasetId,
          managedVersionId: versionId,
          managedWorkingCopyId: workingCopyId,
          restoreAccount: RefreshNavigation.read('account_page') == 'account',
        );
        return;
      }
      if (profile == 'self') {
        _showCurrentUserProfile();
      } else if (profile != null &&
          (section == ManagementSection.people || section == ManagementSection.organization)) {
        // Restore only a target present in the freshly authorized assignment list.
        for (final assignment in assignments) {
          if (assignment['assignment_id']?.toString() == profile) {
            _showAssignmentProfile(assignment);
            return;
          }
        }
        RefreshNavigation.write('management_profile', null);
      }
    });
  }

  String _managementRole() {
    final actor = overview['actor'];
    return actor is Map ? actor['role_id']?.toString().trim() ?? '' : '';
  }

  bool get _isOrganizationOwner => _managementRole() == 'organization_owner';

  Map<String, dynamic> _uiPolicy() {
    final raw = overview['ui_policy'];
    return raw is Map ? Map<String, dynamic>.from(raw) : const {};
  }

  Set<String> _uiCapabilities() {
    final raw = _uiPolicy()['capabilities'];
    if (raw is! List) return const <String>{};
    return raw.map((value) => value.toString()).toSet();
  }

  bool _canUi(String capability) => _uiCapabilities().contains(capability);

  String _uiRoleLabel() {
    final actor = overview['actor'];
    final actorMap = actor is Map ? actor : const <String, dynamic>{};
    final managementRole = _managementRole();

    // "employee" is the access-control role, not necessarily the person's
    // assigned professional role (for example Data Analyst or Data Engineer).
    // Prefer the assigned role from the authoritative management actor payload
    // when the broad employee role is used; keep the policy label for the
    // organization-level roles.
    if (managementRole.toLowerCase() == 'employee') {
      for (final key in const [
        'assigned_role',
        'employee_role',
        'job_role',
        'professional_role',
        'designation',
        'job_title',
        'position',
        'specialization',
        'role_name',
      ]) {
        final assigned = actorMap[key]?.toString().trim() ?? '';
        if (assigned.isNotEmpty && assigned.toLowerCase() != 'employee') {
          return _roleLabel(assigned);
        }
      }
    }

    final value = _uiPolicy()['role_label']?.toString().trim() ?? '';
    return value.isNotEmpty ? value : _roleLabel(managementRole);
  }

  String _uiScopeLabel() {
    final value = _uiPolicy()['scope_label']?.toString().trim() ?? '';
    return value.isNotEmpty ? value : 'Assigned workspace';
  }

  List<ManagementSection>? _parseAllowedSections(dynamic rawPolicy) {
    if (rawPolicy is! Map) return null;
    final rawSections = rawPolicy['sections'];
    if (rawSections is! List || rawSections.isEmpty) return null;

    const sectionByPolicyKey = <String, ManagementSection>{
      'overview': ManagementSection.overview,
      'organization': ManagementSection.organization,
      'people': ManagementSection.people,
      'dataAccess': ManagementSection.dataAccess,
      'invitations': ManagementSection.invitations,
      'audit': ManagementSection.audit,
    };
    final parsed = <ManagementSection>[];
    for (final raw in rawSections) {
      if (raw is! String) return null;
      final section = sectionByPolicyKey[raw];
      // Unknown or malformed values invalidate the whole policy. Silently
      // dropping values can make a partially understood policy look valid.
      if (section == null || parsed.contains(section)) return null;
      parsed.add(section);
    }

    // Overview is the safe landing page for every authorized management role.
    // If the server omits it, do not render any Management Cell navigation.
    if (!parsed.contains(ManagementSection.overview)) return null;
    return List<ManagementSection>.unmodifiable(parsed);
  }

  List<ManagementSection> _allowedSections() =>
      _parseAllowedSections(overview['ui_policy']) ?? const [];

  bool _sectionAllowed(ManagementSection value) =>
      _allowedSections().contains(value);

  InputDecoration input(String label, {double radius = 14}) => InputDecoration(
    labelText: label,
    labelStyle: const TextStyle(color: _figmaMuted, fontSize: 12),
    floatingLabelStyle: const TextStyle(color: _figmaViolet, fontSize: 12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: _figmaMuted.withValues(alpha: 0.28)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: _figmaMuted.withValues(alpha: 0.22)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: _figmaViolet.withValues(alpha: 0.65)),
    ),
  );

  InputDecoration _glassInput(String label, {double radius = 14}) =>
      input(label, radius: radius).copyWith(
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
      );

  Widget surface(Widget child) => _managementPanel(
    padding: const EdgeInsets.all(16),
    child: child,
  );

  Widget _managementPanel({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(14),
    double radius = 16,
  }) => Container(
    clipBehavior: Clip.antiAlias,
    padding: padding,
    decoration: BoxDecoration(
      color: _figmaPanel,
      border: Border.all(color: _figmaLine),
      borderRadius: BorderRadius.circular(radius),
    ),
    child: child,
  );

  void feedback(Object message, [GlassToastType? type]) {
    if (mounted) {
      if (message is String && type == null) _notifications.record(message);
      showAppToast(context, message, type ??
          (message is String ? GlassToastType.success : GlassToastType.error));
    }
  }

  Future<void> _inviteEmployee() async {
    final emailController = TextEditingController();
    // Generic `employee` is intentionally not a valid invitation role.
    const roleOptions = <String>[
      'manager',
      'team_lead',
      'data_analyst',
      'senior_data_analyst',
      'business_analyst',
      'data_scientist',
      'data_engineer',
      'ml_engineer',
      'analytics_engineer',
      'bi_developer',
      'data_architect',
      'data_quality_analyst',
      'data_governance_analyst',
      'external_viewer',
    ];
    String role = 'data_analyst';
    if (locations.isEmpty) { feedback(StateError('Create an active branch/location before inviting an employee.')); return; }
    String locationId = selectedLocation ?? locations.first['location_id'].toString();
    int expiryDays = 7;

    final result = await GlassDialog.show<Map<String, dynamic>>(
      context: context,
      title: 'Invite employee',
      message: '',
      content: StatefulBuilder(
        builder: (dialogContext, setDialogState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Send an InsightFlow invitation to an email address. '
              'The server will apply the current workspace authorization and role rules.',
              style: TextStyle(
                color: _figmaMuted,
                fontSize: 12,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: emailController,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: input('Employee email'),
            ),
            if (_isOrganizationOwner) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: locationId,
                decoration: _glassInput('Branch / Location'),
                items: locations.map((value) => DropdownMenuItem<String>(value: value['location_id'].toString(), child: Text(value['name'].toString()))).toList(),
                onChanged: (value) { if (value != null) setDialogState(() => locationId = value); },
              ).withManagementGlass(),
            ],
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
                isExpanded: true,
              initialValue: role,
              decoration: _glassInput('Role'),
              items: roleOptions
                  .map(
                    (value) => DropdownMenuItem<String>(
                      value: value,
                      child: Text(_roleLabel(value)),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) setDialogState(() => role = value);
              },
            ).withManagementGlass(),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
                isExpanded: true,
              initialValue: expiryDays,
              decoration: _glassInput('Invitation expiry'),
              items: const [3, 7, 14, 30]
                  .map(
                    (days) => DropdownMenuItem<int>(
                      value: days,
                      child: Text('$days days'),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) setDialogState(() => expiryDays = value);
              },
            ).withManagementGlass(),
          ],
        ),
      ),
      actions: [
        GlassDialogAction(
          label: 'Cancel',
          onPressed: () => Navigator.pop(context, null),
        ),
        GlassDialogAction(
          label: 'Send invitation',
          isPrimary: true,
          onPressed: () {
            final email = emailController.text.trim();
            if (email.isEmpty || !email.contains('@')) {
              showAppToast(context, 'Enter a valid employee email.', GlassToastType.warning);
              return;
            }
            Navigator.pop(context, {
              'email': email,
              'role_id': role,
              'location_id': locationId,
              'expires_at': DateTime.now()
                  .add(Duration(days: expiryDays))
                  .toUtc()
                  .millisecondsSinceEpoch,
            });
          },
        ),
      ],
    );

    emailController.dispose();
    if (result == null || !mounted) return;

    if (insightFlowWorkspaceId.trim().isEmpty) {
      feedback(
        StateError(
          'Workspace authorization context is unavailable. Please refresh the management workspace.',
        ),
      );
      return;
    }

    try {
      final headers = await supabaseAuthHeaders();
      headers['Content-Type'] = 'application/json';
      final response = await http
          .post(
            Uri.parse('$insightFlowBackendBaseUrl/v1/authz/invitations'),
            headers: headers,
            body: jsonEncode({
              'workspace_id': insightFlowWorkspaceId,
              'email': result['email'],
              'role_id': result['role_id'],
              'location_id': result['location_id'],
              'expires_at': result['expires_at'],
            }),
          )
          .timeout(_managementRequestTimeout);

      dynamic data;
      try {
        data = jsonDecode(response.body);
      } catch (_) {}

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError(
          data is Map && data['detail'] != null
              ? data['detail'].toString()
              : 'Employee invitation could not be sent.',
        );
      }

      final deliveryStatus =
          data is Map ? data['email_delivery_status']?.toString() : null;
      if (deliveryStatus == 'initiated') {
        feedback('Invitation email initiated successfully.');
        if (mounted) showParticleFeedback(context);
      } else if (deliveryStatus == 'existing_account') {
        feedback(
          'The email already belongs to an existing confirmed account; '
          'no duplicate Auth account was created.',
          GlassToastType.info,
        );
      } else {
        feedback('Invitation created.');
      }
      await loadAll();
    } catch (e) {
      feedback(e, GlassToastType.error);
    }
  }
  Future<void> createLocation() async {
    final name = TextEditingController(), id = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (c) => _ManagementGlassDialog(
      title: const Text('Create location'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: input('Location name')),
        const SizedBox(height: 12),
        TextField(controller: id, decoration: input('Branch identifier')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')).withManagementGlass(radius: 24),
        FilledButton(onPressed: () => Navigator.pop(c, name.text.trim().isNotEmpty && id.text.isNotEmpty), child: const Text('Create')).withManagementGlass(radius: 24),
      ],
    )) ?? false;
    if (!ok) { name.dispose(); id.dispose(); return; }
    try {
      await request('/locations', method: 'POST', body: {'name': name.text.trim(), 'branch_identifier': id.text});
      feedback('Location created.');
      await loadAll();
    } catch (e) { feedback(e, GlassToastType.error); }
    name.dispose(); id.dispose();
  }

  Future<void> editLocation(Map<String, dynamic> location) async {
    final locationId = location['location_id']?.toString() ?? '';
    if (locationId.isEmpty || !_canUi('location.update')) return;
    final name = TextEditingController(text: location['name']?.toString() ?? '');
    final identifier = TextEditingController(
      text: location['branch_identifier']?.toString() ?? locationId,
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => _ManagementGlassDialog(
        title: const Text('Edit branch name'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: name,
            decoration: input('Branch name'),
            textInputAction: TextInputAction.done,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: identifier,
            readOnly: true,
            decoration: input('Primary branch identifier (immutable)'),
          ),
          const SizedBox(height: 7),
          const Text(
            'The primary branch identifier and location ID cannot be changed.',
            style: TextStyle(color: _figmaMuted, fontSize: 10),
          ),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ).withManagementGlass(radius: 24),
          FilledButton(
            onPressed: () => Navigator.pop(
              dialogContext,
              name.text.trim().isNotEmpty,
            ),
            child: const Text('Save changes'),
          ).withManagementGlass(radius: 24),
        ],
      ),
    ) ?? false;
    if (!ok) {
      name.dispose();
      identifier.dispose();
      return;
    }
    try {
      await request(
        '/locations/$locationId',
        method: 'PATCH',
        body: {'name': name.text.trim()},
      );
      feedback('Branch details updated. Its primary identity was preserved.');
      await loadAll();
      if (mounted && _sectionAllowed(ManagementSection.organization)) {
        setState(() => section = ManagementSection.organization);
      }
    } catch (e) {
      feedback(e, GlassToastType.error);
    }
    name.dispose();
    identifier.dispose();
  }

  Future<void> createSection() async {
    if (locations.isEmpty) { feedback(StateError('Create a location first.')); return; }
    final name = TextEditingController();
    var location = selectedLocation ?? locations.first['location_id'].toString();
    final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) => _ManagementGlassDialog(
      title: const Text('Create section'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(
                isExpanded: true,
          initialValue: location, decoration: const InputDecoration(labelText: 'Location'),
          items: locations.map((x) => DropdownMenuItem(value: x['location_id'].toString(), child: Text(x['name'].toString()))).toList(),
          onChanged: (v) => set(() => location = v ?? location)).withManagementGlass(),
        const SizedBox(height: 12),
        TextField(controller: name, decoration: input('Section name')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')).withManagementGlass(radius: 24),
        FilledButton(onPressed: () => Navigator.pop(c, name.text.trim().isNotEmpty), child: const Text('Create')).withManagementGlass(radius: 24),
      ],
    ))) ?? false;
    if (!ok) { name.dispose(); return; }
    try {
      await request('/sections', method: 'POST', body: {'location_id': location, 'name': name.text.trim()});
      feedback('Section created.');
      await loadAll();
    } catch (e) { feedback(e, GlassToastType.error); }
    name.dispose();
  }

  Future<void> assignManager({bool replace = false}) async {
    if (locations.isEmpty || people.isEmpty) { feedback(StateError('An active location and person are required.')); return; }
    var location = selectedLocation ?? locations.first['location_id'].toString();
    var principal = people.first['principal_id'].toString();
    final active = _uniquePeople(people.where((p) => p['status'] == 'active' && p['principal_id'] != null));
    if (active.isEmpty) { feedback(StateError('No active people are available.')); return; }
    principal = active.first['principal_id'].toString();
    final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) => _ManagementGlassDialog(
      title: Text(replace ? 'Replace Manager' : 'Assign Manager'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(isExpanded: true, initialValue: location, decoration: const InputDecoration(labelText: 'Location'),
          items: locations.map((x) => DropdownMenuItem(value: x['location_id'].toString(), child: Text(x['name'].toString()))).toList(),
          onChanged: (v) => set(() => location = v ?? location)).withManagementGlass(),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(isExpanded: true, initialValue: principal, decoration: const InputDecoration(labelText: 'Person'),
          items: active.map((x) => DropdownMenuItem(value: x['principal_id'].toString(), child: Text(x['employee_id'].toString()))).toList(),
          onChanged: (v) => set(() => principal = v ?? principal)).withManagementGlass(),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')).withManagementGlass(radius: 24),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')).withManagementGlass(radius: 24),
      ],
    ))) ?? false;
    if (!ok) return;
    try {
      await request(replace ? '/assignments/manager/change' : '/assignments/manager',
        method: 'POST', body: {'location_id': location, 'principal_id': principal});
      feedback(replace ? 'Manager replaced.' : 'Manager assigned.');
      await loadAll();
    } catch (e) { feedback(e, GlassToastType.error); }
  }

  Future<void> assignTeamLead() async {
    final active = _uniquePeople(people.where((p) => p['status'] == 'active' && p['principal_id'] != null));
    final managerRequest = _canUi('team_lead.request') && !_canUi('team_lead.assign');
    if (locations.isEmpty || sections.isEmpty || active.isEmpty) { feedback(StateError('An active location, section, and person are required.')); return; }
    var location = selectedLocation ?? locations.first['location_id'].toString();
    var sectionId = selectedSection ?? sections.first['section_id'].toString();
    var principal = active.first['principal_id'].toString();
    final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) {
      final matching = sections.where((x) => x['location_id'].toString() == location).toList();
      if (matching.isNotEmpty && !matching.any((x) => x['section_id'].toString() == sectionId)) sectionId = matching.first['section_id'].toString();
      return _ManagementGlassDialog(
        title: const Text('Assign Team Lead'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(isExpanded: true, initialValue: location, decoration: const InputDecoration(labelText: 'Location'),
            items: locations.map((x) => DropdownMenuItem(value: x['location_id'].toString(), child: Text(x['name'].toString()))).toList(),
            onChanged: (v) => set(() => location = v ?? location)).withManagementGlass(),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(isExpanded: true, initialValue: matching.isEmpty ? null : sectionId, decoration: const InputDecoration(labelText: 'Section'),
            items: matching.map((x) => DropdownMenuItem(value: x['section_id'].toString(), child: Text(x['name'].toString()))).toList(),
            onChanged: (v) => set(() => sectionId = v ?? sectionId)).withManagementGlass(),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(isExpanded: true, initialValue: principal, decoration: const InputDecoration(labelText: 'Person'),
            items: active.map((x) => DropdownMenuItem(value: x['principal_id'].toString(), child: Text(x['employee_id'].toString()))).toList(),
            onChanged: (v) => set(() => principal = v ?? principal)).withManagementGlass(),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')).withManagementGlass(radius: 24),
          FilledButton(onPressed: matching.isEmpty ? null : () => Navigator.pop(c, true), child: const Text('Save')).withManagementGlass(radius: 24),
        ],
      );
    })) ?? false;
    if (!ok) return;
    try {
      await request(
        managerRequest ? '/assignments/team-lead/request' : '/assignments/team-lead',
        method: 'POST',
        body: {'location_id': location, 'section_id': sectionId, 'principal_id': principal},
      );
      feedback(managerRequest
          ? 'Team Lead assignment request sent to the Branch Head.'
          : 'Team Lead assigned.');

      await loadAll();
    } catch (e) { feedback(e, GlassToastType.error); }
  }

  int level(dynamic role) => {'external_viewer': 10, 'data_analyst': 20, 'senior_data_analyst': 20, 'business_analyst': 20, 'data_scientist': 20, 'data_engineer': 20, 'ml_engineer': 20, 'analytics_engineer': 20, 'bi_developer': 20, 'data_architect': 20, 'data_quality_analyst': 20, 'data_governance_analyst': 20, 'team_lead': 30, 'manager': 40, 'branch_head': 45, 'organization_owner': 50}[role?.toString()] ?? 0;

  Future<void> reporting(Map<String, dynamic> a) async {
    final candidates = assignments.where((x) =>
      x['status'] == 'active' && x['location_id'] == a['location_id'] &&
      x['principal_id'] != a['principal_id'] &&
      (x['role_id'] != 'team_lead' || (x['section_id'] != null &&
          (a['section_id'] == null || x['section_id'] == a['section_id']))) &&
      x['assignment_id'] != a['assignment_id'] && level(x['role_id']) > level(a['role_id'])).toList();
    String? parent = a['reports_to_assignment_id']?.toString();
    final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) => _ManagementGlassDialog(
      title: const Text('Reporting relationship'),
      content: DropdownButtonFormField<String?>(
                isExpanded: true,
        initialValue: candidates.any((x) => x['assignment_id'].toString() == parent) ? parent : null,
        decoration: const InputDecoration(labelText: 'Reports to'),
        items: [
          const DropdownMenuItem<String?>(value: null, child: Text('No direct reporting target')),
          ...candidates.map((x) => DropdownMenuItem<String?>(value: x['assignment_id'].toString(), child: Text([x['employee_id'], _roleLabel(x['role_id'].toString()), x['section_name']].whereType<String>().join(' · ')))),
        ],
        onChanged: (v) => set(() => parent = v),
      ).withManagementGlass(),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')).withManagementGlass(radius: 24),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')).withManagementGlass(radius: 24),
      ],
    ))) ?? false;
    if (!ok) return;
    try {
      await request('/assignments/reporting', method: 'POST',
        body: {'assignment_id': a['assignment_id'], 'reports_to_assignment_id': parent});
      feedback('Reporting relationship updated.');
      await loadAll();
    } catch (e) { feedback(e, GlassToastType.error); }
  }

  Widget _eyebrow(String text) => Text(
    text.toUpperCase(),
    style: const TextStyle(color: _figmaMuted, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.0),
  );

  // ignore: unused_element
  Widget _title(String text, {String? detail, IconData? icon}) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (icon != null) ...[
        Icon(icon, size: 18, color: _figmaViolet),
        const SizedBox(width: 10),
      ],
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(text, style: const TextStyle(color: _figmaText, fontSize: 18, fontWeight: FontWeight.w700)),
        if (detail != null) ...[
          const SizedBox(height: 4),
          Text(detail, style: const TextStyle(color: _figmaMuted, fontSize: 12, height: 1.4)), 
        ],
      ])),
    ],
  );

  Widget _statusDot(String status) {
    final s = status.toLowerCase();
    final color = s == 'active' || s == 'accepted' || s == 'success'
        ? TechColors.statusGreen
        : s == 'pending' || s == 'invited'
            ? TechColors.statusAmber
            : s == 'suspended' || s == 'revoked' || s == 'error'
                ? TechColors.statusRed
                : TechColors.statusBlue;
    return Container(width: 7, height: 7, decoration: BoxDecoration(
      shape: BoxShape.circle, color: color,
      boxShadow: [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 8)],
    ));
  }

  Widget _glassRow({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
  }) => ManagementDashboardCard(
    padding: padding,
    radius: 12,
    child: child,
  );

  Widget _actionChip(String label, IconData icon, VoidCallback? onPressed, {bool accent = false}) =>
      OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: accent ? _figmaBackground : _figmaText,
          backgroundColor: accent ? _figmaPrimary.withValues(alpha: .86) : Colors.transparent,
          side: BorderSide.none,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ).withManagementGlass(radius: 12);

  Widget metric(String label, dynamic value, {IconData? icon}) => _managementPanel(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    radius: 14,
    child: Row(
      children: [
        Container(
          width: 6,
          height: 34,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            color: _figmaViolet.withValues(alpha: 0.75),
            boxShadow: [
              BoxShadow(
                color: _figmaViolet.withValues(alpha: 0.20),
                blurRadius: 10,
              ),
            ],
          ),
        ),
        const SizedBox(width: 11),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _eyebrow(label),
            const SizedBox(height: 5),
            Text((value ?? 0).toString(), style: const TextStyle(
              color: _figmaText,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            )),
          ],
        )),
        if (icon != null) Icon(icon, size: 15, color: _figmaMuted),
      ],
    ),
  );

  int _overviewCount(dynamic summaryValue, int fallback) {
    if (summaryValue is num) return summaryValue.toInt();
    final parsed = int.tryParse(summaryValue?.toString() ?? '');
    return parsed ?? fallback;
  }

  String _humanizeAuditAction(String action) {
    final normalized = action
        .replaceAll(RegExp(r'^[A-Z_]+\\.'), '')
        .replaceAll('_', ' ')
        .trim()
        .toLowerCase();
    if (normalized.isEmpty) return 'Management activity';
    return normalized[0].toUpperCase() + normalized.substring(1);
  }

  String _relativeActivityTime(String value) {
    final timestamp = DateTime.tryParse(value)?.toLocal();
    if (timestamp == null) return '';
    final difference = DateTime.now().difference(timestamp);
    if (difference.isNegative || difference.inMinutes < 1) return 'Just now';
    if (difference.inMinutes < 60) return '${difference.inMinutes} min ago';
    if (difference.inHours < 24) return '${difference.inHours} hr ago';
    if (difference.inDays < 7) return '${difference.inDays} days ago';
    return '${timestamp.day}/${timestamp.month}/${timestamp.year}';
  }

  Widget _overviewActivityItem(Map<String, dynamic> event) {
    final action = event['action']?.toString() ?? '';
    final outcome = event['outcome']?.toString() ?? '';
    final timestamp = event['created_at']?.toString() ?? '';
    final actor = event['actor_name']?.toString().trim();
    final description = actor != null && actor.isNotEmpty
        ? '$actor · ${_humanizeAuditAction(action)}'
        : _humanizeAuditAction(action);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _glassRow(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        child: Row(
          children: [
            _statusDot(outcome),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(description, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _figmaText, fontSize: 11, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(outcome.isEmpty ? 'Management activity' : outcome, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _figmaMuted, fontSize: 10)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(_relativeActivityTime(timestamp), style: const TextStyle(color: _figmaMuted, fontSize: 9)),
          ],
        ),
      ),
    );
  }

    Widget _overviewSkeleton() {
    Widget block({double height = 12, double? width, double radius = 7}) =>
      ManagementShimmerBlock(height: height, width: width, radius: radius);
    Widget panel({required Widget child, EdgeInsets padding = const EdgeInsets.all(15)}) => ManagementDashboardCard(
      padding: padding,
      radius: 12,
      child: child,
    );
    Widget metricCard() => ManagementDashboardCard(
      constraints: const BoxConstraints(minHeight: 116),
      padding: const EdgeInsets.all(15),
      radius: 11,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(width: 43, height: 43, decoration: BoxDecoration(color: const Color(0x22A995FF), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFF2B3344))), child: Center(child: block(width: 17, height: 17, radius: 5))),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          block(width: 88, height: 10), const SizedBox(height: 9), block(width: 54, height: 24), const SizedBox(height: 8), block(width: 104, height: 10),
        ])),
      ]),
    );
    Widget panelContent({int rows = 3}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [block(width: 26, height: 26, radius: 8), const SizedBox(width: 9), block(width: 120, height: 13)]),
      const SizedBox(height: 14),
      ...List.generate(rows, (i) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(children: [
        if (i == 0) block(width: 30, height: 30, radius: 20),
        if (i == 0) const SizedBox(width: 9),
        Expanded(child: block(height: 11, width: i == 1 ? 155 : null)),
        const SizedBox(width: 12),
        block(width: 56, height: 10),
      ]))),
    ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ManagementDashboardCard(
        padding: const EdgeInsets.all(20),
        radius: 16,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 44, height: 44, decoration: BoxDecoration(color: const Color(0xFF1C2230), borderRadius: BorderRadius.circular(12)), child: Center(child: block(width: 20, height: 20, radius: 6))),
          const SizedBox(width: 13),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            block(width: 142, height: 10), const SizedBox(height: 10), block(width: 218, height: 23), const SizedBox(height: 8), block(width: 270, height: 12),
          ])),
        ]),
      ),
      const SizedBox(height: 14),
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth < 560 ? 1 : constraints.maxWidth < 980 ? 2 : 4;
        final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
        return Wrap(spacing: 10, runSpacing: 10, children: List.generate(4, (_) => SizedBox(width: width, child: metricCard())));
      }),
      const SizedBox(height: 14),
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth < 820 ? 1 : 2;
        final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
        return Wrap(spacing: 12, runSpacing: 12, children: List.generate(4, (i) => SizedBox(width: width, child: panel(child: panelContent(rows: i == 0 ? 4 : 3)))));
      }),
    ]);
  }

  String _professionalWorkspaceSubtitle() {
    final designation = _uiRoleLabel().toLowerCase();
    if (designation.contains('data analyst')) {
      return 'Explore authorized datasets, investigate trends and build KPI reports from your assigned data.';
    }
    if (designation.contains('data scientist')) {
      return 'Use authorized datasets for statistical exploration, experimentation and model development.';
    }
    if (designation.contains('data engineer')) {
      return 'Prepare authorized data sources, inspect quality and work with approved pipeline inputs.';
    }
    if (designation.contains('bi developer')) {
      return 'Build reporting views and dashboards from the datasets and metrics assigned to your account.';
    }
    if (designation.contains('data quality')) {
      return 'Focus on validation, consistency checks and quality monitoring across your authorized data.';
    }
    if (designation.contains('business analyst')) {
      return 'Translate authorized business data into clear metrics, trends and actionable reporting.';
    }
    return 'Start from your authorized datasets and the analysis tools available to your assigned professional role.';
  }

  Widget _roleWorkspaceOverview({
    required String title,
    required String subtitle,
    required String notice,
    required bool readOnly,
    required bool teamWorkspace,
  }) {
    final activePeople = people.where((person) =>
        (person['status']?.toString().toLowerCase() ?? '') == 'active').length;
    final activeAssignments = assignments.where((item) =>
        (item['status']?.toString().toLowerCase() ?? '') == 'active').length;
    final metrics = <(String, String, IconData)>[
      if (teamWorkspace) ...[
        ('Assigned people', _uniquePeople(people).length.toString(), Icons.groups_outlined),
        ('Active people', activePeople.toString(), Icons.verified_user_outlined),
        ('Active assignments', activeAssignments.toString(), Icons.assignment_turned_in_outlined),
      ] else ...[
        (readOnly ? 'Dataset access' : 'Professional role',
          readOnly ? 'Read only' : _uiRoleLabel(),
          readOnly ? Icons.visibility_outlined : Icons.badge_outlined),
        ('Analytics access', _canUi('analysis.run') ? 'Available' : 'Not granted',
          Icons.auto_awesome_outlined),
        ('Dataset workspace', _sectionAllowed(ManagementSection.dataAccess) ? 'Available' : 'Not assigned',
          Icons.dataset_outlined),
      ],
    ];
    final actions = <Widget>[];
    if (_sectionAllowed(ManagementSection.dataAccess)) {
      actions.add(_dashboardAction(
        readOnly ? 'VIEW AUTHORIZED DATASETS' : 'OPEN DATA & ACCESS',
        Icons.dataset_outlined,
        () => setState(() => section = ManagementSection.dataAccess),
        primary: true,
      ));
    }
    if (_canUi('analysis.run') && !readOnly) {
      actions.add(_dashboardAction(
        'OPEN AI ANALYTICS',
        Icons.auto_awesome,
        () => openInsightFlowAnalysis(context, authorized: _canUi('analysis.run'), initialView: 'AI_ANALYTICS'),
      ));
    }
    if (teamWorkspace && _sectionAllowed(ManagementSection.people)) {
      actions.add(_dashboardAction(
        'MANAGE TEAM',
        Icons.people_outline,
        () => setState(() => section = ManagementSection.people),
      ));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ManagementDashboardCard(
        padding: const EdgeInsets.all(20),
        accent: const Color(0xFFA995FF),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _eyebrow(readOnly ? 'READ-ONLY WORKSPACE' : _uiRoleLabel().toUpperCase()),
          const SizedBox(height: 9),
          Text(title, style: const TextStyle(
            color: Colors.white, fontSize: 23, fontWeight: FontWeight.w800,
          )),
          const SizedBox(height: 7),
          Text(subtitle, style: const TextStyle(
            color: Color(0xFFA6B0C3), fontSize: 12, height: 1.45,
          )),
          const SizedBox(height: 15),
          Wrap(spacing: 8, runSpacing: 8, children: actions),
        ]),
      ),
      const SizedBox(height: 13),
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth < 560 ? 1 : 3;
        final gap = 10.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(spacing: gap, runSpacing: gap, children: metrics.map((metric) =>
          SizedBox(width: width, child: ManagementDashboardCard(
            padding: const EdgeInsets.all(14),
            radius: 12,
            child: Row(children: [
              Icon(metric.$3, color: const Color(0xFF66DFE8), size: 22),
              const SizedBox(width: 11),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(metric.$2, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: metric.$2.length > 13 ? 14 : 22,
                    fontWeight: FontWeight.w800,
                  )),
                const SizedBox(height: 3),
                Text(metric.$1, style: const TextStyle(
                  color: Color(0xFFA6B0C3), fontSize: 10,
                )),
              ])),
            ]),
          )),
        ).toList());
      }),
      const SizedBox(height: 13),
      ManagementDashboardCard(
        padding: const EdgeInsets.all(15),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(readOnly ? Icons.visibility_outlined : Icons.info_outline,
            color: const Color(0xFF66DFE8), size: 19),
          const SizedBox(width: 10),
          Expanded(child: Text(notice, style: const TextStyle(
            color: Color(0xFFA6B0C3), fontSize: 11, height: 1.45,
          ))),
        ]),
      ),
      if (teamWorkspace) ...[
        const SizedBox(height: 13),
        ManagementDashboardCard(padding: const EdgeInsets.all(15), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(readOnly ? 'Authorized people' : 'Team members',
              style: const TextStyle(color: _figmaText, fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 9),
            if (people.isEmpty)
              const Text('No people are currently available in this authorized scope.',
                style: TextStyle(color: _figmaMuted, fontSize: 11))
            else
              ...people.take(6).map((person) {
                final name = person['full_name']?.toString().trim().isNotEmpty == true
                    ? person['full_name'].toString()
                    : (person['employee_id']?.toString() ?? 'Profile incomplete');
                return ManagementDashboardCard(
                  radius: 8,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(children: [
                    const Icon(Icons.person_outline, color: Color(0xFF66DFE8), size: 17),
                    const SizedBox(width: 9),
                    Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFFF3F5FA), fontSize: 11))),
                    Text(_roleLabel(person['role_id']?.toString() ?? ''),
                      style: const TextStyle(color: _figmaMuted, fontSize: 9)),
                  ]),
                );
              }),
          ],
        )),
      ],
    ]);
  }

  Widget overviewView() {
    final tier = _uiPolicy()['management_tier']?.toString() ?? '';
    final readOnly = _uiPolicy()['read_only'] == true;
    if (tier == 'team') {
      return _roleWorkspaceOverview(
        title: 'Team management',
        subtitle: 'Coordinate your assigned employees, workload and authorized datasets from one focused workspace.',
        notice: 'Changes to trusted branch data remain proposals for Branch Head review unless the backend has granted an explicit, current upload permission for this branch.',
        readOnly: false,
        teamWorkspace: true,
      );
    }
    if (tier == 'section') {
      return _roleWorkspaceOverview(
        title: 'Team operations',
        subtitle: 'Coordinate assigned employees, distribute only authorized dataset copies and track operational access.',
        notice: 'Dataset distribution is limited to resources authorized for your assigned section. Escalate broader access needs to your Manager or Branch Head.',
        readOnly: false,
        teamWorkspace: true,
      );
    }
    if (tier == 'member' && readOnly) {
      return _roleWorkspaceOverview(
        title: 'Read-only workspace',
        subtitle: 'Review only the datasets and reports explicitly shared with your account.',
        notice: 'This workspace is read-only. Upload, replacement, editing, assignment and invitation controls are unavailable.',
        readOnly: true,
        teamWorkspace: false,
      );
    }
    if (tier == 'member') {
      return _roleWorkspaceOverview(
        title: 'Analytical workspace',
        subtitle: _professionalWorkspaceSubtitle(),
        notice: 'Your professional designation does not grant management authority. Dataset access and analytical actions remain controlled by backend permissions and resource grants.',
        readOnly: false,
        teamWorkspace: false,
      );
    }
    final summary = overview['summary'] is Map
        ? Map<String, dynamic>.from(overview['summary'] as Map)
        : <String, dynamic>{};
    final peopleCount = _uniquePeople(people).length;
    final locationCount = _overviewCount(summary['location_count'], locations.length);
    final sectionCount = _overviewCount(summary['section_count'], sections.length);
    final activeCount = assignments
        .where((item) => (item['status']?.toString() ?? '').toLowerCase() == 'active')
        .length;
    final pendingCount = invitations
        .where((item) => (item['status']?.toString() ?? '').toLowerCase() == 'pending')
        .length;
    final branch = locations.cast<Map<String, dynamic>?>().firstWhere(
      (item) => item?['location_id']?.toString() == selectedLocation,
      orElse: () => locations.isEmpty ? null : locations.first,
    );
    final organizationInfo = overview['organization'] is Map
        ? Map<String, dynamic>.from(overview['organization'] as Map)
        : <String, dynamic>{};
    final organizationName = organizationInfo['name']?.toString().trim().isNotEmpty == true
        ? organizationInfo['name'].toString()
        : 'Your organization';
    final branchName = _isOrganizationOwner
        ? organizationName
        : branch?['name']?.toString().trim().isNotEmpty == true
            ? branch!['name'].toString()
            : _uiScopeLabel();
    final actor = overview['actor'];
    // A greeting should address the person, never fall back to their role or
    // email address when a profile name is unavailable.
    final rawActorName = actor is Map
        ? (actor['full_name'] ?? actor['name'] ?? '').toString().trim()
        : '';
    final actorName = rawActorName.isEmpty ? 'there' : rawActorName;
    final latest = audit.take(5).toList();

    Widget panel(String title, IconData icon, Widget child, {Widget? action}) =>
        ManagementDashboardCard(
          radius: 12,
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Icon(icon, color: const Color(0xFFA995FF), size: 21),
                const SizedBox(width: 9),
                Expanded(child: Text(title, style: const TextStyle(
                  color: Color(0xFFF3F5FA), fontSize: 14, fontWeight: FontWeight.w700,
                ))),
                ?action,
              ]),
              const SizedBox(height: 13),
              child,
            ],
          ),
        );

    Widget metric(String label, String value, String detail, IconData icon, Color accent) =>
        ManagementDashboardCard(
          constraints: const BoxConstraints(minHeight: 116),
          padding: const EdgeInsets.all(15),
          radius: 11, accent: accent,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 43, height: 43,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: .15),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: accent.withValues(alpha: .35)),
              ),
              child: Icon(icon, color: accent, size: 23),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFFA6B0C3), fontSize: 11)),
                const SizedBox(height: 8),
                Text(value, style: const TextStyle(
                  color: Colors.white, fontSize: 24, height: 1, fontWeight: FontWeight.w800,
                )),
                const SizedBox(height: 8),
                Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: accent, fontSize: 10, fontWeight: FontWeight.w600)),
              ],
            )),
          ]),
        );

    final teamRows = _uniquePeople(people).take(5).map((person) {
      final name = person['full_name']?.toString().trim().isNotEmpty == true
          ? person['full_name'].toString()
          : (person['email']?.toString() ?? 'Profile incomplete');
      final role = _roleLabel(person['role_id']?.toString() ?? '');
      final status = person['status']?.toString() ?? 'Unknown';
      final active = status.toLowerCase() == 'active';
      final initials = name.split(RegExp(r'\s+')).take(2)
          .map((part) => part.isEmpty ? '' : part[0]).join().toUpperCase();
      return ManagementDashboardCard(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 7),
        radius: 8,
        child: Row(children: [
          Container(
            width: 30, height: 30, alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(colors: [Color(0xFFA995FF), Color(0xFF66DFE8)]),
            ),
            child: Text(initials.isEmpty ? '?' : initials,
              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 9),
          Expanded(flex: 4, child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xFFF3F5FA), fontSize: 11))),
          Expanded(flex: 3, child: Text(role, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xFFA6B0C3), fontSize: 10))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: (active ? const Color(0xFF78DEAF) : const Color(0xFFFFBE55)).withValues(alpha: .12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(status, style: TextStyle(
              color: active ? const Color(0xFF78DEAF) : const Color(0xFFFFC96B),
              fontSize: 9, fontWeight: FontWeight.w700,
            )),
          ),
        ]),
      );
    }).toList();

    final teamPanel = panel(
      'Team Overview',
      Icons.groups_2_outlined,
      people.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No team members are available in your authorized scope.',
                style: TextStyle(color: Color(0xFFA6B0C3), fontSize: 11)),
            )
          : Column(children: [
              ManagementDashboardCard(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                radius: 7,
                child: const Row(children: [
                  Expanded(flex: 4, child: Text('NAME', style: TextStyle(color: Color(0xFFA6B0C3), fontSize: 9, fontWeight: FontWeight.w700))),
                  Expanded(flex: 3, child: Text('ROLE', style: TextStyle(color: Color(0xFFA6B0C3), fontSize: 9, fontWeight: FontWeight.w700))),
                  Text('STATUS', style: TextStyle(color: Color(0xFFA6B0C3), fontSize: 9, fontWeight: FontWeight.w700)),
                ]),
              ),
              ...teamRows,
              const SizedBox(height: 7),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Showing ${teamRows.length} of $peopleCount team members',
                  style: const TextStyle(color: Color(0xFFA6B0C3), fontSize: 10)),
              ),
            ]),
      action: TextButton(
        onPressed: _sectionAllowed(ManagementSection.people)
            ? () => setState(() => section = ManagementSection.people)
            : null,
        child: const Text('View all →', style: TextStyle(color: Color(0xFFA995FF), fontSize: 11)),
      ).withManagementGlass(radius: 24),
    );

    final branchPanel = panel(
      _isOrganizationOwner ? 'Organization Overview' : 'Branch Info',
      _isOrganizationOwner ? Icons.corporate_fare_outlined : Icons.apartment_rounded,
      Column(children: [
        if (_isOrganizationOwner) ...[
          _overviewDetailLine('Organization', organizationName),
          _overviewDetailLine('Organization Status', organizationInfo['status']?.toString() ?? 'Unknown'),
          _overviewDetailLine('Branches', locationCount.toString()),
          _overviewDetailLine('Total Workforce', peopleCount.toString()),
          _overviewDetailLine('Branch Heads', _overviewCount(summary['branch_head_count'], 0).toString()),
          _overviewDetailLine('Managers', _overviewCount(summary['manager_count'], 0).toString()),
        ] else ...[
          _overviewDetailLine('Branch Name', branchName),
          _overviewDetailLine('Sections', sectionCount.toString()),
          _overviewDetailLine('Team Members', peopleCount.toString()),
          _overviewDetailLine('Active Access', activeCount.toString()),
          _overviewDetailLine('Pending Invitations', pendingCount.toString()),
        ],
        const SizedBox(height: 8),
        _overviewAction(
          _isOrganizationOwner ? 'Manage Organization Structure' : 'Manage Branch Structure',
          Icons.settings_outlined,
          _figmaSectionTap(ManagementSection.organization),
        ),
      ]),
    );

    final quickActions = panel(
      'Quick Actions',
      Icons.bolt_rounded,
      Column(spacing: 8, children: [
        if (_canUi('invitation.create') || _canUi('people.invite') || _canUi('invitation.manage'))
          _overviewAction('Invite Team Member', Icons.person_add_alt_1_rounded, _inviteEmployee),
        if (_sectionAllowed(ManagementSection.people))
          _overviewAction('Manage People', Icons.groups_outlined,
            () => setState(() => section = ManagementSection.people)),
        if (_sectionAllowed(ManagementSection.dataAccess))
          _overviewAction('Manage Permissions', Icons.shield_outlined,
            () {
              if (!_sectionAllowed(ManagementSection.dataAccess)) return;
              RefreshNavigation.write('dataset_panel', 'access');
              setState(() => section = ManagementSection.dataAccess);
            }),
        if (_sectionAllowed(ManagementSection.audit))
          _overviewAction('Review Audit Activity', Icons.query_stats_rounded,
            () => setState(() => section = ManagementSection.audit)),
      ]),
    );

    final activityPanel = panel(
      'Recent Activity',
      Icons.schedule_rounded,
      latest.isEmpty
          ? const Text('Recent management activity will appear here when available.',
              style: TextStyle(color: Color(0xFFA6B0C3), fontSize: 11))
          : Column(children: latest.map(_overviewActivityItem).toList()),
      action: TextButton(
        onPressed: _sectionAllowed(ManagementSection.audit)
            ? () => setState(() => section = ManagementSection.audit)
            : null,
        child: const Text('View all →', style: TextStyle(color: Color(0xFFA995FF), fontSize: 11)),
      ).withManagementGlass(radius: 24),
    );

    final hierarchyPanel = panel(
      _isOrganizationOwner ? 'Organization Structure' : 'Branch Structure',
      Icons.account_tree_outlined,
      Column(children: [
        if (_isOrganizationOwner) ...[
          _overviewStructureStep('Organization Owner', 'Organization-wide oversight', Icons.workspace_premium_outlined),
          _overviewStructureConnector(),
          _overviewStructureStep('Branches', '$locationCount active locations', Icons.hub_outlined),
          _overviewStructureConnector(),
          _overviewStructureStep('Workforce', '$peopleCount people across the organization', Icons.groups_outlined),
        ] else ...[
          _overviewStructureStep('Assigned Branch', branchName, Icons.hub_outlined),
          _overviewStructureConnector(),
          _overviewStructureStep('Sections', '$sectionCount sections in this branch', Icons.account_tree_outlined),
          _overviewStructureConnector(),
          _overviewStructureStep('Team Members', '$peopleCount people in your authorized scope', Icons.groups_outlined),
        ],
      ]),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, constraints) {
          final compact = constraints.maxWidth < 720;
          final welcome = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Welcome back, $actorName!',
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: compact ? 23 : 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.5,
                )),
              const SizedBox(height: 5),
              Text(_isOrganizationOwner
                  ? "Here's what's happening across your organization."
                  : "Here's what's happening in your assigned branch.",
                style: const TextStyle(color: Color(0xFFA6B0C3), fontSize: 13)),
            ],
          );
          final filters = Wrap(
            spacing: 8, runSpacing: 8,
            children: [
              if (_isOrganizationOwner && locations.isNotEmpty)
                SizedBox(
                  width: compact ? constraints.maxWidth : 210,
                  child: DropdownButtonFormField<String>(
                    initialValue: locations.any((item) => item['location_id']?.toString() == selectedLocation)
                        ? selectedLocation
                        : locations.first['location_id']?.toString(),
                    isExpanded: true,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.hub_outlined, color: Color(0xFFA995FF), size: 18),
                      filled: true, fillColor: Colors.transparent,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: InputBorder.none,
                    ),
                    dropdownColor: const Color(0xFF151922),
                    style: const TextStyle(color: Color(0xFFF3F5FA), fontSize: 11),
                    items: locations.map((item) => DropdownMenuItem<String>(
                      value: item['location_id']?.toString(),
                      child: Text(item['name']?.toString() ?? 'Branch', overflow: TextOverflow.ellipsis),
                    )).toList(),
                    onChanged: (value) => setState(() => selectedLocation = value),
                  ).withManagementGlass(),
                ),
              OutlinedButton.icon(
                onPressed: loadAll,
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: const Text('Refresh'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFF3F5FA),
                  side: BorderSide.none,
                ),
              ).withManagementGlass(),
            ],
          );
          if (compact) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              welcome, const SizedBox(height: 14), filters,
            ]);
          }
          return Row(children: [
            Expanded(child: welcome), const SizedBox(width: 18), filters,
          ]);
        }),
        const SizedBox(height: 18),
        LayoutBuilder(builder: (context, constraints) {
          final gap = 12.0;
          final columns = constraints.maxWidth < 570 ? 2 : 4;
          final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
          return Wrap(spacing: gap, runSpacing: gap, children: [
            SizedBox(width: width, child: metric('Team Members', peopleCount.toString(), 'People in your scope', Icons.groups_rounded, const Color(0xFF66DFE8))),
            SizedBox(width: width, child: metric('Locations', locationCount.toString(), 'Configured branches', Icons.storage_rounded, const Color(0xFFA995FF))),
            SizedBox(width: width, child: metric('Sections', sectionCount.toString(), 'Operational groups', Icons.article_outlined, const Color(0xFF78DEAF))),
            SizedBox(width: width, child: metric('Active Access', activeCount.toString(), 'Authorized assignments', Icons.verified_user_outlined, const Color(0xFF78DEAF))),
          ]);
        }),
        const SizedBox(height: 14),
        LayoutBuilder(builder: (context, constraints) {
          if (constraints.maxWidth >= 1080) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 7, child: teamPanel),
              const SizedBox(width: 14),
              Expanded(flex: 3, child: branchPanel),
            ]);
          }
          if (constraints.maxWidth >= 720) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: teamPanel), const SizedBox(width: 12), Expanded(child: branchPanel),
            ]);
          }
          return Column(children: [teamPanel, const SizedBox(height: 12), branchPanel]);
        }),
        const SizedBox(height: 14),
        LayoutBuilder(builder: (context, constraints) {
          if (constraints.maxWidth >= 1080) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 5, child: activityPanel),
              const SizedBox(width: 14),
              Expanded(flex: 4, child: hierarchyPanel),
              const SizedBox(width: 14),
              Expanded(flex: 4, child: quickActions),
            ]);
          }
          if (constraints.maxWidth >= 720) {
            return Column(children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: activityPanel), const SizedBox(width: 12), Expanded(child: hierarchyPanel),
              ]),
              const SizedBox(height: 12), quickActions,
            ]);
          }
          return Column(children: [
            activityPanel, const SizedBox(height: 12), quickActions, const SizedBox(height: 12), hierarchyPanel,
          ]);
        }),
        const SizedBox(height: 18),
        const Divider(color: Color(0xFF2B3344)),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 9),
          child: Row(children: [
            Text('InsightFlow', style: TextStyle(color: Color(0xFFA995FF), fontSize: 10, fontWeight: FontWeight.w700)),
            Expanded(child: Text('  —  Empowering data-driven decisions', style: TextStyle(color: Color(0xFFA6B0C3), fontSize: 10))),
            Icon(Icons.circle, color: Color(0xFF78DEAF), size: 8),
            SizedBox(width: 6),
            Text('Management data loaded', style: TextStyle(color: Color(0xFFA6B0C3), fontSize: 9)),
          ]),
        ),
      ],
    );
  }

  Widget _dashboardAction(String label, IconData icon, VoidCallback onPressed, {bool primary = false}) =>
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 17),
          label: Align(alignment: Alignment.centerLeft, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
          style: OutlinedButton.styleFrom(
            alignment: Alignment.centerLeft,
            foregroundColor: primary ? const Color(0xFF0B0D12) : const Color(0xFFF3F5FA),
            backgroundColor: primary ? const Color(0xDB78DEAF) : Colors.transparent,
            side: BorderSide.none,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ).withManagementGlass(radius: 8),
      );

  Widget _overviewDetailLine(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(children: [
      Expanded(child: Text(label, style: const TextStyle(color: _figmaMuted, fontSize: 11))),
      const SizedBox(width: 10),
      Flexible(child: Text(value.isEmpty ? '—' : value, textAlign: TextAlign.end, maxLines: 2, overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: _figmaText, fontSize: 11, fontWeight: FontWeight.w700))),
    ]),
  );

  Widget _overviewAction(String label, IconData icon, VoidCallback? onPressed) =>
      _glassRow(
        padding: EdgeInsets.zero,
        child: TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            foregroundColor: _figmaText,
            minimumSize: const Size.fromHeight(48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          child: Row(children: [
            Icon(icon, size: 16, color: onPressed == null ? _figmaMuted : _figmaViolet),
            const SizedBox(width: 9),
            Expanded(child: Text(label)),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right_rounded, size: 16, color: _figmaMuted),
          ]),
        ),
      );

  Widget _overviewStructureStep(String label, String detail, IconData icon) => _glassRow(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    child: Row(
      children: [
        Icon(icon, size: 16, color: _figmaViolet),
        const SizedBox(width: 9),
        Expanded(child: Text(label, style: const TextStyle(color: _figmaText, fontSize: 11, fontWeight: FontWeight.w700))),
        Flexible(child: Text(detail, textAlign: TextAlign.end, style: const TextStyle(color: _figmaMuted, fontSize: 10))),
      ],
    ),
  );

  Widget _overviewStructureConnector() => const Padding(
    padding: EdgeInsets.symmetric(vertical: 3),
    child: Center(child: Icon(Icons.arrow_downward_rounded, size: 13, color: _figmaMuted)),
  );

  Widget organizationView() {
    Widget leadershipRow(
      String label,
      IconData icon,
      Map<String, dynamic>? person, {
      required String emptyText,
    }) {
      final name = person?['full_name']?.toString().trim() ?? '';
      final employeeId = person?['employee_id']?.toString().trim() ?? '';
      final display = person == null
          ? emptyText
          : name.isEmpty
              ? (employeeId.isEmpty ? 'Profile incomplete' : employeeId)
              : employeeId.isEmpty ? name : '$name · $employeeId';
      return _glassRow(
        child: Row(
          children: [
            Icon(icon, size: 15, color: _figmaMuted),
            const SizedBox(width: 8),
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _figmaMuted,
                fontSize: 10,
                fontFamily: 'monospace',
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                display,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2B1F4A), Color(0xFF141F29), Color(0xFF151922)]),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF2B3344).withValues(alpha: .75)),
            boxShadow: const [BoxShadow(color: Color(0x10000000), blurRadius: 24, offset: Offset(0, 6))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _eyebrow('ORGANIZATION / STRUCTURE'),
            const SizedBox(height: 8),
            const Text('Organization structure', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.4)),
            const SizedBox(height: 6),
            const Text('Map branches, leadership, and operational sections from one clear workspace.', style: TextStyle(color: Color(0xFFA6B0C3), fontSize: 12, height: 1.45)),
            const SizedBox(height: 16),
            Align(alignment: Alignment.centerLeft, child: Wrap(spacing: 8, runSpacing: 8, children: [
              if (_canUi('organization.structure.manage')) _actionChip('CREATE LOCATION', Icons.add_location_alt_outlined, createLocation),
              if (_canUi('organization.structure.manage') || _canUi('organization.section.create')) _actionChip('CREATE SECTION', Icons.account_tree_outlined, createSection, accent: true),
              _actionChip('REFRESH', Icons.refresh_rounded, loadAll),
            ])),
          ]),
        ),
        const SizedBox(height: 13),
        LayoutBuilder(builder: (context, constraints) {
          final gap = 10.0, columns = constraints.maxWidth < 340 ? 1 : constraints.maxWidth < 680 ? 2 : 4;
          final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
          Widget stat(String label, int value, IconData icon, Color accent) => Container(
            width: width, padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(color: const Color(0xFF151922), borderRadius: BorderRadius.circular(12), border: Border.all(color: accent.withValues(alpha: .4))),
            child: Row(children: [
              Icon(icon, color: accent, size: 19), const SizedBox(width: 9),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(value.toString(), style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
                const SizedBox(height: 3), Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFA6B0C3), fontSize: 10)),
              ])),
            ]),
          );
          return Wrap(spacing: gap, runSpacing: gap, children: [
            stat('Branches / locations', locations.length, Icons.apartment_rounded, const Color(0xFF66DFE8)),
            stat('Operational sections', sections.length, Icons.account_tree_outlined, const Color(0xFFA995FF)),
            stat('Active assignments', assignments.where((a) => a['status'] == 'active').length, Icons.verified_user_outlined, const Color(0xFF78DEAF)),
            stat('Team members', _uniquePeople(people).length, Icons.groups_2_outlined, const Color(0xFF78DEAF)),
          ]);
        }),
        const SizedBox(height: 16),
        Row(children: [
          const Expanded(child: Text('Branches and teams', style: TextStyle(color: Color(0xFFF3F5FA), fontSize: 16, fontWeight: FontWeight.w800))),
          Text('${locations.length} locations', style: const TextStyle(color: Color(0xFFA6B0C3), fontSize: 10)),
        ]),
        const SizedBox(height: 9),
        // Keep the heading and actions in separate rows at every width.
        // In the desktop Row layout, the action Wrap can consume most of the
        // available width and leave the heading so narrow that Flutter wraps
        // "ORGANIZATION STRUCTURE" one character per line.
        const SizedBox(height: 2),
        if (locations.isEmpty)
          surface(
            const Padding(
              padding: EdgeInsets.all(28),
              child: Center(
                child: Text(
                  'No organizational structure is configured yet.',
                  style: TextStyle(color: _figmaMuted),
                ),
              ),
            ),
          ),
        ...locations.map((l) {
        final id = l['location_id'].toString();
        final secs =
            sections.where((s) => s['location_id'].toString() == id).toList();
        final asg = assignments
            .where(
              (a) =>
                  a['location_id'].toString() == id &&
                  a['status'] == 'active',
            )
            .toList();
        final managers =
            asg.where((a) => a['role_id'] == 'manager').toList();
        final branchHeads =
            asg.where((a) => a['role_id'] == 'branch_head').toList();
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: ManagementDashboardCard(
            padding: const EdgeInsets.all(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => setState(() {
                selectedLocation = id;
                selectedSection = null;
              }),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                  children: [
                    const Icon(
                      Icons.location_on_outlined,
                      size: 17,
                      color: _figmaViolet,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l['name'].toString(),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l['branch_identifier'].toString(),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _figmaMuted,
                              fontSize: 10,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (selectedLocation == id)
                      const Padding(
                        padding: EdgeInsets.only(left: 8),
                        child: Icon(
                          Icons.check_circle_outline,
                          size: 15,
                          color: _figmaViolet,
                        ),
                      ),
                    _statusDot(l['status']?.toString() ?? 'active'),
                    if (_canUi('location.update'))
                      IconButton(
                        tooltip: 'Edit branch name (primary identity is immutable)',
                        onPressed: () => editLocation(
                          Map<String, dynamic>.from(l),
                        ),
                        icon: const Icon(
                          Icons.edit_outlined,
                          size: 17,
                          color: _figmaViolet,
                        ),
                      ).withManagementGlass(radius: 24),
                  ],
                ),
                const SizedBox(height: 10),
                leadershipRow(
                  'BRANCH HEAD',
                  Icons.badge_outlined,
                  branchHeads.isEmpty ? null : branchHeads.first,
                  emptyText: 'No active Branch Head assignment',
                ),
                const SizedBox(height: 7),
                if (managers.isEmpty)
                  leadershipRow(
                    'MANAGER',
                    Icons.manage_accounts_outlined,
                    null,
                    emptyText: 'No active Managers assigned',
                  )
                else
                  ...managers.asMap().entries.map((entry) {
                    final managerIndex = entry.key;
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: managerIndex == managers.length - 1 ? 0 : 7,
                      ),
                      child: leadershipRow(
                        managers.length == 1
                            ? 'MANAGER'
                            : 'MANAGER ${managerIndex + 1}/${managers.length}',
                        Icons.manage_accounts_outlined,
                        entry.value,
                        emptyText: 'No active Managers assigned',
                      ),
                    );
                  }),
                if (secs.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _eyebrow('Sections'),
                  const SizedBox(height: 7),
                  ...secs.map((s) {
                    final members = asg
                        .where(
                          (a) =>
                              a['section_id']?.toString() ==
                                  s['section_id']?.toString() &&
                              a['role_id'] == 'team_lead',
                        )
                        .toList();
                    final sectionId = s['section_id']?.toString() ?? '';
                    final sectionSelected = selectedSection == sectionId;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: _glassRow(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setState(() {
                            selectedLocation = id;
                            selectedSection = sectionId;
                          }),
                          child: Row(
                            children: [
                            const Icon(
                              Icons.account_tree_outlined,
                              size: 14,
                              color: TechColors.statusBlue,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s['name'].toString(),
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${s['member_count'] ?? 0} members',
                                    style: const TextStyle(
                                      color: _figmaMuted,
                                      fontSize: 10,
                                      fontFamily: 'monospace',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (sectionSelected)
                              const Padding(
                                padding: EdgeInsets.only(left: 8),
                                child: Icon(
                                  Icons.check_circle_outline,
                                  size: 15,
                                  color: _figmaViolet,
                                ),
                              ),
                            if (members.isNotEmpty)
                              Text(
                                members.length.toString(),
                                style: const TextStyle(
                                  color: _figmaMuted,
                                  fontFamily: 'monospace',
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
          ),
        );
      }),
      ],
    );
  }
  // Directory totals count people. Preserve distinct sections for filtering
  // and assignment operations, even when one lead covers several sections.
  List<Map<String, dynamic>> _uniquePeople(Iterable<Map<String, dynamic>> rows) {
    final byId = <Object, Map<String, dynamic>>{};
    for (final row in rows) {
      final id = row['principal_id'] ?? row['employee_id'] ?? row;
      final current = byId[id];
      if (current == null ||
          (current['status'] != 'active' && row['status'] == 'active') ||
          (current['status'] == row['status'] && current['section_id'] == null && row['section_id'] != null)) {
        byId[id] = row;
      }
    }
    return byId.values.toList(growable: false);
  }

  Widget peopleView() {
    final query = search.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final roleOptions = people.map((p) => p['role_id']?.toString() ?? '').where((v) => v.isNotEmpty).toSet().toList()..sort();
    final locationOptions = List<Map<String, dynamic>>.from(locations)..sort((a,b) => (a['name']?.toString() ?? '').compareTo(b['name']?.toString() ?? ''));
    final sectionOptions = sections.where((item) => selectedLocation == null || item['location_id']?.toString() == selectedLocation).toList()..sort((a,b) => (a['name']?.toString() ?? '').compareTo(b['name']?.toString() ?? ''));
    final activeCount = _uniquePeople(people).where((p) => (p['status']?.toString().toLowerCase() ?? '') == 'active').length;
    final assignedCount = _uniquePeople(people).where((p) {
      final l = p['location_name']?.toString().trim() ?? '', sec = p['section_name']?.toString().trim() ?? '';
      return l.isNotEmpty && l.toLowerCase() != 'unassigned' && sec.isNotEmpty && sec.toLowerCase() != 'unassigned';
    }).length;
    final pendingCount = invitations.where((item) {
      final status = item['status']?.toString().trim().toLowerCase() ?? '';
      final expiry = DateTime.tryParse(item['expires_at']?.toString() ?? '');
      return status == 'invited' && (expiry == null || !expiry.isBefore(DateTime.now()));
    }).length;
    final filtered = _uniquePeople(people.where((p) {
      final fields = [p['full_name'],p['email'],p['employee_id'],p['role_id'],p['location_name'],p['section_name'],p['status']].whereType<Object>().map((v) => v.toString().toLowerCase().trim());
      if (query.isNotEmpty && !fields.any((v) => v.contains(query))) return false;
      if (selectedLocation != null && p['location_id']?.toString() != selectedLocation) return false;
      if (selectedSection != null && p['section_id']?.toString() != selectedSection) return false;
      if (selectedRole != null && p['role_id']?.toString() != selectedRole) return false;
      return true;
    }));
    final hasFilters = search.trim().isNotEmpty || selectedLocation != null || selectedSection != null || selectedRole != null;

    Widget metric(String label, int value, IconData icon, Color accent) => Container(
      constraints: const BoxConstraints(minHeight: 88), padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(gradient: LinearGradient(colors: [accent.withValues(alpha: .14), const Color(0xFF151922)]), borderRadius: BorderRadius.circular(12), border: Border.all(color: accent.withValues(alpha: .48))),
      child: Row(children: [
        Container(width: 38,height:38,alignment:Alignment.center,decoration:BoxDecoration(color:accent.withValues(alpha:.14),borderRadius:BorderRadius.circular(11)),child:Icon(icon,color:accent,size:20)),
        const SizedBox(width:10),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[
          Text(value.toString(),style:const TextStyle(color:Colors.white,fontSize:22,fontWeight:FontWeight.w800)),
          const SizedBox(height:4),Text(label,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Color(0xFFA6B0C3),fontSize:10,fontWeight:FontWeight.w600)),
        ])),
      ]),
    );

    Widget personCard(Map<String,dynamic> p) {
      final name=p['full_name']?.toString().trim()??'', email=p['email']?.toString().trim()??'', employeeId=p['employee_id']?.toString().trim()??'';
      final roleId=p['role_id']?.toString()??'', role=_roleLabel(roleId.isEmpty?'—':roleId);
      final location=p['location_name']?.toString().trim()??'', sectionName=p['section_name']?.toString().trim()??'', status=p['status']?.toString().trim()??'Unknown';
      final assignmentId=p['assignment_id']?.toString()??'';
      final target=assignments.where((a)=>assignmentId.isNotEmpty&&a['assignment_id']?.toString()==assignmentId).firstOrNull ??
        assignments.where((a)=>employeeId.isNotEmpty&&a['employee_id']?.toString()==employeeId).firstOrNull ?? (assignmentId.isNotEmpty?p:null);
      final displayName=name.isEmpty?'Profile incomplete':name;
      final initials=displayName.split(RegExp(r'\s+')).where((v)=>v.isNotEmpty).take(2).map((v)=>v[0]).join().toUpperCase();
      final active=status.toLowerCase()=='active';
      return ManagementDashboardCard(
        padding:const EdgeInsets.all(14),
        radius: 14,
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Container(width:44,height:44,alignment:Alignment.center,decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFFA995FF),Color(0xFF66DFE8)]),borderRadius:BorderRadius.circular(13)),child:Text(initials.isEmpty?'?':initials,style:const TextStyle(color:Colors.white,fontSize:13,fontWeight:FontWeight.w800))),
            const SizedBox(width:11),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(displayName,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Color(0xFFF3F5FA),fontSize:14,fontWeight:FontWeight.w700)),
              const SizedBox(height:4),Text(email.isEmpty ? (p['email_verified'] == true ? 'Email verified' : 'Email not verified') : email,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Color(0xFFA6B0C3),fontSize:11)),
              if(employeeId.isNotEmpty)...[const SizedBox(height:4),Text(employeeId,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Color(0xFFA6B0C3),fontSize:10,fontFamily:'monospace'))],
            ])),const SizedBox(width:8),_statusDot(status),
          ]),
          const SizedBox(height:12),Wrap(spacing:7,runSpacing:7,children:[_verificationBadge(role,true),_verificationBadge(status,active)]),
          const SizedBox(height:11),
          Container(padding:const EdgeInsets.all(10),decoration:BoxDecoration(color:const Color(0xFF151922),borderRadius:BorderRadius.circular(10)),child:Column(children:[
            Row(children:[const Icon(Icons.location_on_outlined,size:15,color:Color(0xFF66DFE8)),const SizedBox(width:7),Expanded(child:Text(location.isEmpty?'Unassigned location':location,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Color(0xFFA6B0C3),fontSize:11)))]),
            const SizedBox(height:7),Row(children:[const Icon(Icons.account_tree_outlined,size:15,color:Color(0xFF66DFE8)),const SizedBox(width:7),Expanded(child:Text(sectionName.isEmpty?'Unassigned section':sectionName,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Color(0xFFA6B0C3),fontSize:11)))]),
          ])),
          if(target!=null)...[const SizedBox(height:7),Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:()=>_showAssignmentProfile(target),icon:const Icon(Icons.open_in_new_rounded,size:15),label:const Text('View profile')).withManagementGlass(radius: 24))],
        ]),
      );
    }

    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      LayoutBuilder(builder:(context,c){
        final compact=c.maxWidth<640;
        final heading=Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          _eyebrow('PEOPLE DIRECTORY'),const SizedBox(height:7),
          const Text('People',style:TextStyle(color:Color(0xFFF3F5FA),fontSize:25,fontWeight:FontWeight.w800,letterSpacing:-.4)),
          const SizedBox(height:5),const Text('A clear view of your team, roles, and branch assignments.',style:TextStyle(color:Color(0xFFA6B0C3),fontSize:12,height:1.45)),
        ]);
        final actions=Wrap(spacing:8,runSpacing:8,children:[
          OutlinedButton.icon(onPressed:loadAll,icon:const Icon(Icons.refresh_rounded,size:16),label:const Text('Refresh'),style:OutlinedButton.styleFrom(foregroundColor:const Color(0xFFF3F5FA),side: BorderSide.none)).withManagementGlass(),
          if(_canUi('invitation.manage')||_canUi('invitation.create')||_canUi('people.invite'))
            FilledButton.icon(onPressed:_inviteEmployee,icon:const Icon(Icons.person_add_alt_1_rounded,size:17),label:const Text('Invite member'),style:FilledButton.styleFrom(backgroundColor:const Color(0xDB66DFE8),foregroundColor:const Color(0xFF0B0D12))).withManagementGlass(radius: 24),
        ]);
        if(compact)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[heading,const SizedBox(height:14),Align(alignment:Alignment.centerLeft,child:actions)]);
        return Row(crossAxisAlignment:CrossAxisAlignment.end,children:[Expanded(child:heading),const SizedBox(width:16),Flexible(child:actions)]);
      }),
      const SizedBox(height:17),
      LayoutBuilder(builder:(context,c){
        final columns=c.maxWidth<340?1:c.maxWidth<680?2:4,gap=10.0,width=(c.maxWidth-gap*(columns-1))/columns;
        return Wrap(spacing:gap,runSpacing:gap,children:[
          SizedBox(width:width,child:metric('Total people',_uniquePeople(people).length,Icons.groups_2_outlined,const Color(0xFF66DFE8))),
          SizedBox(width:width,child:metric('Active members',activeCount,Icons.verified_user_outlined,const Color(0xFF78DEAF))),
          SizedBox(width:width,child:metric('Assigned',assignedCount,Icons.account_tree_outlined,const Color(0xFFA995FF))),
          SizedBox(width:width,child:metric('Pending invitations',pendingCount,Icons.mark_email_unread_outlined,const Color(0xFF78DEAF))),
        ]);
      }),
      const SizedBox(height:15),
      Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:const Color(0xFF151922),borderRadius:BorderRadius.circular(14),border:Border.all(color:const Color(0xFF2B3344).withValues(alpha:.9))),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        TextField(controller: _peopleQuery, onChanged: (value) => setState(() => _navbarQuery.text = value),style:const TextStyle(color:Color(0xFFF3F5FA),fontSize:13),decoration:InputDecoration(hintText:'Search name, email, employee ID, or role',hintStyle:const TextStyle(color:Color(0xFFA6B0C3),fontSize:12),prefixIcon:const Icon(Icons.search_rounded,size:19,color:Color(0xFF66DFE8)),suffixIcon:search.isEmpty?null:IconButton(tooltip:'Clear search',onPressed:()=>setState(() { _peopleQuery.clear(); _navbarQuery.clear(); }),icon:const Icon(Icons.close_rounded,size:18)),filled:true,fillColor: Colors.transparent,isDense:true,border:InputBorder.none)).withManagementGlass(radius: managementSearchRadius),
        const SizedBox(height:11),
        LayoutBuilder(builder:(context,c){
          final narrow=c.maxWidth<680;
          final filters=<Widget>[
            if (_isOrganizationOwner)
              DropdownButtonFormField<String?>(key:ValueKey('people-location-$selectedLocation'),initialValue:selectedLocation,isExpanded:true,decoration: _glassInput('Branch / location').copyWith(isDense:true),dropdownColor:const Color(0xFF151922),items:[const DropdownMenuItem<String?>(value:null,child:Text('All locations')),...locationOptions.map((v)=>DropdownMenuItem<String?>(value:v['location_id']?.toString(),child:Text(v['name']?.toString()??'Unnamed location',overflow:TextOverflow.ellipsis)))],onChanged:(v) => setState(() { selectedLocation = v; if (selectedSection != null && !sections.any((item) => item['section_id']?.toString() == selectedSection && (v == null || item['location_id']?.toString() == v))) { selectedSection = null; } })).withManagementGlass(),
            DropdownButtonFormField<String?>(key:ValueKey('people-section-$selectedSection'),initialValue:selectedSection,isExpanded:true,decoration: _glassInput('Section').copyWith(isDense:true),dropdownColor:const Color(0xFF151922),items:[const DropdownMenuItem<String?>(value:null,child:Text('All sections')),...sectionOptions.map((v)=>DropdownMenuItem<String?>(value:v['section_id']?.toString(),child:Text(v['name']?.toString()??'Unnamed section',overflow:TextOverflow.ellipsis)))],onChanged:(v)=>setState(()=>selectedSection=v)).withManagementGlass(),
            DropdownButtonFormField<String?>(key:ValueKey('people-role-$selectedRole'),initialValue:selectedRole,isExpanded:true,decoration: _glassInput('Role').copyWith(isDense:true),dropdownColor:const Color(0xFF151922),items:[const DropdownMenuItem<String?>(value:null,child:Text('All roles')),...roleOptions.map((v)=>DropdownMenuItem<String?>(value:v,child:Text(_roleLabel(v),overflow:TextOverflow.ellipsis)))],onChanged:(v)=>setState(()=>selectedRole=v)).withManagementGlass(),
          ];
          if(narrow)return Column(children:[for(var i=0;i<filters.length;i++)... [filters[i],if(i+1<filters.length)const SizedBox(height:9)]]);
          return Row(children:[for(var i=0;i<filters.length;i++)...[Expanded(child:filters[i]),if(i+1<filters.length)const SizedBox(width:10)]]);
        }),
        if(hasFilters)Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed: () => setState(() { _peopleQuery.clear(); _navbarQuery.clear(); selectedLocation = null; selectedSection = null; selectedRole = null; }),icon:const Icon(Icons.filter_alt_off_rounded,size:16),label:const Text('Clear search and filters')).withManagementGlass(radius: 24)),
      ])),
      const SizedBox(height:14),Row(children:[const Expanded(child:Text('Team members',style:TextStyle(color:Color(0xFFF3F5FA),fontSize:15,fontWeight:FontWeight.w700))),Text('${filtered.length} shown',style:const TextStyle(color:Color(0xFFA6B0C3),fontSize:11))]),const SizedBox(height:10),
      if(people.isEmpty)surface(const Padding(padding:EdgeInsets.symmetric(vertical:32,horizontal:16),child:Column(children:[Icon(Icons.groups_outlined,size:32,color:Color(0xFF66DFE8)),SizedBox(height:11),Text('No people yet',style:TextStyle(color:Color(0xFFF3F5FA),fontWeight:FontWeight.w700)),SizedBox(height:6),Text('Invited team members will appear here after they join your workspace.',textAlign:TextAlign.center,style:TextStyle(color:Color(0xFFA6B0C3),fontSize:12,height:1.5))])))
      else if(filtered.isEmpty)surface(Padding(padding:const EdgeInsets.all(28),child:Column(children:[const Icon(Icons.search_off_rounded,size:29,color:Color(0xFF66DFE8)),const SizedBox(height:10),Text(query.isNotEmpty?'No people match your search':'No people match these filters',style:const TextStyle(color:Color(0xFFF3F5FA),fontWeight:FontWeight.w700)),const SizedBox(height:6),const Text('Try a different search or update your branch, section, and role filters.',textAlign:TextAlign.center,style:TextStyle(color:Color(0xFFA6B0C3),fontSize:12),),TextButton.icon(onPressed: () => setState(() { _peopleQuery.clear(); _navbarQuery.clear(); selectedLocation = null; selectedSection = null; selectedRole = null; }),icon:const Icon(Icons.filter_alt_off_rounded,size:16),label:const Text('Clear search and filters')).withManagementGlass(radius: 24)])))
      else LayoutBuilder(builder:(context,c){
        final columns=c.maxWidth<900?1:2;
        if(columns==1)return Column(children:filtered.map((p)=>Padding(padding:const EdgeInsets.only(bottom:9),child:personCard(p))).toList());
        final width=(c.maxWidth-12)/2;
        return Wrap(spacing:12,runSpacing:12,children:filtered.map((p)=>SizedBox(width:width,child:personCard(p))).toList());
      }),
    ]);
  }

  String _auditActionLabel(String raw) {
    const labels = <String, String>{'management.location.created':'Location created','management.section.created':'Section created','management.manager.assigned':'Manager assigned','management.manager.changed':'Manager changed','management.team_lead.assigned':'Team Lead assigned','management.assignment.changed':'Assignment changed'};
    return labels[raw] ?? raw.replaceAll(RegExp(r'[._-]+'), ' ').split(RegExp(r'\s+')).where((part)=>part.isNotEmpty).map((part)=>part[0].toUpperCase()+part.substring(1)).join(' ');
  }
  String _auditActor(Map<String,dynamic> event) {
    final id=event['actor_principal_id']?.toString().trim()??'';
    for(final person in people){if((person['principal_id']?.toString().trim()??'')==id){final name=person['full_name']?.toString().trim()??'';final emp=person['employee_id']?.toString().trim()??'';if(name.isNotEmpty)return name;if(emp.isNotEmpty)return emp;}}
    return id.isEmpty?'Organization activity':'Organization member';
  }
  String _auditContext(Map<String,dynamic> event) {
    final metadata=event['metadata'];if(metadata is! Map)return '';
    final parts=<String>[];
    for(final key in ['employee_id','branch_identifier']){final v=metadata[key]?.toString().trim()??'';if(v.isNotEmpty)parts.add(v);}
    for(final key in ['location_id','section_id','assignment_id','principal_id']){
      final v=metadata[key]?.toString().trim()??'';if(v.isEmpty)continue;
      final collection=key=='location_id'?locations:key=='section_id'?sections:key=='assignment_id'?assignments:people;
      final idKey=key=='location_id'?'location_id':key=='section_id'?'section_id':key=='assignment_id'?'assignment_id':'principal_id';
      Map<String,dynamic>? match;for(final item in collection){if(item[idKey]?.toString()==v){match=item;break;}}
      final label=match==null?'':(match['name']??match['full_name']??match['employee_id'])?.toString()??'';
      parts.add(label.isNotEmpty?label:key.replaceAll('_id','').replaceAll('_',' '));
    }
    return parts.toSet().join(' · ');
  }
  String _auditTimestamp(dynamic value){final raw=value?.toString().trim()??'';if(raw.isEmpty)return 'Time unavailable';final formatted=_formatEmployeeTimestamp(raw);return formatted=='—'?raw:formatted.replaceFirst('\n',' · ');}
  String _auditCategory(Map<String,dynamic> event){
    final a=event['action']?.toString().toLowerCase()??'';
    if(a.contains('location')||a.contains('section'))return 'Organization';
    if(a.contains('member')||a.contains('assignment')||a.contains('manager')||a.contains('team_lead'))return 'People';
    if(a.contains('access')||a.contains('permission'))return 'Access';
    if(a.contains('invitation'))return 'Invitations';if(a.contains('dataset'))return 'Data';return 'Other';
  }
  Widget auditView(){
    final categories=audit.map(_auditCategory).toSet().toList()..sort();final query=auditSearch.trim().toLowerCase();
    final filtered=audit.where((e){if(auditCategory!=null&&_auditCategory(e)!=auditCategory)return false;if(query.isEmpty)return true;return [_auditActionLabel(e['action']?.toString()??'Activity'),_auditActor(e),_auditContext(e),e['outcome']?.toString()??'',e['action']?.toString()??''].join(' ').toLowerCase().contains(query);}).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2B1F4A), Color(0xFF151922)]),
        borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFF2B3344)),
      ), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(width: 44, height: 44, alignment: Alignment.center, decoration: BoxDecoration(color: const Color(0xFF1C2230), borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.history_rounded, color: Color(0xFF66DFE8), size: 23)),
        const SizedBox(width: 13), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _eyebrow('GOVERNANCE / TRACEABILITY'),
          const SizedBox(height: 7),
          const Text('Audit Activity', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.4)),
          const SizedBox(height: 5),
          const Text('Review who changed what, when it happened, and the outcome of each management action.', style: TextStyle(color: Color(0xFFA6B0C3), fontSize: 12, height: 1.45)),
        ])),
        IconButton(tooltip: 'Refresh activity', onPressed: loadAll, icon: const Icon(Icons.refresh_rounded, color: Color(0xFFF3F5FA))).withManagementGlass(radius: 24),
      ])),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (context, constraints) {
        final gap = 10.0, columns = constraints.maxWidth < 520 ? 1 : 3;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        Widget stat(String label, int value, IconData icon, Color accent) => Container(
          width: width, padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(color: const Color(0xFF151922), borderRadius: BorderRadius.circular(12), border: Border.all(color: accent.withValues(alpha: .4))),
          child: Row(children: [Icon(icon, color: accent, size: 19), const SizedBox(width: 9), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value.toString(), style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
            const SizedBox(height: 3), Text(label, style: const TextStyle(color: Color(0xFFA6B0C3), fontSize: 10)),
          ]))]),
        );
        final successful = audit.where((e) => ['success', 'succeeded'].contains(e['outcome']?.toString().toLowerCase())).length;
        final peopleEvents = audit.where((e) => _auditCategory(e) == 'People').length;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          stat('Recorded activities', audit.length, Icons.receipt_long_outlined, const Color(0xFF66DFE8)),
          stat('People & role events', peopleEvents, Icons.groups_outlined, const Color(0xFFA995FF)),
          stat('Successful outcomes', successful, Icons.verified_outlined, const Color(0xFF78DEAF)),
        ]);
      }),
      const SizedBox(height: 14),
      LayoutBuilder(builder:(context,c){final search=TextField(key:const ValueKey('audit-search'),onChanged:(v)=>setState(()=>auditSearch=v),decoration: _glassInput('Search activity', radius: managementSearchRadius).copyWith(prefixIcon:const Icon(Icons.search_rounded,color:_figmaMuted),suffixIcon:auditSearch.isEmpty?null:IconButton(tooltip:'Clear search',onPressed:()=>setState(()=>auditSearch=''),icon:const Icon(Icons.close_rounded)))).withManagementGlass(radius: managementSearchRadius);final filter=DropdownButtonFormField<String?>(key:ValueKey('audit-category-$auditCategory'),initialValue:auditCategory,isExpanded:true,decoration: _glassInput('Activity area'),items:[const DropdownMenuItem<String?>(value:null,child:Text('All activity')),...categories.map((v)=>DropdownMenuItem<String?>(value:v,child:Text(v)))],onChanged:(v)=>setState(()=>auditCategory=v)).withManagementGlass();return c.maxWidth<560?Column(children:[search,const SizedBox(height:10),filter]):Row(children:[Expanded(flex:3,child:search),const SizedBox(width:10),Expanded(flex:2,child:filter)]);}),
      if(auditSearch.isNotEmpty||auditCategory!=null)Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:()=>setState(() { auditSearch = ''; auditCategory = null; }),icon:const Icon(Icons.filter_alt_off_rounded,size:16),label:const Text('Clear search and filters')).withManagementGlass(radius: 24)),
      const SizedBox(height:8),
      if(audit.isEmpty)surface(const Padding(padding:EdgeInsets.symmetric(vertical:22,horizontal:12),child:Column(children:[Icon(Icons.history_toggle_off_rounded,color:_figmaMuted,size:30),SizedBox(height:10),Text('No activity to show yet',style:TextStyle(color:_figmaText,fontWeight:FontWeight.w700)),SizedBox(height:5),Text('Important organization activity will appear here when available.',textAlign:TextAlign.center,style:TextStyle(color:_figmaMuted,fontSize:12))])))
      else if(filtered.isEmpty)surface(Padding(padding:const EdgeInsets.all(22),child:Column(children:[const Text('No activity matches your search or filters.',textAlign:TextAlign.center,style:TextStyle(color:_figmaMuted)),TextButton(onPressed:()=>setState(() { auditSearch = ''; auditCategory = null; }),child:const Text('Clear search and filters')).withManagementGlass(radius: 24)])))
      else Column(children:filtered.map((e){final action=e['action']?.toString()??'Activity';final outcome=e['outcome']?.toString().trim()??'';final contextLabel=_auditContext(e);return Padding(padding:const EdgeInsets.only(bottom:9),child:Material(color:Colors.transparent,child:InkWell(borderRadius:BorderRadius.circular(15),onTap:()=>_showAuditDetails(e),child:_glassRow(padding:const EdgeInsets.all(14),child:LayoutBuilder(builder:(context,c){final primary=Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(_auditActionLabel(action),style:const TextStyle(color:_figmaText,fontSize:14,fontWeight:FontWeight.w700)),const SizedBox(height:6),Text('By ${_auditActor(e)}',style:const TextStyle(color:_figmaMuted,fontSize:12)),if(contextLabel.isNotEmpty)...[const SizedBox(height:4),Text(contextLabel,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_figmaMuted,fontSize:11))]]);final time=Text(_auditTimestamp(e['created_at']),style:const TextStyle(color:_figmaMuted,fontSize:11));final result=Text(outcome.isEmpty?'Result unavailable':_auditActionLabel(outcome),style:TextStyle(color:outcome.toLowerCase()=='succeeded'?TechColors.statusGreen:_figmaMuted,fontSize:11,fontWeight:FontWeight.w600));return c.maxWidth<480?Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[primary,const SizedBox(height:9),time,const SizedBox(height:4),result,const SizedBox(height:5),const Align(alignment:Alignment.centerRight,child:Icon(Icons.chevron_right_rounded,color:_figmaMuted))]):Row(children:[Expanded(child:primary),const SizedBox(width:14),SizedBox(width:145,child:Column(crossAxisAlignment:CrossAxisAlignment.end,children:[time,const SizedBox(height:5),result]))]);})))));}).toList()),
      const SizedBox(height:4),Text('${filtered.length} of ${audit.length} activities',textAlign:TextAlign.end,style:const TextStyle(color:_figmaMuted,fontSize:10)),
    ]);
  }
    Widget _auditSkeleton() {
    Widget block({double height = 12, double? width, double radius = 7}) =>
        ManagementShimmerBlock(height: height, width: width, radius: radius);
    Widget hero() => ManagementDashboardCard(
      padding: const EdgeInsets.all(18),
      radius: 15,
      child: Row(children: [
        Container(width: 44, height: 44, decoration: BoxDecoration(color: const Color(0xFF1C2230), borderRadius: BorderRadius.circular(12)), child: Center(child: block(width: 20, height: 20, radius: 6))),
        const SizedBox(width: 13), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          block(width: 150, height: 10), const SizedBox(height: 9), block(width: 190, height: 23), const SizedBox(height: 7), block(width: 290, height: 12),
        ])),
      ]),
    );
    Widget metric(double width) => ManagementDashboardCard(
      width: width, padding: const EdgeInsets.all(13),
      radius: 12,
      child: Row(children: [block(width: 20, height: 20, radius: 6), const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [block(width: 45, height: 21), const SizedBox(height: 5), block(width: 105, height: 10)]))]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      hero(),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (context, constraints) {
        final gap = 10.0, columns = constraints.maxWidth < 520 ? 1 : 3;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(spacing: gap, runSpacing: gap, children: List.generate(3, (_) => metric(width)));
      }),
      const SizedBox(height: 14),
      LayoutBuilder(builder: (context, constraints) {
        final search = block(height: 46);
        final filter = block(height: 46);
        return constraints.maxWidth < 560
          ? Column(children: [search, const SizedBox(height: 10), filter])
          : Row(children: [
              Expanded(flex: 3, child: search),
              const SizedBox(width: 10),
              Expanded(flex: 2, child: filter),
            ]);
      }),
      const SizedBox(height: 8),
      ...List.generate(4, (_) => Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: _glassRow(padding: const EdgeInsets.all(14), child: LayoutBuilder(builder: (context, constraints) {
          final identity = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            block(width: 190, height: 20),
            const SizedBox(height: 6),
            block(width: 120, height: 17),
            const SizedBox(height: 4),
            block(width: 215, height: 16),
          ]);
          final metadata = Column(crossAxisAlignment: CrossAxisAlignment.end, children: [block(width: 105, height: 10), const SizedBox(height: 7), block(width: 72, height: 18, radius: 20)]);
          return constraints.maxWidth < 480 ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [identity, const SizedBox(height: 12), metadata]) : Row(children: [Expanded(child: identity), const SizedBox(width: 14), metadata]);
        })),
      )),
    ]);
  }

  void _showAuditDetails(Map<String,dynamic> event){
    final eventId=event['event_id']?.toString()??'';
    showDialog<void>(context:context,builder:(context)=>_ManagementGlassDialog(title:const Text('Activity details'),content:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[Text(_auditActionLabel(event['action']?.toString()??'Activity'),style:const TextStyle(fontSize:16,fontWeight:FontWeight.w700)),const SizedBox(height:12),_detailLine('Actor',_auditActor(event)),_detailLine('When',_auditTimestamp(event['created_at'])),_detailLine('Result',event['outcome']?.toString()??'—'),if(_auditContext(event).isNotEmpty)_detailLine('Context',_auditContext(event)),const SizedBox(height:8),const Text('Reference details',style:TextStyle(color:_figmaMuted,fontSize:11,fontWeight:FontWeight.w700)),if(eventId.isNotEmpty)_detailLine('Event reference',eventId),if(event['actor_principal_id']!=null)_detailLine('Actor reference',event['actor_principal_id'].toString()),]),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close')).withManagementGlass(radius: 24)]));
  }
  Widget _detailLine(String label,String value)=>Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[SizedBox(width:112,child:Text(label,style:const TextStyle(color:_figmaMuted,fontSize:11))),Expanded(child:SelectableText(value,style:const TextStyle(color:_figmaText,fontSize:12)))]));

  // Dataset and access management have one authoritative entry point: the
  // Branch Data & Access section rendered by ManagedDatasetAccessWorkspace.
  // The former legacy route duplicated grants and passed original dataset IDs
  // into analysis, so keep it out of the Management Cell navigation surface.

  Map<String, dynamic>? _invitationPerson(Map<String, dynamic> invitation) {
    final employeeId = invitation['employee_id']?.toString().trim() ?? '';
    if (employeeId.isEmpty) return null;
    for (final person in people) {
      if ((person['employee_id']?.toString().trim() ?? '') == employeeId) return person;
    }
    return null;
  }

  String _invitationStatusLabel(String rawStatus, {bool expiredByDate = false}) {
    final status = rawStatus.trim().toLowerCase();
    if (expiredByDate) return 'Expired';
    if (status.isEmpty) return 'Unknown';
    if (status == 'invited') return 'Pending';
    return status.split(RegExp(r'[_\\-\\s]+')).where((part) => part.isNotEmpty)
        .map((part) => part[0].toUpperCase() + part.substring(1)).join(' ');
  }

  String _formatInvitationExpiry(dynamic value) {
    final raw = value?.toString().trim() ?? '';
    if (raw.isEmpty) return '—';
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    final local = parsed.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '$month/$day/${local.year} · $hour:$minute $period';
  }

  Widget _invitationStatusChip(String label, String rawStatus) {
    final normalized = rawStatus.trim().toLowerCase();
    final foreground = normalized == 'accepted'
        ? TechColors.statusGreen
        : normalized == 'invited'
            ? TechColors.statusBlue
            : normalized == 'expired' || normalized == 'revoked'
                ? TechColors.statusRed
                : _figmaText;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: foreground.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: foreground.withValues(alpha: 0.28)),
      ),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
        style: TextStyle(color: foreground, fontSize: 10, fontWeight: FontWeight.w700)),
    );
  }


  Widget _sectionSkeletonBlock({double height = 12, double? width, double radius = 7}) =>
      ManagementShimmerBlock(height: height, width: width, radius: radius);

  Widget _sectionSkeletonPanel({required Widget child, EdgeInsets padding = const EdgeInsets.all(14)}) =>
      ManagementDashboardCard(
        padding: padding,
        radius: 13,
        child: child,
      );

  Widget _organizationSkeleton() {
    Widget header() => _sectionSkeletonPanel(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _sectionSkeletonBlock(width: 145, height: 10),
        const SizedBox(height: 10),
        _sectionSkeletonBlock(width: 235, height: 24),
        const SizedBox(height: 8),
        _sectionSkeletonBlock(width: 310, height: 12),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _sectionSkeletonBlock(width: 126, height: 34, radius: 10),
          _sectionSkeletonBlock(width: 118, height: 34, radius: 10),
          _sectionSkeletonBlock(width: 82, height: 34, radius: 10),
        ]),
      ]),
    );
    Widget branchCard() => _sectionSkeletonPanel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _sectionSkeletonBlock(width: 36, height: 36, radius: 10),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _sectionSkeletonBlock(width: 145, height: 13),
            const SizedBox(height: 7),
            _sectionSkeletonBlock(width: 92, height: 10),
          ])),
          _sectionSkeletonBlock(width: 62, height: 20, radius: 20),
        ]),
        const SizedBox(height: 14),
        ...List.generate(3, (_) => Padding(
          padding: const EdgeInsets.only(bottom: 9),
          child: Row(children: [
            Expanded(child: _sectionSkeletonBlock(height: 10)),
            const SizedBox(width: 14),
            _sectionSkeletonBlock(width: 48, height: 10),
          ]),
        )),
      ]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      header(),
      const SizedBox(height: 13),
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth < 340 ? 1 : constraints.maxWidth < 680 ? 2 : 4;
        final gap = 10.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(spacing: gap, runSpacing: gap, children: List.generate(4, (_) =>
          SizedBox(width: width, child: _sectionSkeletonPanel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _sectionSkeletonBlock(width: 82, height: 10),
              const SizedBox(height: 9),
              _sectionSkeletonBlock(width: 48, height: 23),
              const SizedBox(height: 7),
              _sectionSkeletonBlock(width: 112, height: 9),
            ]),
          )),
        ));
      }),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: _sectionSkeletonBlock(width: 160, height: 15)),
        const Spacer(),
        _sectionSkeletonBlock(width: 76, height: 11),
      ]),
      const SizedBox(height: 11),
      for (var i = 0; i < 3; i++) ...[
        if (i > 0) const SizedBox(height: 10),
        branchCard(),
      ],
      const SizedBox(height: 13),
      _sectionSkeletonPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _sectionSkeletonBlock(width: 154, height: 14),
        const SizedBox(height: 13),
        ...List.generate(3, (_) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            _sectionSkeletonBlock(width: 32, height: 32, radius: 18),
            const SizedBox(width: 10),
            Expanded(child: _sectionSkeletonBlock(height: 11)),
            const SizedBox(width: 12),
            _sectionSkeletonBlock(width: 88, height: 30, radius: 8),
          ]),
        )),
      ])),
    ]);
  }

  Widget _peopleSkeleton() {
    Widget heading() => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionSkeletonBlock(width: 118, height: 15),
        const SizedBox(height: 7),
        _sectionSkeletonBlock(width: 190, height: 30),
        const SizedBox(height: 5),
        _sectionSkeletonBlock(width: 285, height: 18),
      ],
    );
    Widget actions() => Wrap(spacing: 8, runSpacing: 8, children: [
      _sectionSkeletonBlock(width: 96, height: 40, radius: 9),
      if (_loadingCapabilities.contains('people.invite') ||
          _loadingCapabilities.contains('invitation.create') ||
          _loadingCapabilities.contains('invitation.manage'))
        _sectionSkeletonBlock(width: 150, height: 40, radius: 9),
    ]);
    Widget metric(double width) => SizedBox(
      width: width,
      child: _sectionSkeletonPanel(
        padding: const EdgeInsets.all(13),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 62),
          child: Row(children: [
            _sectionSkeletonBlock(width: 38, height: 38, radius: 11),
            const SizedBox(width: 10),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _sectionSkeletonBlock(width: 42, height: 25),
                const SizedBox(height: 3),
                _sectionSkeletonBlock(width: 95, height: 14),
              ],
            )),
          ]),
        ),
      ),
    );
    Widget memberRow() => _sectionSkeletonPanel(
      child: LayoutBuilder(builder: (context, constraints) {
        final identity = Row(children: [
          _sectionSkeletonBlock(width: 40, height: 40, radius: 20),
          const SizedBox(width: 11),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _sectionSkeletonBlock(width: 155, height: 18),
            const SizedBox(height: 7),
            _sectionSkeletonBlock(width: 195, height: 15),
            const SizedBox(height: 7),
            _sectionSkeletonBlock(width: 90, height: 19, radius: 20),
          ])),
        ]);
        final metadata = Column(crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionSkeletonBlock(width: 105, height: 15),
            const SizedBox(height: 7),
            _sectionSkeletonBlock(width: 125, height: 15),
          ],
        );
        final action = _sectionSkeletonBlock(width: 92, height: 32, radius: 8);
        return constraints.maxWidth < 620
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              identity, const SizedBox(height: 12), metadata,
              const SizedBox(height: 10),
              Align(alignment: Alignment.centerLeft, child: action),
            ])
          : Row(children: [
              Expanded(flex: 5, child: identity),
              const SizedBox(width: 14),
              Expanded(flex: 3, child: metadata),
              const SizedBox(width: 10),
              action,
            ]);
      }),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(builder: (context, constraints) {
        if (constraints.maxWidth < 640) return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [heading(), const SizedBox(height: 14), actions()],
        );
        return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: heading()),
          const SizedBox(width: 16),
          actions(),
        ]);
      }),
      const SizedBox(height: 17),
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth < 340 ? 1 : constraints.maxWidth < 680 ? 2 : 4;
        const gap = 10.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(spacing: gap, runSpacing: gap,
          children: [for (var i = 0; i < 4; i++) metric(width)],
        );
      }),
      const SizedBox(height: 15),
      _sectionSkeletonPanel(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionSkeletonBlock(height: 48, radius: 11),
          const SizedBox(height: 11),
          LayoutBuilder(builder: (context, constraints) {
            final filters = [
              if (_loadingManagementTier == 'organization')
                _sectionSkeletonBlock(height: 48, radius: 9),
              _sectionSkeletonBlock(height: 48, radius: 9),
              _sectionSkeletonBlock(height: 48, radius: 9),
            ];
            if (constraints.maxWidth < 680) return Column(children: [
              for (var i = 0; i < filters.length; i++) ...[
                if (i > 0) const SizedBox(height: 9),
                filters[i],
              ],
            ]);
            return Row(children: [
              for (var i = 0; i < filters.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: filters[i]),
              ],
            ]);
          }),
        ],
      )),
      const SizedBox(height: 14),
      Row(children: [
        _sectionSkeletonBlock(width: 145, height: 22),
        const Spacer(),
        _sectionSkeletonBlock(width: 78, height: 16),
      ]),
      const SizedBox(height: 10),
      for (var i = 0; i < 5; i++) ...[
        if (i > 0) const SizedBox(height: 9),
        memberRow(),
      ],
    ]);
  }

  Widget _dataAccessSkeleton() {
    final savedPanel = RefreshNavigation.read('dataset_panel');
    final access = savedPanel == 'access' ||
        (savedPanel == null &&
            !_loadingCapabilities.contains('dataset.view.original') &&
            !_loadingCapabilities.contains('dataset.upload') &&
            !_loadingCapabilities.contains('dataset.upload.direct'));
    return FigmaDatasetLoadingSkeleton(
      access: access,
      showTabs: true,
      capabilities: _loadingCapabilities,
      readOnly: _loadingReadOnlyWorkspace,
    );
  }

  Widget _roleOverviewSkeleton({
    required bool teamWorkspace,
    required bool readOnly,
  }) {
    Widget metric() => _sectionSkeletonPanel(child: Row(children: [
      _sectionSkeletonBlock(width: 34, height: 34, radius: 10),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _sectionSkeletonBlock(width: 68, height: 20),
        const SizedBox(height: 6),
        _sectionSkeletonBlock(width: 104, height: 9),
      ])),
    ]));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sectionSkeletonPanel(padding: const EdgeInsets.all(20), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionSkeletonBlock(width: 125, height: 10),
          const SizedBox(height: 10),
          _sectionSkeletonBlock(width: 215, height: 24),
          const SizedBox(height: 8),
          _sectionSkeletonBlock(width: 300, height: 11),
          const SizedBox(height: 15),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _sectionSkeletonBlock(width: 150, height: 36, radius: 9),
            if (!readOnly) _sectionSkeletonBlock(width: 132, height: 36, radius: 9),
            if (teamWorkspace) _sectionSkeletonBlock(width: 110, height: 36, radius: 9),
          ]),
        ],
      )),
      const SizedBox(height: 13),
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth < 560 ? 1 : 3;
        const gap = 10.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(spacing: gap, runSpacing: gap, children: List.generate(3, (_) =>
          SizedBox(width: width, child: metric()),
        ));
      }),
      const SizedBox(height: 13),
      _sectionSkeletonPanel(child: Row(children: [
        _sectionSkeletonBlock(width: 20, height: 20, radius: 10),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionSkeletonBlock(height: 10),
          const SizedBox(height: 6),
          _sectionSkeletonBlock(width: 220, height: 10),
        ])),
      ])),
      if (teamWorkspace) ...[
        const SizedBox(height: 13),
        _sectionSkeletonPanel(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionSkeletonBlock(width: 135, height: 14),
            const SizedBox(height: 12),
            ...List.generate(5, (_) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(children: [
                _sectionSkeletonBlock(width: 32, height: 32, radius: 18),
                const SizedBox(width: 10),
                Expanded(child: _sectionSkeletonBlock(height: 11)),
                const SizedBox(width: 12),
                _sectionSkeletonBlock(width: 72, height: 10),
              ]),
            )),
          ],
        )),
      ],
    ]);
  }

  Widget _sectionLoadingSkeleton() => switch (section) {
    ManagementSection.overview when _loadingManagementTier == 'team' ||
        _loadingManagementTier == 'section' ||
        _loadingManagementTier == 'member' =>
      _roleOverviewSkeleton(
        teamWorkspace: _loadingManagementTier == 'team' ||
            _loadingManagementTier == 'section',
        readOnly: _loadingReadOnlyWorkspace,
      ),
    ManagementSection.overview => _overviewSkeleton(),
    ManagementSection.organization => _organizationSkeleton(),
    ManagementSection.people => _peopleSkeleton(),
    ManagementSection.dataAccess => _dataAccessSkeleton(),
    ManagementSection.invitations => _invitationSkeleton(),
    ManagementSection.audit => _auditSkeleton(),
  };

    Widget _invitationSkeleton() {
    Widget block({double height = 12, double? width, double radius = 7}) =>
        ManagementShimmerBlock(height: height, width: width, radius: radius);
    Widget metric(double width) => ManagementDashboardCard(
      width: width, constraints: const BoxConstraints(minHeight: 86), padding: const EdgeInsets.all(13),
      radius: 12,
      child: Row(children: [Container(width: 36, height: 36, decoration: BoxDecoration(color: const Color(0x22A995FF), borderRadius: BorderRadius.circular(10)), child: Center(child: block(width: 18, height: 18, radius: 5))), const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [block(width: 48, height: 22), const SizedBox(height: 5), block(width: 98, height: 10)]))]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(builder: (context, constraints) {
        final heading = ManagementDashboardCard(
          padding: const EdgeInsets.all(17),
          radius: 14,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(width: 40, height: 40,
              decoration: BoxDecoration(color: const Color(0xFF1C2230),
                borderRadius: BorderRadius.circular(11)),
              child: Center(child: block(width: 19, height: 19, radius: 5))),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                block(width: 118, height: 15),
                const SizedBox(height: 7),
                block(width: 160, height: 30),
                const SizedBox(height: 5),
                block(height: 18),
              ],
            )),
          ]),
        );
        final actions = Wrap(spacing: 8, runSpacing: 8, children: [
          block(width: 96, height: 40, radius: 9),
          if (_loadingCapabilities.contains('people.invite') ||
              _loadingCapabilities.contains('invitation.create') ||
              _loadingCapabilities.contains('invitation.manage'))
            block(width: 150, height: 40, radius: 9),
        ]);
        if (constraints.maxWidth < 640) return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [heading, const SizedBox(height: 14), actions],
        );
        return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: heading), const SizedBox(width: 16), actions,
        ]);
      }),
      const SizedBox(height: 17),
      LayoutBuilder(builder: (context, constraints) {
        final gap = 10.0, columns = constraints.maxWidth < 340 ? 1 : constraints.maxWidth < 680 ? 2 : 4;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(spacing: gap, runSpacing: gap, children: List.generate(4, (_) => metric(width)));
      }),
      const SizedBox(height: 15),
      ManagementDashboardCard(padding: const EdgeInsets.all(14), radius: 14,
        child: LayoutBuilder(builder: (context, constraints) {
          final search = block(height: 46), status = block(height: 46);
          return constraints.maxWidth < 620 ? Column(children: [search, const SizedBox(height: 9), status]) : Row(children: [Expanded(flex: 3, child: search), const SizedBox(width: 10), Expanded(flex: 2, child: status)]);
        }),
      ),
      const SizedBox(height: 14),
      Row(children: [block(width: 135, height: 15), const Spacer(), block(width: 62, height: 11)]),
      const SizedBox(height: 10),
      ...List.generate(3, (_) => Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: ManagementDashboardCard(
          padding: const EdgeInsets.all(14),
          radius: 14,
          child: LayoutBuilder(builder: (context, constraints) {
            final identity = Row(children: [Container(width: 42, height: 42, decoration: BoxDecoration(color: const Color(0x22A995FF), borderRadius: BorderRadius.circular(12)), child: Center(child: block(width: 19, height: 19, radius: 5))), const SizedBox(width: 11), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [block(width: 180, height: 13), const SizedBox(height: 7), block(width: 215, height: 10), const SizedBox(height: 7), Row(children: [block(width: 68, height: 19, radius: 20), const SizedBox(width: 7), block(width: 86, height: 19, radius: 20)])]))]);
            final metadata = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [block(width: 95, height: 10), const SizedBox(height: 7), block(width: 150, height: 12), const SizedBox(height: 8), block(width: 110, height: 10)]);
            return constraints.maxWidth < 650 ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [identity, const SizedBox(height: 13), metadata, const SizedBox(height: 10), Align(alignment: Alignment.centerLeft, child: block(width: 150, height: 34, radius: 8))]) : Row(children: [Expanded(flex: 5, child: identity), const SizedBox(width: 14), Expanded(flex: 4, child: metadata), const SizedBox(width: 10), block(width: 150, height: 34, radius: 8)]);
          }),
        ),
      )),
    ]);
  }

  void _showInvitationDetails(Map<String, dynamic> item) {
    final rawStatus = item['status']?.toString() ?? '';
    final expiry = item['expires_at']?.toString() ?? '';
    final expiryDate = DateTime.tryParse(expiry);
    final expiredByDate = rawStatus.trim().toLowerCase() == 'invited' &&
        expiryDate != null && expiryDate.isBefore(DateTime.now());
    final sender = item['sender_name']?.toString().trim() ?? '';
    final senderRole = item['sender_role_id']?.toString().trim() ?? '';
    final recipient = item['recipient_display']?.toString().trim() ?? '';
    final recipientRole = item['recipient_role_id']?.toString().trim() ?? '';
    final branch = item['location_name']?.toString().trim() ?? '';
    showDialog<void>(
      context: context,
      builder: (dialogContext) => _ManagementGlassDialog(
        title: const Text('Invitation details'),
        content: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _profileDetailRow(
            'FROM',
            sender.isEmpty
                ? 'Unknown sender'
                : '$sender${senderRole.isEmpty ? '' : ' · ${_roleLabel(senderRole)}'}',
          ),
          _profileDetailRow(
            'TO',
            recipient.isEmpty ? (item['email']?.toString() ?? '—') : recipient,
          ),
          if (recipientRole.isNotEmpty)
            _profileDetailRow('DESIGNATION', _roleLabel(recipientRole)),
          if (branch.isNotEmpty) _profileDetailRow('BRANCH', branch),
          _profileDetailRow('EMAIL', item['email']?.toString()),
          _profileDetailRow('STATUS', _invitationStatusLabel(rawStatus, expiredByDate: expiredByDate)),
          _profileDetailRow('EXPIRY', _formatInvitationExpiry(expiry)),
          if ((item['invitation_id']?.toString() ?? '').isNotEmpty)
            _profileDetailRow('INVITATION ID', item['invitation_id']?.toString()),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Close')).withManagementGlass(radius: 24),
        ],
      ),
    );
  }
  bool _invitationBusy = false;

  Future<void> _invitationSwipe(String id, String recipient, {required bool revoke}) async {
    if (_invitationBusy || !_canUi('invitation.manage')) return;
    final confirmed = revoke
        ? await holdConfirmation(context, 'Revoke invitation for $recipient?', 'Hold to revoke')
        : await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(
            title: Text('Resend invitation to $recipient?'),
            actions:[
              TextButton(onPressed:()=>Navigator.pop(dialog,false), child:const Text('Cancel')),
              TextButton(onPressed:()=>Navigator.pop(dialog,true), child:const Text('Resend')),
            ]));
    if (!mounted || confirmed != true || _invitationBusy || !_canUi('invitation.manage')) return;
    _invitationBusy = true;
    try {
      final headers = await supabaseAuthHeaders();
      headers['Content-Type'] = 'application/json';
      final action = revoke ? 'revoke' : 'resend';
      final response = await http.post(
        Uri.parse('$insightFlowBackendBaseUrl/v1/authz/invitations/$action'),
        headers:headers,
        body:jsonEncode({'workspace_id':insightFlowWorkspaceId,'invitation_id':id}),
      ).timeout(_managementRequestTimeout);
      if (!mounted) return;
      if (response.statusCode != 200) {
        feedback(response.statusCode == 429 ? 'Please wait before resending.' :
          'Invitation action unavailable. Refresh and try again.', GlassToastType.error);
        return;
      }
      feedback(revoke ? 'Invitation revoked.' : 'Invitation email sent.');
      await loadAll();
    } catch (_) {
      if (mounted) feedback('Could not confirm the invitation update.', GlassToastType.error);
    } finally {
      _invitationBusy = false;
    }
  }

  Widget invitationView() {
    final query=invitationSearch.trim().toLowerCase(), now=DateTime.now();
    final observedStatuses=invitations.map((item)=>item['status']?.toString().trim().toLowerCase()??'').where((v)=>v.isNotEmpty).toSet();
    bool isExpired(Map<String,dynamic> item) {
      final status=item['status']?.toString().trim().toLowerCase()??'', expiry=DateTime.tryParse(item['expires_at']?.toString()??'');
      return status=='expired'||(status=='invited'&&expiry!=null&&expiry.isBefore(now));
    }
    final pending=invitations.where((item){final status=item['status']?.toString().trim().toLowerCase()??'',expiry=DateTime.tryParse(item['expires_at']?.toString()??'');return status=='invited'&&(expiry==null||!expiry.isBefore(now));}).length;
    final accepted=invitations.where((item)=>item['status']?.toString().trim().toLowerCase()=='accepted').length;
    final expired=invitations.where(isExpired).length;
    final revoked=invitations.where((item)=>item['status']?.toString().trim().toLowerCase()=='revoked').length;
    final filtered=invitations.where((item){
      final raw=item['status']?.toString()??'',status=raw.trim().toLowerCase(),person=_invitationPerson(item);
      final role=item['recipient_role_id']?.toString()??item['role_id']?.toString()??'',expiry=DateTime.tryParse(item['expires_at']?.toString()??'');
      final label=_invitationStatusLabel(raw,expiredByDate:status=='invited'&&expiry!=null&&expiry.isBefore(now));
      if(invitationStatus!=null){final matches=invitationStatus=='expired'?isExpired(item):status==invitationStatus;if(!matches)return false;}
      final searchable=[item['email'],item['recipient_display'],person?['full_name'],item['employee_id'],role,_roleLabel(role),item['sender_name'],item['location_name'],label].whereType<Object>().join(' ').toLowerCase();
      return query.isEmpty||searchable.contains(query);
    }).toList();
    final cards=< (String,int,IconData,Color) >[
      ('Total invitations',invitations.length,Icons.mail_outline_rounded,const Color(0xFF66DFE8)),
      ('Pending',pending,Icons.schedule_rounded,const Color(0xFFA995FF)),
      ('Accepted',accepted,Icons.check_circle_outline_rounded,const Color(0xFF78DEAF)),
      ('Expired / revoked',expired+revoked,Icons.timer_off_outlined,const Color(0xFFFFB454)),
    ];
    Widget metric(String label,int value,IconData icon,Color accent)=>Container(
      constraints:const BoxConstraints(minHeight:86),padding:const EdgeInsets.all(13),
      decoration:BoxDecoration(gradient:LinearGradient(colors:[accent.withValues(alpha:.13),const Color(0xFF151922)]),borderRadius:BorderRadius.circular(12),border:Border.all(color:accent.withValues(alpha:.48))),
      child:Row(children:[Container(width:36,height:36,alignment:Alignment.center,decoration:BoxDecoration(color:accent.withValues(alpha:.13),borderRadius:BorderRadius.circular(10)),child:Icon(icon,color:accent,size:19)),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[Text(value.toString(),style:const TextStyle(color:Colors.white,fontSize:22,fontWeight:FontWeight.w800)),const SizedBox(height:3),Text(label,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Color(0xFFA6B0C3),fontSize:10,fontWeight:FontWeight.w600))]))]),
    );
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      LayoutBuilder(builder:(context,c){
        final compact=c.maxWidth<640;
        final heading=Container(padding:const EdgeInsets.all(17),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF2B1F4A),Color(0xFF151922)]),borderRadius:BorderRadius.circular(14),border:Border.all(color:const Color(0xFF2B3344))),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Container(width:40,height:40,alignment:Alignment.center,decoration:BoxDecoration(color:const Color(0xFF1C2230),borderRadius:BorderRadius.circular(11)),child:const Icon(Icons.mark_email_unread_outlined,color:Color(0xFF66DFE8),size:21)),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[_eyebrow('TEAM ONBOARDING'),const SizedBox(height:7),const Text('Invitations',style:TextStyle(color:Color(0xFFF3F5FA),fontSize:25,fontWeight:FontWeight.w800,letterSpacing:-.4)),const SizedBox(height:5),const Text('Track every invitation from send to acceptance, with clear status and expiry details.',style:TextStyle(color:Color(0xFFA6B0C3),fontSize:12,height:1.45))]))]));
        final actions=Wrap(spacing:8,runSpacing:8,children:[
          OutlinedButton.icon(onPressed:loadAll,icon:const Icon(Icons.refresh_rounded,size:16),label:const Text('Refresh'),style:OutlinedButton.styleFrom(foregroundColor:const Color(0xFFF3F5FA),side: BorderSide.none)).withManagementGlass(),
          if(_canUi('invitation.manage')||_canUi('invitation.create')||_canUi('people.invite'))FilledButton.icon(onPressed:_inviteEmployee,icon:const Icon(Icons.send_rounded,size:16),label:const Text('Send invitation'),style:FilledButton.styleFrom(backgroundColor:const Color(0xDB66DFE8),foregroundColor:const Color(0xFF0B0D12))).withManagementGlass(radius: 24),
        ]);
        if(compact)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[heading,const SizedBox(height:14),Align(alignment:Alignment.centerLeft,child:actions)]);
        return Row(crossAxisAlignment:CrossAxisAlignment.end,children:[Expanded(child:heading),const SizedBox(width:16),Flexible(child:actions)]);
      }),
      const SizedBox(height:17),
      LayoutBuilder(builder:(context,c){final gap=10.0,columns=c.maxWidth<340?1:c.maxWidth<680?2:4,width=(c.maxWidth-gap*(columns-1))/columns;return Wrap(spacing:gap,runSpacing:gap,children:cards.map((v)=>SizedBox(width:width,child:metric(v.$1,v.$2,v.$3,v.$4))).toList());}),
      const SizedBox(height:15),
      Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:const Color(0xFF151922),borderRadius:BorderRadius.circular(14),border:Border.all(color:const Color(0xFF2B3344).withValues(alpha:.9))),child:LayoutBuilder(builder:(context,c){
        final compact=c.maxWidth<620;
        final searchField=TextField(onChanged:(v)=>setState(()=>invitationSearch=v),style:const TextStyle(color:Color(0xFFF3F5FA),fontSize:13),decoration:InputDecoration(hintText:'Search email, person, role, or branch',hintStyle:const TextStyle(color:Color(0xFFA6B0C3),fontSize:12),prefixIcon:const Icon(Icons.search_rounded,size:19,color:Color(0xFF66DFE8)),suffixIcon:invitationSearch.isEmpty?null:IconButton(tooltip:'Clear search',onPressed:()=>setState(()=>invitationSearch=''),icon:const Icon(Icons.close_rounded,size:18)),filled:true,fillColor: Colors.transparent,isDense:true,border:InputBorder.none)).withManagementGlass(radius: managementSearchRadius);
        final statusFilter=DropdownButtonFormField<String?>(key:ValueKey('invitation-status-$invitationStatus'),initialValue:invitationStatus,isExpanded:true,decoration: _glassInput('Invitation status').copyWith(isDense:true),dropdownColor:const Color(0xFF151922),items:[
          const DropdownMenuItem<String?>(value:null,child:Text('All statuses')),const DropdownMenuItem<String?>(value:'invited',child:Text('Pending')),const DropdownMenuItem<String?>(value:'accepted',child:Text('Accepted')),
          if(observedStatuses.contains('expired')||expired>0)const DropdownMenuItem<String?>(value:'expired',child:Text('Expired')),
          if(observedStatuses.contains('revoked'))const DropdownMenuItem<String?>(value:'revoked',child:Text('Revoked')),
        ],onChanged:(v)=>setState(()=>invitationStatus=v)).withManagementGlass();
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(compact)...[searchField,const SizedBox(height:9),statusFilter] else Row(children:[Expanded(flex:3,child:searchField),const SizedBox(width:10),Expanded(flex:2,child:statusFilter)]),
          if(invitationSearch.isNotEmpty||invitationStatus!=null)Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed: () => setState(() { invitationSearch = ''; invitationStatus = null; }),icon:const Icon(Icons.filter_alt_off_rounded,size:16),label:const Text('Clear search and filters')).withManagementGlass(radius: 24)),
        ]);
      })),
      const SizedBox(height:14),Row(children:[const Expanded(child:Text('Invitation activity',style:TextStyle(color:Color(0xFFF3F5FA),fontSize:15,fontWeight:FontWeight.w700))),Text('${filtered.length} shown',style:const TextStyle(color:Color(0xFFA6B0C3),fontSize:11))]),const SizedBox(height:10),
      if(invitations.isEmpty)surface(const Padding(padding:EdgeInsets.symmetric(vertical:32,horizontal:16),child:Column(children:[Icon(Icons.mark_email_unread_outlined,size:32,color:Color(0xFF66DFE8)),SizedBox(height:11),Text('No invitations yet',style:TextStyle(color:Color(0xFFF3F5FA),fontWeight:FontWeight.w700)),SizedBox(height:6),Text('New invitations will appear here with their role, sender, and expiry details.',textAlign:TextAlign.center,style:TextStyle(color:Color(0xFFA6B0C3),fontSize:12,height:1.5))])))
      else if(filtered.isEmpty)surface(Padding(padding:const EdgeInsets.all(28),child:Column(children:[const Icon(Icons.search_off_rounded,size:29,color:Color(0xFF66DFE8)),const SizedBox(height:10),Text(invitationSearch.isNotEmpty?'No invitations match your search':'No invitations match the selected status',style:const TextStyle(color:Color(0xFFF3F5FA),fontWeight:FontWeight.w700)),const SizedBox(height:6),const Text('Try a different search or clear the selected filters.',textAlign:TextAlign.center,style:TextStyle(color:Color(0xFFA6B0C3),fontSize:12),),TextButton.icon(onPressed: () => setState(() { invitationSearch = ''; invitationStatus = null; }),icon:const Icon(Icons.filter_alt_off_rounded,size:16),label:const Text('Clear search and filters')).withManagementGlass(radius: 24)])))
      else ...filtered.map((item){
        final raw=item['status']?.toString()??'',status=raw.trim().toLowerCase(),expiry=item['expires_at']?.toString()??'',expiryDate=DateTime.tryParse(expiry);
        final expiredByDate=status=='invited'&&expiryDate!=null&&expiryDate.isBefore(now),label=_invitationStatusLabel(raw,expiredByDate:expiredByDate),person=_invitationPerson(item);
        final recipient=item['recipient_display']?.toString().trim().isNotEmpty==true?item['recipient_display']!.toString().trim():(person?['full_name']?.toString().trim()??'');
        final email=item['email']?.toString().trim()??'',role=item['recipient_role_id']?.toString()??item['role_id']?.toString()??'',sender=item['sender_name']?.toString().trim()??'',senderRole=item['sender_role_id']?.toString().trim()??'',branch=item['location_name']?.toString().trim()??'';
        final displayName=recipient.isEmpty?(email.isEmpty?'Invitee details unavailable':email):recipient;
        final stateColor=expiredByDate||status=='expired'||status=='revoked'?const Color(0xFFFF8A8A):status=='accepted'?const Color(0xFF78DEAF):const Color(0xFF66DFE8);
        final card = Padding(padding:const EdgeInsets.only(bottom:9),child:ManagementDashboardCard(radius:14,padding:const EdgeInsets.all(14),child:LayoutBuilder(builder:(context,c){
          final compact=c.maxWidth<650;
          final identity=Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Container(width:42,height:42,alignment:Alignment.center,decoration:BoxDecoration(color:stateColor.withValues(alpha:.14),borderRadius:BorderRadius.circular(12),border:Border.all(color:stateColor.withValues(alpha:.3))),child:Icon(Icons.mail_outline_rounded,color:stateColor,size:20)),
            const SizedBox(width:11),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(displayName,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Color(0xFFF3F5FA),fontSize:13,fontWeight:FontWeight.w700)),
              const SizedBox(height:4),Text(email.isEmpty?'Email unavailable':email,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Color(0xFFA6B0C3),fontSize:11)),
              const SizedBox(height:6),Wrap(spacing:7,runSpacing:6,children:[_invitationStatusChip(label,expiredByDate?'expired':raw),if(role.isNotEmpty)_verificationBadge(_roleLabel(role),true)]),
            ])),
          ]);
          final metadata=Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            if(branch.isNotEmpty)_invitationMeta(Icons.location_on_outlined,'BRANCH',branch),
            if(sender.isNotEmpty)...[const SizedBox(height:7),_invitationMeta(Icons.person_outline_rounded,'SENT BY','$sender${senderRole.isEmpty ? '' : ' · ${_roleLabel(senderRole)}'}')],
            const SizedBox(height:7),_invitationMeta(Icons.schedule_rounded,'EXPIRES',_formatInvitationExpiry(expiry)),
          ]);
          final details=OutlinedButton.icon(onPressed:()=>_showInvitationDetails(item),icon:const Icon(Icons.info_outline_rounded,size:15),label:const Text('View invitation details'),style:OutlinedButton.styleFrom(foregroundColor:const Color(0xFFF3F5FA),side: BorderSide.none)).withManagementGlass();
          if(compact)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[identity,const SizedBox(height:13),metadata,const SizedBox(height:10),Align(alignment:Alignment.centerLeft,child:details)]);
          return Row(crossAxisAlignment:CrossAxisAlignment.center,children:[Expanded(flex:5,child:identity),const SizedBox(width:14),Expanded(flex:4,child:metadata),const SizedBox(width:10),Flexible(flex:4,child:details)]);
        })));
        final id = item['invitation_id']?.toString() ?? '';
        if (id.isEmpty || status != 'invited' || expiredByDate || !_canUi('invitation.manage')) return card;
        return SwipeActions(key: ValueKey(id),right:'Resend…',left:'Revoke…',
          onRight:()=>_invitationSwipe(id,email,revoke:false),
          onLeft:()=>_invitationSwipe(id,email,revoke:true),child:card);
      }),
    ]);
  }

  Widget _invitationMeta(IconData icon,String label,String value)=>Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Icon(icon,size:14,color:const Color(0xFF66DFE8)),const SizedBox(width:7),SizedBox(width:62,child:Text(label,style:const TextStyle(color:Color(0xFFA6B0C3),fontSize:9,fontWeight:FontWeight.w700,letterSpacing:.4))),const SizedBox(width:6),Expanded(child:Text(value.isEmpty?'—':value,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Color(0xFFA6B0C3),fontSize:10))),
  ]);

  String _sectionLabel(ManagementSection value) => switch (value) {
    ManagementSection.overview => 'Management Overview',
    ManagementSection.organization => 'Organization',
    ManagementSection.people => 'People Registry',
    ManagementSection.invitations => 'Invitations',
    ManagementSection.dataAccess => 'Datasets & Access',
    ManagementSection.audit => 'Audit',
  };

  String _sectionDetail(ManagementSection value) => switch (value) {
    ManagementSection.overview => 'ORGANIZATION OVERVIEW',
    ManagementSection.organization => 'LOCATION → BRANCH HEAD / MANAGER → SECTION → TEAM LEAD → EMPLOYEE',
    ManagementSection.people => 'IDENTITY / ROLE / PLACEMENT',
    ManagementSection.invitations => 'Manage invitations sent to people in your organization and review their current status.',
    ManagementSection.dataAccess => 'DATASET / RESOURCE AUTHORIZATION',
    ManagementSection.audit => 'Review recent organization activity and understand who performed important management actions.',
  };

  // ignore: unused_element
  IconData _sectionIcon(ManagementSection value) => switch (value) {
    ManagementSection.overview => Icons.dashboard_outlined,
    ManagementSection.organization => Icons.account_tree_outlined,
    ManagementSection.people => Icons.people_outline,
    ManagementSection.invitations => Icons.mail_outline,
    ManagementSection.dataAccess => Icons.lock_outline,
    ManagementSection.audit => Icons.history_rounded,
  };

  Widget body() {
    // Navigation visibility is not an authorization boundary. Re-check the
    // server-provided policy at render time so stale/deep-linked section state
    // can never render a section that the current role is not allowed to use.
    if (!_sectionAllowed(section)) {
      return overviewView();
    }
    switch (section) {
      case ManagementSection.overview: return overviewView();
      case ManagementSection.organization: return organizationView();
      case ManagementSection.people: return peopleView();
      case ManagementSection.invitations: return invitationView();
      case ManagementSection.dataAccess: return ManagedDatasetAccessWorkspace(
        key: _datasetPanelKey,
        onCoreReady: _releaseDatasetWait,
        onNotice: _notifications.record,
        readOnly: _uiPolicy()['read_only'] == true,
        canRunAnalysis: _canUi('analysis.run'),
        capabilities: _uiCapabilities(),
        figmaWorkspaceUpload: true,
      );
      case ManagementSection.audit: return auditView();
    }
  }

  Widget actions() {
    final canManagePeople = _canUi('manager.assign') ||
        _canUi('team_lead.assign') ||
        _canUi('team_lead.request');
    if (!canManagePeople) return const SizedBox.shrink();
    final canManageManagers = _canUi('manager.assign') || _canUi('manager.replace');
    return _managementPanel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _eyebrow('Contextual controls'), const SizedBox(height: 9),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (canManageManagers)
            _actionChip('ASSIGN MANAGER', Icons.manage_accounts, () => assignManager(), accent: true),
          if (canManageManagers)
            _actionChip('REPLACE MANAGER', Icons.swap_horiz, () => assignManager(replace: true)),
          if (_canUi('team_lead.approve'))
            _actionChip('TEAM LEAD REQUESTS', Icons.fact_check, reviewTeamLeadRequests, accent: true),
          if (_canUi('team_lead.assign') || _canUi('team_lead.request'))
            _actionChip(
              _canUi('team_lead.request') ? 'REQUEST TEAM LEAD' : 'ASSIGN TEAM LEAD',
              Icons.supervisor_account,
              assignTeamLead,
            ),
        ]),
      ]),
    );
  }

  Future<void> reviewTeamLeadRequests() async {
    try {
      final response = await request('/assignments/team-lead/requests');
      final requests = maps(response['requests']);
      if (!mounted) return;
      if (requests.isEmpty) { feedback('No Team Lead authorization requests.', GlassToastType.info); return; }
      for (final item in requests.where((x) => x['status'] == 'pending')) {
        if (!mounted) return;
        final approve = await showDialog<bool>(
          context: context,
          builder: (c) => _ManagementGlassDialog(
            title: Text('Team Lead authorization · ${item['location_name'] ?? 'Branch'}'),
            content: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('REQUESTER  ${item['requester_name'] ?? item['requester_employee_id'] ?? '—'}'),
              const SizedBox(height: 8),
              Text('CANDIDATE  ${item['target_name'] ?? item['target_employee_id'] ?? '—'}'),
              const SizedBox(height: 8),
              Text('SECTION  ${item['section_name'] ?? '—'}'),
              const SizedBox(height: 12),
              const Text('Approving this request creates the Team Lead assignment in this branch.',
                style: TextStyle(color: _figmaMuted, height: 1.4)),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Reject')).withManagementGlass(radius: 24),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Approve')).withManagementGlass(radius: 24),
            ],
          ),
        );
        if (approve == null) continue;
        await request(
          '/assignments/team-lead/requests/${item['request_id']}/decision?approve=$approve',
          method: 'POST',
        );
        feedback(approve ? 'Team Lead request approved.' : 'Team Lead request rejected.');
      }
      await loadAll();
    } catch (e) { feedback(e, GlassToastType.error); }
  }

  String _roleLabel(String value) {
    final normalized = value.trim().toLowerCase();
    switch (normalized) {
      case 'organization_owner':
        return 'Organization Owner';
      case 'branch_head':
        return 'Branch Head';
      case 'team_lead':
        return 'Team Lead';
      case 'manager':
        return 'Manager';
      default:
        return normalized
            .split(RegExp(r'[._-]+'))
            .where((part) => part.isNotEmpty)
            .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
            .join(' ');
    }
  }

  Widget _verificationBadge(String label, bool verified) => Text(
        label.toUpperCase() + (verified ? ' ✓' : ' —'),
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: verified ? TechColors.statusGreen : _figmaMuted,
          fontSize: 8,
          fontWeight: FontWeight.w700,
          fontFamily: 'monospace',
        ),
      );

  static String _formatEmployeeTimestamp(dynamic value) {
    final raw = value?.toString().trim() ?? '';
    if (raw.isEmpty) return '—';

    try {
      final normalized = raw.endsWith('Z') || raw.contains('+') ||
              (raw.length > 10 && raw.substring(10).contains('-'))
          ? raw
          : '${raw}Z';
      final ist = DateTime.parse(normalized)
          .toUtc()
          .add(const Duration(hours: 5, minutes: 30));
      final hour = ist.hour % 12 == 0 ? 12 : ist.hour % 12;
      final period = ist.hour >= 12 ? 'PM' : 'AM';
      final minute = ist.minute.toString().padLeft(2, '0');
      final month = ist.month.toString().padLeft(2, '0');
      final day = ist.day.toString().padLeft(2, '0');
      return '$month/$day/${ist.year}\n$hour:$minute $period';
    } catch (_) {
      return '—';
    }
  }
  void _showAssignmentProfile(Map<String, dynamic> assignment) {
    final assignmentId = assignment['assignment_id']?.toString().trim() ?? '';
    if (assignmentId.isEmpty) {
      feedback(StateError('This assignment has no readable profile target.'));
      return;
    }

    RefreshNavigation.write('management_profile', assignmentId);
    final future =
        request('/assignments/${Uri.encodeComponent(assignmentId)}/profile');
    setState(() {
      _selectedAssignmentProfile = Map<String, dynamic>.from(assignment);
      _assignmentProfileFuture = future;
      _showIdProof = false;
      _isCurrentUserProfile = false;
    });
  }

  Future<Map<String, dynamic>> _loadCurrentUserProfile() async {
    final session = await InsightFlowSupabaseAuthService.ensureSession(
      timeout: const Duration(seconds: 8),
    );
    if (session == null || session.accessToken.isEmpty) {
      throw StateError('Your authenticated session could not be restored. Please retry.');
    }
    final headers = <String, String>{
      'Authorization': 'Bearer ${session.accessToken}',
      if (insightFlowWorkspaceId.isNotEmpty)
        'X-InsightFlow-Workspace-ID': insightFlowWorkspaceId,
    };

    Future<Map<String, dynamic>> getSelf(String path) async {
      final response = await _sendManagementRequest(
        Uri.parse('$insightFlowBackendBaseUrl/v1/authz$path'),
        headers,
        method: 'GET',
      );
      dynamic decoded;
      try {
        decoded = jsonDecode(response.body);
      } catch (_) {}
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError(
          decoded is Map && decoded['detail'] != null
              ? decoded['detail'].toString()
              : 'Your profile could not be loaded.',
        );
      }
      if (decoded is! Map) {
        throw StateError('Profile service returned an invalid response.');
      }
      return Map<String, dynamic>.from(decoded);
    }

    final values = await Future.wait([
      getSelf('/me'),
      getSelf('/profile/me'),
    ]).timeout(const Duration(seconds: 12));
    final contextData = values[0];
    final profile = values[1];
    final principalId =
        (profile['principal_id'] ?? contextData['principal_id'])?.toString() ?? '';
    final ownAssignments = assignments.where(
      (item) => item['principal_id']?.toString() == principalId,
    ).toList();
    ownAssignments.sort((a, b) {
      final aActive = a['status'] == 'active' ? 0 : 1;
      final bActive = b['status'] == 'active' ? 0 : 1;
      return aActive.compareTo(bActive);
    });
    final assignment = ownAssignments.isEmpty ? <String, dynamic>{} : ownAssignments.first;
    final person = people.where(
      (item) => item['principal_id']?.toString() == principalId,
    ).firstOrNull;
    final roleIds = contextData['role_ids'] is List
        ? (contextData['role_ids'] as List).map((value) => value.toString()).toList()
        : <String>[];
    final role = roleIds.contains('organization_owner')
        ? 'organization_owner'
        : (assignment['role_id'] ??
              person?['role_id'] ??
              (roleIds.isEmpty ? null : roleIds.first));
    final parent = assignments.where(
      (item) => item['assignment_id']?.toString() ==
          assignment['reports_to_assignment_id']?.toString(),
    ).firstOrNull;

    return <String, dynamic>{
      ...profile,
      'principal_id': principalId,
      'employee_id': profile['employee_id'] ?? contextData['employee_id'],
      'email': profile['email'] ?? contextData['email'],
      'role_id': role,
      'organization_name': contextData['organization_name'] ??
          overview['organization']?['name'],
      'location_name': assignment['location_name'],
      'section_name': assignment['section_name'],
      'status': assignment['status'],
      'reports_to_employee_id': assignment['reports_to_employee_id'] ??
          parent?['employee_id'],
      'reports_to_role_id': assignment['reports_to_role_id'] ??
          parent?['role_id'],
      'profile_created_at': profile['created_at'],
      'profile_updated_at': profile['updated_at'],
    };
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await GlassDialog.show<bool>(
      context: context,
      title: 'Sign out?',
      message: 'Are you sure you want to sign out?',
      actions: [
        GlassDialogAction(
          label: 'Cancel',
          onPressed: () => Navigator.pop(context, false),
        ),
        GlassDialogAction(
          label: 'Sign Out',
          isPrimary: true,
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    );
    if (confirmed == true && mounted) {
      try {
        await InsightFlowSupabaseAuthService.signOut();
        if (mounted) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      } catch (_) {
        if (mounted) {
          showAppToast(context, 'Sign out could not be completed. Please try again.', GlassToastType.error);
        }
      }
    }
  }

  void _showCurrentUserProfile() {
    RefreshNavigation.write('management_profile', 'self');
    setState(() {
      _selectedAssignmentProfile = <String, dynamic>{
        'full_name': InsightFlowSupabaseAuthService.currentSupabaseUser
                ?.userMetadata?['display_name'] ??
            '',
      };
      _assignmentProfileFuture = _loadCurrentUserProfile();
      _showIdProof = false;
      _isCurrentUserProfile = true;
    });
  }

  void _closeAssignmentProfile() {
    if (!mounted) return;
    RefreshNavigation.write('management_profile', null);
    setState(() {
      _selectedAssignmentProfile = null;
      _assignmentProfileFuture = null;
      _showIdProof = false;
      _isCurrentUserProfile = false;
    });
  }

  static const double _profileFieldHeight = 72;

  Widget _profileDetailRow(String label, String? value, {bool multiline = false}) {
    final text = (value ?? '').trim();
    final settings = TechColors.panelGlass.copyWith(
      glowIntensity: 0,
      shadowElevation: 0,
      shadow: const <BoxShadow>[],
    );
    return SizedBox(
      height: _profileFieldHeight,
      child: GlassContainer(
        useOwnLayer: true,
        quality: GlassQuality.standard,
        settings: settings,
        shape: const LiquidRoundedSuperellipse(borderRadius: 14),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _figmaMuted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
            const SizedBox(height: 5),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  text.isEmpty ? '—' : text,
                  maxLines: multiline ? 3 : 2,
                  softWrap: true,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _figmaText,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAssignmentProfileOverlay() {
    final future = _assignmentProfileFuture;
    if (_selectedAssignmentProfile == null || future == null) {
      return const SizedBox.shrink();
    }

    return Positioned.fill(
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _closeAssignmentProfile,
                child: Container(
                  color: Colors.black.withValues(alpha: 0.38),
                ),
              ),
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: FutureBuilder<Map<String, dynamic>>(
                  future: future,
                  builder: (context, snapshot) {
                    final dialogHeight =
                        (MediaQuery.sizeOf(context).height - 48)
                            .clamp(220.0, 1000.0)
                            .toDouble();
                    final profile = snapshot.data;
                    final loading = snapshot.connectionState ==
                        ConnectionState.waiting;
                    final profileError = snapshot.hasError
                        ? snapshot.error.toString().replaceFirst('Bad state: ', '')
                        : null;
                    final source = profile ??
                        _selectedAssignmentProfile ??
                        const <String, dynamic>{};
                    final fullName =
                        source['full_name']?.toString().trim() ?? '';
                    final employeeId =
                        source['employee_id']?.toString().trim() ?? '';

                    Widget body() {
                      if (loading) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 36),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: _figmaViolet,
                                  ),
                                ),
                                SizedBox(height: 14),
                                Text(
                                  'Loading profile…',
                                  style: TextStyle(
                                    color: _figmaText,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      if (profileError != null || profile == null) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 30),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  color: TechColors.statusRed,
                                  size: 24,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  profileError ?? 'Profile data is unavailable.',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: _figmaText,
                                    fontSize: 12,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                TextButton.icon(
                                  onPressed: _selectedAssignmentProfile == null
                                      ? null
                                      : (_isCurrentUserProfile
                                          ? _showCurrentUserProfile
                                          : () => _showAssignmentProfile(
                                                _selectedAssignmentProfile!,
                                              )),
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: const Text('Retry profile'),
                                ).withManagementGlass(radius: 24),
                              ],
                            ),
                          ),
                        );
                      }

                      final proofNumber =
                          profile['id_proof_number']?.toString().trim() ?? '';
                      final proofType =
                          profile['id_proof_type']?.toString().trim() ?? '';
                      final maskedProof = proofNumber.isEmpty
                          ? (profile['id_proof_number_masked']?.toString() ?? '')
                          : proofNumber.length <= 4
                              ? 'X' * proofNumber.length
                              : ('X' * (proofNumber.length - 4)) +
                                  proofNumber.substring(proofNumber.length - 4);
                      final completion = num.tryParse(
                        profile['profile_completeness_percent']?.toString() ?? '',
                      );
                      final reportsToParts = <String>[];
                      final reportsEmployee =
                          profile['reports_to_employee_id']?.toString().trim() ?? '';
                      final reportsRole =
                          profile['reports_to_role_id']?.toString().trim() ?? '';
                      final reportsPerson = people.where((person) =>
                        reportsEmployee.isNotEmpty &&
                        person['employee_id']?.toString() == reportsEmployee,
                      ).firstOrNull;
                      final reportsName =
                          reportsPerson?['full_name']?.toString().trim() ?? '';
                      if (reportsName.isNotEmpty) {
                        reportsToParts.add(reportsName);
                      }
                      if (reportsEmployee.isNotEmpty) {
                        reportsToParts.add(reportsEmployee);
                      }
                      if (reportsRole.isNotEmpty) {
                        reportsToParts.add(_roleLabel(reportsRole));
                      }

                      Widget detail(
                        String label,
                        String? value, {
                        bool multiline = false,
                      }) =>
                          _profileDetailRow(
                            label,
                            value,
                            multiline: multiline,
                          );

                      final details = <Widget>[
                        detail('ROLE', _roleLabel(
                          profile['role_id']?.toString().trim() ?? '—',
                        )),
                        detail('ORGANIZATION', profile['organization_name']?.toString(), multiline: true),
                        detail('PRINCIPAL ID', profile['principal_id']?.toString(), multiline: true),
                        detail('EMAIL', profile['email']?.toString()),
                        detail(
                          'EMAIL VERIFIED',
                          profile['email_verified'] == null
                              ? null
                              : (profile['email_verified'] == true ? 'YES' : 'NO'),
                        ),
                        detail('PHONE', profile['phone_e164']?.toString()),
                        detail(
                          'PHONE VERIFIED',
                          profile['phone_verified'] == null
                              ? null
                              : (profile['phone_verified'] == true ? 'YES' : 'NO'),
                        ),
                        detail(
                          'ADDRESS LINE 1',
                          profile['address_line1']?.toString(),
                          multiline: true,
                        ),
                        detail(
                          'ADDRESS LINE 2',
                          profile['address_line2']?.toString(),
                          multiline: true,
                        ),
                        detail('STATE', profile['state']?.toString()),
                        detail('COUNTRY', profile['country']?.toString()),
                        detail(
                          'PIN / POSTAL CODE',
                          profile['postal_code']?.toString(),
                        ),
                        detail('ID PROOF TYPE', proofType),
                        detail(
                          'ID PROOF NUMBER',
                          !_isCurrentUserProfile && _showIdProof
                              ? proofNumber
                              : maskedProof,
                        ),
                        detail(
                          'BRANCH',
                          profile['location_name']?.toString(),
                        ),
                        detail(
                          'SECTION',
                          profile['section_name']?.toString(),
                        ),
                        detail(
                          'REPORTS TO',
                          reportsToParts.isEmpty
                              ? null
                              : reportsToParts.join(' · '),
                        ),
                        detail(
                          'ASSIGNMENT STATUS',
                          profile['status']?.toString(),
                        ),
                        detail(
                          'CREATED',
                          _formatEmployeeTimestamp(
                            profile['profile_created_at'] ??
                                profile['assignment_created_at'],
                          ),
                          multiline: true,
                        ),
                        detail(
                          'UPDATED',
                          _formatEmployeeTimestamp(
                            profile['profile_updated_at'] ??
                                profile['assignment_updated_at'],
                          ),
                          multiline: true,
                        ),
                      ];

                      final profileCompletion = completion != 100
                          ? detail(
                              'PROFILE COMPLETENESS',
                              completion == null
                                  ? null
                                  : '${completion.toStringAsFixed(0)}%',
                            )
                          : null;

                      return LayoutBuilder(
                        builder: (context, constraints) {
                          final twoColumns = constraints.maxWidth >= 560;
                          final gridChildren = <Widget>[...details];
                          if (twoColumns && gridChildren.length.isOdd) {
                            gridChildren.add(const SizedBox.shrink());
                          }

                          if (!twoColumns) {
                            return SingleChildScrollView(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (var i = 0; i < gridChildren.length; i++) ...[
                                    gridChildren[i],
                                    if (i + 1 < gridChildren.length)
                                      const SizedBox(height: 8),
                                  ],
                                ],
                              ),
                            );
                          }

                          return SingleChildScrollView(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                GridView.count(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  crossAxisCount: 2,
                                  crossAxisSpacing: 8,
                                  mainAxisSpacing: 8,
                                  mainAxisExtent: _profileFieldHeight,
                                  children: gridChildren,
                                ),
                                if (profileCompletion != null) ...[
                                  const SizedBox(height: 8),
                                  profileCompletion,
                                ],
                              ],
                            ),
                          );
                        },
                      );
                    }

                    return ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: SizedBox(
                        width: double.infinity,
                        height: dialogHeight,
                        child: InsightFlowDialogSurface(
                          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: Text(
                                      fullName.isEmpty
                                          ? 'Profile incomplete'
                                          : fullName,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: _figmaText,
                                        fontSize: 19,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  Flexible(
                                    child: Text(
                                      employeeId.isEmpty ? '—' : employeeId,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                        color: _figmaText,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Divider(
                                height: 1,
                                thickness: 1,
                                color: _figmaMuted.withValues(alpha: 0.22),
                              ),
                              const SizedBox(height: 8),
                              Expanded(child: body()),
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: GlassButton.custom(
                                  settings: flatGlassSettings,
                                  quality: GlassQuality.standard,
                                  useOwnLayer: true,
                                  onTap: _closeAssignmentProfile,
                                  height: 42,
                                  shape: const LiquidRoundedSuperellipse(
                                    borderRadius: 14,
                                  ),
                                  glowColor: Colors.transparent,
                                  glowRadius: 0,
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 16),
                                    child: Text(
                                      'Close',
                                      style: TextStyle(
                                        color: CupertinoColors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _assignmentRegistryValue(
    String value, {
    TextStyle style = const TextStyle(
      color: _figmaText,
      fontSize: 11,
      fontWeight: FontWeight.w600,
      fontFamily: 'monospace',
    ),
  }) => Text(
    value,
    style: style,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
  );

  Widget _assignmentRegistryMeta(String label, String value) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      SizedBox(
        width: 76,
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: _figmaMuted,
            fontSize: 9,
            fontWeight: FontWeight.w700,
            fontFamily: 'monospace',
          ),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(child: _assignmentRegistryValue(value)),
    ],
  );

  Widget _assignmentRegistryRow(Map<String, dynamic> a) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 620;
      final employeeId = a['employee_id']?.toString() ?? '—';
      final fullName = a['full_name']?.toString().trim() ?? '';
      final role = a['role_id']?.toString() ?? '—';
      final location = a['location_name']?.toString() ?? '—';
      final section = a['section_name']?.toString() ?? '—';
      final status = a['status']?.toString() ?? '—';
      final emailVerified = a['email_verified'] == true;
      final phoneVerified = a['phone_verified'] == true;
      final isActive = a['status'] == 'active';
      final reportingAction = SizedBox(
        width: 132,
        child: _actionChip(
          'REPORTING',
          Icons.account_tree_outlined,
          () => reporting(a),
        ),
      );

      final person = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            fullName.isEmpty ? 'Profile incomplete' : fullName,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          _assignmentRegistryValue(
            employeeId,
            style: const TextStyle(
              color: _figmaMuted,
              fontSize: 9,
              fontFamily: 'monospace',
            ),
          ),
        ],
      );

      if (compact) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Icon(Icons.link, size: 15, color: TechColors.statusBlue),
                const SizedBox(width: 8),
                Expanded(child: person),
                const SizedBox(width: 10),
                SizedBox(
                  width: 72,
                  child: Text(
                    status,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      color: _figmaMuted,
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            _assignmentRegistryMeta('ROLE', _roleLabel(role)),
            const SizedBox(height: 6),
            _assignmentRegistryMeta('LOCATION', location),
            const SizedBox(height: 6),
            _assignmentRegistryMeta('SECTION', section),
            const SizedBox(height: 7),
            Row(
              children: [
                Expanded(child: _verificationBadge('EMAIL', emailVerified)),
                Expanded(child: _verificationBadge('PHONE', phoneVerified)),
                if (a['id_proof_supplied'] == true)
                  const Expanded(
                    child: Text(
                      'ID PROOF ✓',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: TechColors.statusGreen,
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
              ],
            ),
            if (a['profile_completeness_percent'] != null) ...[
              const SizedBox(height: 5),
              _assignmentRegistryMeta(
                'PROFILE',
                '${a['profile_completeness_percent']}% complete',
              ),
            ],
            if (a['reports_to_employee_id'] != null) ...[
              const SizedBox(height: 5),
              _assignmentRegistryMeta(
                'REPORTS TO',
                a['reports_to_employee_id'].toString(),
              ),
            ],
            if (isActive) ...[
              const SizedBox(height: 10),
              Align(alignment: Alignment.centerRight, child: reportingAction),
            ],
          ],
        );
      }

      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Icon(Icons.link, size: 15, color: TechColors.statusBlue),
          const SizedBox(width: 8),
          SizedBox(width: 150, child: person),
          const SizedBox(width: 10),
          SizedBox(width: 92, child: _assignmentRegistryValue(_roleLabel(role))),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: _assignmentRegistryValue(location, style: const TextStyle(
            color: _figmaMuted,
            fontSize: 10,
            fontFamily: 'monospace',
          ))),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: _assignmentRegistryValue(section, style: const TextStyle(
            color: _figmaMuted,
            fontSize: 10,
            fontFamily: 'monospace',
          ))),
          const SizedBox(width: 10),
          SizedBox(
            width: 78,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _verificationBadge('EMAIL', emailVerified),
                const SizedBox(height: 3),
                _verificationBadge('PHONE', phoneVerified),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 72,
            child: Text(
              status,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _figmaMuted,
                fontSize: 9,
                fontWeight: FontWeight.w700,
                fontFamily: 'monospace',
              ),
            ),
          ),
          if (isActive) ...[
            const SizedBox(width: 12),
            reportingAction,
          ],
        ],
      );
    },
  );

  Widget assignmentList() => _managementPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _eyebrow('Assignment registry'),
        const SizedBox(height: 9),
        if (assignments.isEmpty)
          const Text('NO ASSIGNMENTS', style: TextStyle(color: _figmaMuted, fontFamily: 'monospace', fontSize: 11)),
        ...assignments.map((a) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Tooltip(
              message: 'View details',
              child: _glassRow(
                child: InkWell(
                  onTap: () => _showAssignmentProfile(a),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: _assignmentRegistryRow(a),
                  ),
                ),
              ),
            ),
          );
        }),
      ],
    ),
  );

  void _submitNavbarSearch(String value) {
    if (!_sectionAllowed(ManagementSection.people)) {
      feedback('Your role does not have access to People.', GlassToastType.warning);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _peopleQuery.text = value.trim();
      section = ManagementSection.people;
    });
  }

  Widget _navbarSearch({Widget? collapsedContent}) => ManagementNavbarSearch(
    collapsedContent: collapsedContent,
    controller: _navbarQuery,
    onSearch: _submitNavbarSearch,
  );

  // ignore: unused_element
  Widget _buildManagementHeader() {
    final actor = overview['actor'];
    final actorName = actor is Map
        ? (actor['full_name'] ?? actor['name'] ?? actor['email'] ?? 'Account').toString()
        : 'Account';
    return Container(
      height: MediaQuery.sizeOf(context).width < 720 ? 148 : 76,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      decoration: const BoxDecoration(
        color: Color(0xF0031222),
        border: Border(bottom: BorderSide(color: Color(0x44215A7A))),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxWidth < 720;
        final brand = Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 42, height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(colors: [Color(0xFF168BFF), Color(0xFF00DDF5)]),
              boxShadow: const [BoxShadow(color: Color(0x3300BCEB), blurRadius: 12)],
            ),
            child: const Icon(Icons.hub_rounded, color: Colors.white, size: 25),
          ),
          const SizedBox(width: 11),
          const Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('InsightFlow', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
            Text('Data. Insights. Action.', style: TextStyle(color: Color(0xFF86B4D8), fontSize: 10)),
          ]),
        ]);
        final searchField = SizedBox(
          width: compact ? constraints.maxWidth : constraints.maxWidth * .43,
          height: 48,
          child: _navbarSearch(),
        );
        final account = Row(mainAxisSize: MainAxisSize.min, children: [
          _workspaceBell(),
          const SizedBox(width: 6),
          Container(
            width: 38, height: 38, alignment: Alignment.center,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: [Color(0xFF1764A5), Color(0xFF00A9D2)]),
            ),
            child: Text(actorName.trim().isEmpty ? 'IF' : actorName.trim().split(RegExp(r'\s+')).take(2).map((part) => part.isEmpty ? '' : part[0]).join().toUpperCase(),
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 9),
          if (!compact) ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 145),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(actorName, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
              Text(_uiRoleLabel(),
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF9DBDDC), fontSize: 10)),
            ]),
          ),
          IconButton(
            tooltip: 'Profile',
            onPressed: _showCurrentUserProfile,
            icon: const Icon(Icons.account_circle_outlined, color: Color(0xFFD9ECFF), size: 25),
          ).withManagementGlass(radius: 24),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: _confirmSignOut,
            icon: const ManagementExitIcon(size: 18),
            label: const Text('Sign out', style: TextStyle(color: Color(0xFFD9ECFF), fontSize: 11, fontWeight: FontWeight.w700)),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              minimumSize: const Size(0, 38),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ).withManagementGlass(radius: 24),
        ]);
        if (compact) {
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(children: [
                brand, const Spacer(),
                IconButton(tooltip: 'Profile', onPressed: _showCurrentUserProfile,
                  icon: const Icon(Icons.account_circle_outlined, color: Color(0xFFD9ECFF))).withManagementGlass(radius: 24),
                const SizedBox(width: 8),
                IconButton(tooltip: 'Sign out', onPressed: _confirmSignOut,
                  icon: const ManagementExitIcon()).withManagementGlass(radius: 24),
              ]),
              const SizedBox(height: 5),
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [Color(0xFF1764A5), Color(0xFF00A9D2)],
                      ),
                    ),
                    child: Text(
                      actorName.trim().isEmpty
                          ? 'IF'
                          : actorName.trim().split(RegExp(r'\s+')).take(2)
                              .map((part) => part.isEmpty ? '' : part[0])
                              .join()
                              .toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          actorName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          _uiRoleLabel(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF9DBDDC),
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              searchField,
            ],
          );
        }
        return Row(children: [
          SizedBox(width: 270, child: brand),
          const SizedBox(width: 20),
          Expanded(child: Align(alignment: Alignment.centerLeft, child: searchField)),
          const Spacer(),
          account,
        ]);
      }),
    );
  }

  // ignore: unused_element
  Widget _buildManagementNavigation() {
    final tabs = <MapEntry<ManagementSection, String>>[
      const MapEntry(ManagementSection.overview, 'OVERVIEW'),
      const MapEntry(ManagementSection.organization, 'ORGANIZATION'),
      const MapEntry(ManagementSection.people, 'PEOPLE'),
      const MapEntry(ManagementSection.dataAccess, 'ACCESS'),
      const MapEntry(ManagementSection.invitations, 'INVITATIONS'),
      const MapEntry(ManagementSection.audit, 'AUDIT'),
    ].where((tab) => _sectionAllowed(tab.key)).toList();
    // Same geometry and glass settings as DataScreen.NavigationTabs.
    return AdaptiveLiquidGlassLayer(
      settings: kInsightFlowNavigationGlassSettings,
      quality: GlassQuality.minimal,
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: SafeArea(
          top: false,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(vertical: 10),
            itemCount: tabs.length + (_canUi('analysis.run') ? 1 : 0),
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              if (_canUi('analysis.run') && index == tabs.length) {
                return GlassChip(
                  label: 'AI ANALYTICS',
                  selected: false,
                  selectedColor: TechColors.borderActive.withValues(alpha: 0.22),
                  padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 9),
                  labelStyle: const TextStyle(
                    fontSize: 12,
                    letterSpacing: 0.45,
                    fontWeight: FontWeight.w600,
                    color: TechColors.borderActive,
                  ),
                  onTap: () => openInsightFlowAnalysis(
                    context,
                    authorized: _canUi('analysis.run'),
                    initialView: 'AI_ANALYTICS',
                  ),
                );
              }
              final tab = tabs[index];
              final selected = section == tab.key;
              return GlassChip(
                label: tab.value,
                selected: selected,
                selectedColor: TechColors.borderActive.withValues(alpha: 0.22),
                padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 9),
                labelStyle: TextStyle(
                  fontSize: 12,
                  letterSpacing: 0.45,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? TechColors.textPrimary : TechColors.textMuted,
                ),
                onTap: () => setState(() => section = tab.key),
              );
            },
          ),
        ),
      ),
    );
  }

  Map<String, dynamic>? get _currentBranchSummary {
    final actor = overview['actor'];
    final locationId = actor is Map
        ? actor['location_id']?.toString().trim() ?? ''
        : '';
    if (locationId.isEmpty) return null;

    for (final branch in locations) {
      if (branch['location_id']?.toString() == locationId) return branch;
    }
    final overviewLocations = maps(overview['locations']);
    for (final branch in overviewLocations) {
      if (branch['location_id']?.toString() == locationId) return branch;
    }
    return null;
  }

  String _branchCardTitle() {
    final organization = overview['organization'];
    final companyName = organization is Map
        ? organization['name']?.toString().trim() ?? ''
        : '';
    final branchName = _currentBranchSummary?['name']?.toString().trim() ?? '';
    if (companyName.isNotEmpty && branchName.isNotEmpty) {
      return '$companyName.$branchName';
    }
    if (branchName.isNotEmpty) return branchName;
    return _uiScopeLabel();
  }

  String _branchIdentifier() =>
      _currentBranchSummary?['branch_identifier']?.toString().trim() ?? '';

  // ignore: unused_element
  Widget _buildDashboardSidebar() {
    final nav = <(ManagementSection, String, IconData)>[
      (ManagementSection.overview, 'Dashboard', Icons.home_rounded),
      (ManagementSection.people, 'People & Invitations', Icons.people_alt_outlined),
      (ManagementSection.organization, 'Organization', Icons.account_tree_outlined),
      (ManagementSection.dataAccess, 'Branch Data & Access', Icons.storage_rounded),
      (ManagementSection.invitations, 'Invitations', Icons.mark_email_unread_outlined),
      (ManagementSection.audit, 'Audit Activity', Icons.query_stats_outlined),
    ];
    return Container(
      width: 256,
      decoration: const BoxDecoration(
        color: Color(0xF0031222),
        border: Border(right: BorderSide(color: Color(0x44215A7A))),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 17),
        Expanded(child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final item in nav)
              if (_sectionAllowed(item.$1))
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(9),
                    onTap: () => setState(() => section = item.$1),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: section == item.$1 ? const Color(0xFF062C43) : Colors.transparent,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: section == item.$1 ? const Color(0xFF00C9F2) : Colors.transparent,
                        ),
                      ),
                      child: Row(children: [
                        Icon(item.$3, size: 19,
                          color: section == item.$1 ? const Color(0xFF1BD6F6) : const Color(0xFFA3C5E4)),
                        const SizedBox(width: 12),
                        Expanded(child: Text(item.$2, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: section == item.$1 ? Colors.white : const Color(0xFFD0E5FA),
                            fontWeight: section == item.$1 ? FontWeight.w700 : FontWeight.w500,
                          ))),
                      ]),
                    ),
                  ),
                ),
            if (_canUi('analysis.run'))
              Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: () => openInsightFlowAnalysis(context, authorized: _canUi('analysis.run'), initialView: 'AI_ANALYTICS'),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  decoration: BoxDecoration(
                    color: const Color(0x221BD6F6),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: const Color(0x663BDCF5)),
                  ),
                  child: const Row(children: [
                    Icon(Icons.auto_awesome, size: 19, color: Color(0xFF1BD6F6)),
                    SizedBox(width: 12),
                    Expanded(child: Text('AI Analytics', maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: Color(0xFFD0E5FA),
                        fontWeight: FontWeight.w700))),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 17),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              child: Text(_isOrganizationOwner ? 'ORGANIZATION' : 'MY BRANCH', style: const TextStyle(
                color: Color(0xFF81ACD2), fontSize: 10, fontWeight: FontWeight.w700,
              )),
            ),
            const SizedBox(height: 9),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0x8810273B),
                border: Border.all(color: const Color(0xFF174F73)),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.hub_outlined, color: Color(0xFF1BD6F6), size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _isOrganizationOwner ? _uiScopeLabel() : _branchCardTitle(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFD9ECFF),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (!_isOrganizationOwner && _branchIdentifier().isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Branch ID: ${_branchIdentifier()}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF81ACD2),
                              fontSize: 9,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        )),
        Padding(
          padding: const EdgeInsets.fromLTRB(13, 10, 13, 15),
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: const Color(0xAA071B2B),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF15714F)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.workspace_premium_rounded, color: Color(0xFF00D89A), size: 21),
                const SizedBox(width: 8),
                Expanded(child: Text(_uiRoleLabel(), style: const TextStyle(
                  color: Color(0xFFE0F2FF), fontSize: 12, fontWeight: FontWeight.w700,
                ))),
              ]),
              const SizedBox(height: 8),
              Text('Manage your authorized team, organization structure, and data access.',
                style: const TextStyle(color: Color(0xFF9DBDDC), fontSize: 10, height: 1.4)),
            ]),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(18, 0, 18, 13),
          child: Text('InsightFlow v1.0.0', style: TextStyle(color: Color(0xFF5D92BE), fontSize: 10)),
        ),
      ]),
    );
  }


  // Reference geometry, not a viewport limit.
  static const double _figmaWorkspaceHeight = 1040;
  static const double _figmaDesktopBreakpoint = 1280;
  static const double _figmaTabletBreakpoint = 768;
  static const Color _figmaBackground = Color(0xFF0B0D12);
  static const Color _figmaPanel = Color(0xFF151922);
  static const Color _figmaRaised = Color(0xFF1C2230);
  static const Color _figmaLine = Color(0xFF2B3344);
  static const Color _figmaText = Color(0xFFF3F5FA);
  static const Color _figmaMuted = Color(0xFFA6B0C3);
  static const Color _figmaViolet = Color(0xFFA995FF);
  static const Color _figmaCyan = Color(0xFF66DFE8);
  static const Color _figmaPrimary = Color(0xFF78DEAF);

  String _figmaOrganizationName() {
    final organization = overview['organization'];
    if (organization is Map) {
      for (final key in const ['name', 'organization_name']) {
        final value = organization[key]?.toString().trim() ?? '';
        if (value.isNotEmpty) return value;
      }
    }
    return 'My';
  }

  String _figmaActorFirstName() {
    final actor = overview['actor'];
    if (actor is Map) {
      final raw = (actor['full_name'] ?? actor['name'] ?? '').toString().trim();
      if (raw.isNotEmpty) return raw.split(RegExp(r'\s+')).first;
    }
    if (actor is Map && actor['principal_id'] != null) {
      for (final person in people) {
        if (person['principal_id'] != actor['principal_id']) continue;
        final name = person['full_name']?.toString().trim() ?? '';
        if (name.isNotEmpty) return name.split(RegExp(r'\s+')).first;
      }
    }
    return 'there';
  }

  String _figmaDatasetName(Map<String, dynamic> dataset) {
    for (final key in const ['display_name', 'dataset_name', 'original_filename']) {
      final value = dataset[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return 'Managed dataset';
  }

  List<Map<String, dynamic>> _figmaDatasetSlots() {
    return workspaceDatasets.take(3).toList(growable: false);
  }

  VoidCallback? _figmaSectionTap(ManagementSection target) {
    if (!_sectionAllowed(target)) return null;
    return () {
      if (_sectionAllowed(target)) setState(() => section = target);
    };
  }

  Widget _figmaButton({
    required String label,
    required VoidCallback? onTap,
    double width = 176,
  }) {
    return SizedBox(
      width: width,
      height: 48,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Ink(
            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _figmaBackground,
                  fontSize: 14,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ).withManagementGlass(radius: 16, tint: _figmaPrimary.withValues(alpha: .86)),
    );
  }

  // The November 23 destinations share one authoritative, role-filtered
  // navigation model across desktop, tablet and mobile. Analytics remains a
  // separate route rather than an invented management permission.
  static const _figmaNavigation = <(ManagementSection?, String, String)>[
    (ManagementSection.overview, 'Overview', '⌂'),
    (ManagementSection.people, 'People', '♙'),
    (ManagementSection.organization, 'Organization', '▥'),
    (ManagementSection.dataAccess, 'Datasets & Access', '▤'),
    (ManagementSection.invitations, 'Invitations', '✉'),
    (ManagementSection.audit, 'Audit Activity', '↗'),
    (null, 'AI Analytics', '✦'),
  ];

  List<(ManagementSection?, String, String)> _figmaNavigationItems() =>
      _figmaNavigation.where((item) {
        final target = item.$1;
        return target == null
            ? _canUi('analysis.run')
            : _sectionAllowed(target);
      }).toList(growable: false);

  bool _figmaNavigationActive(ManagementSection? target) =>
      target != null && section == target;

  VoidCallback? _figmaNavigationTap(ManagementSection? target) {
    if (target != null) return _figmaSectionTap(target);
    if (!_canUi('analysis.run')) return null;
    return () {
      if (!_canUi('analysis.run')) return;
      openInsightFlowAnalysis(
        context,
        authorized: true,
        initialView: 'AI_ANALYTICS',
      );
    };
  }

  Widget _workspaceBell() => WorkspaceBell(
    notices: _notifications,
    onAudit: _sectionAllowed(ManagementSection.audit) ? () {
      if (mounted && _sectionAllowed(ManagementSection.audit)) {
        setState(() => section = ManagementSection.audit);
      }
    } : null,
  ).withManagementGlass(radius: 24);

  Widget _workspaceAccountActions({String? organization}) =>
      ManagementAccountActions(
        compact: organization == null,
        organization: organization,
        onProfile: _showCurrentUserProfile,
        onExit: _confirmSignOut,
      );

  Widget _buildFigmaDesktopTopBar() {
    final path = switch (section) {
      ManagementSection.overview => 'Overview',
      ManagementSection.organization => 'Organization',
      ManagementSection.people => 'People',
      ManagementSection.invitations => 'Invitations',
      ManagementSection.dataAccess => 'Datasets & Access',
      ManagementSection.audit => 'Reports',
    };
    final organization = _figmaOrganizationName().toUpperCase();
    return Positioned(
      left: 0,
      top: 0,
      right: 0,
      height: 72,
      child: ManagementNavigationSurface(
        decoration: BoxDecoration(
          border: Border.all(color: _figmaLine),
        ),
        child: Stack(
          children: [
            const Positioned(left: 16, top: 11, child: ManagementMenuButton()),
            Positioned(
              left: 80,
              right: 712,
              top: 23,
              child: Text(
                'Workspace / $path',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _figmaMuted,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
            ),
            Positioned(
              right: 396,
              top: 12,
              width: 300,
              height: 48,
              child: _navbarSearch(),
            ),
            Positioned(right: 336, top: 12, width: 48, height: 48, child: _workspaceBell()),
            Positioned(
              right: 24,
              top: 12,
              width: 300,
              height: 48,
              child: _workspaceAccountActions(organization: organization),
            ),
          ],
        ),
      ),
    );
  }

  Widget _figmaDatasetCard(Map<String, dynamic> dataset, {double width = 376}) {
    final rowCount = (dataset['row_count'] ?? '—').toString();
    final columnCount = (dataset['column_count'] ?? '—').toString();
    final locationName = dataset['location_name']?.toString().trim() ?? '';
    final accessMode = dataset['access_mode']?.toString().trim() ?? '';
    final hasCounts = rowCount != '—' || columnCount != '—';
    final detail = hasCounts
        ? '$rowCount rows · $columnCount columns'
        : [
            if (locationName.isNotEmpty) locationName,
            if (accessMode.isNotEmpty)
              accessMode == 'copy_only' ? 'Authorized copy' : 'Original access',
          ].join(' · ');
    final card = ManagementDashboardCard(
      width: width,
      height: 168,
      child: Stack(
        children: [
          const Positioned(
            left: 23,
            top: 19,
            child: Text(
              '▤ CSV DATASET',
              style: TextStyle(
                color: _figmaCyan,
                fontSize: 11,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Positioned(
            left: 23,
            top: 55,
            right: 23,
            child: Text(
              _figmaDatasetName(dataset),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _figmaText,
                fontSize: 19,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Positioned(
            left: 23,
            top: 91,
            right: 23,
            child: Text(
              detail.isEmpty ? 'Authorized workspace dataset' : detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _figmaMuted,
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ),
          Positioned(
            left: 23,
            top: 127,
            right: 23,
            child: Text(
              dataset['status']?.toString().toLowerCase() == 'ready'
                  ? '● Ready to analyze'
                  : (dataset['status']?.toString() ?? 'View access details'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _figmaPrimary,
                fontSize: 12,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
    final id = dataset['dataset_id']?.toString() ?? '';
    if (id.isEmpty || !_sectionAllowed(ManagementSection.dataAccess)) return card;
    void open(bool preview) {
      setState(() => section = ManagementSection.dataAccess);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && section == ManagementSection.dataAccess) {
          _datasetPanelKey.currentState?.openDataset(id,preview:preview);
        }
      });
    }
    return SwipeActions(key:ValueKey(id),right:_canUi('dataset.view_original')?'Preview':'Details',
      left:'More actions',onRight:()=>open(true),onLeft:()=>open(false),child:card);
  }

  Widget _figmaRecentAnalyses({double? width}) {
    // Only show analysis entries confirmed by the workspace service.
    final rows = audit.where((event) => event['action'] == 'analysis.run' &&
        event['outcome'] == 'succeeded' && event['dataset_name'] != null)
        .take(3).map((event) => (
          event['analysis_name']?.toString() ?? 'Analysis',
          event['dataset_name'].toString(),
          event['created_at']?.toString().split('T').first ?? '—',
        )).toList();
    if (width == null) return ManagementRecentAnalyses(rows: rows);
    final extra = width - 1160;
    final datasetX = 359 + extra * 0.3;
    final statusX = 623 + extra * 0.5;
    final updatedX = 799 + extra * 0.7;
    return ManagementDashboardCard(
      width: width,
      height: 296,
      child: Stack(
        children: [
          const Positioned(
            left: 23,
            top: 19,
            child: Text(
              'Recent analyses',
              style: TextStyle(
                color: _figmaText,
                fontSize: 18,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Positioned(
            left: 23,
            top: 63,
            child: Text(
              'ANALYSIS',
              style: TextStyle(color: _figmaMuted, fontSize: 11, height: 1.45),
            ),
          ),
          Positioned(
            left: datasetX,
            top: 63,
            child: const Text(
              'DATASET',
              style: TextStyle(color: _figmaMuted, fontSize: 11, height: 1.45),
            ),
          ),
          Positioned(
            left: statusX,
            top: 63,
            child: const Text(
              'STATUS',
              style: TextStyle(color: _figmaMuted, fontSize: 11, height: 1.45),
            ),
          ),
          Positioned(
            left: updatedX,
            top: 63,
            child: const Text(
              'UPDATED',
              style: TextStyle(color: _figmaMuted, fontSize: 11, height: 1.45),
            ),
          ),
          if (rows.isEmpty)
            const Positioned(left: 23, top: 120, child: Text('No recent analyses to show', style: TextStyle(color: _figmaMuted))),
          for (var index = 0; index < rows.length; index++) ...[
            Positioned(
              left: 14,
              right: 14,
              top: 99 + 60.0 * index,
              height: 52,
              child: const ManagementDashboardCard(
                radius: 10,
                child: SizedBox.expand(),
              ),
            ),
            Positioned(
              left: 23,
              top: 115 + 60.0 * index,
              width: datasetX - 59,
              child: Text(
                rows[index].$1,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _figmaText,
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
            ),
            Positioned(
              left: datasetX,
              top: 115 + 60.0 * index,
              width: statusX - datasetX - 44,
              child: Text(
                rows[index].$2,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _figmaMuted,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
            ),
            Positioned(
              left: statusX,
              top: 115 + 60.0 * index,
              width: 130,
              child: const Text(
                '● Complete',
                style: TextStyle(
                  color: _figmaPrimary,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
            ),
            Positioned(
              left: updatedX,
              top: 115 + 60.0 * index,
              width: 130,
              child: Text(
                rows[index].$3,
                style: const TextStyle(
                  color: _figmaMuted,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFigmaWorkspaceOverview(double viewportWidth) {
    final contentWidth = viewportWidth - 64;
    final cardWidth = (contentWidth - 48) / 3;
    final datasets = _figmaDatasetSlots();
    final datasetCount = workspaceDatasets.length;
    return Stack(
      children: [
        Positioned(
          left: 32,
          top: 112,
          width: 520,
          child: Text(
            'Welcome, ${_figmaActorFirstName()}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: _figmaText,
              fontSize: 30,
              height: 1.45,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const Positioned(
          left: 32,
          top: 160,
          child: Text(
            'Your next insight is already waiting.',
            style: TextStyle(
              color: _figmaMuted,
              fontSize: 14,
              height: 1.45,
            ),
          ),
        ),
        Positioned(
          right: 40,
          top: 112,
          child: _figmaButton(
            label: '+ Upload dataset',
            onTap: _figmaSectionTap(ManagementSection.dataAccess),
          ),
        ),
        Positioned(
          left: 32,
          top: 216,
          right: 32,
          height: 176,
          child: ManagementDashboardCard(
            accent: const Color(0xFFA995FF),
            child: Stack(
              children: [
                const Positioned(
                  left: 24,
                  top: 24,
                  child: Text(
                    'TURN QUESTIONS INTO CONFIDENCE',
                    style: TextStyle(
                      color: _figmaCyan,
                      fontSize: 10,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Positioned(
                  left: 24,
                  top: 52,
                  child: Text(
                    'Your data has a story. Find it.',
                    style: TextStyle(
                      color: _figmaText,
                      fontSize: 28,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Positioned(
                  left: 24,
                  top: 104,
                  child: Text(
                    'Ask a question in plain language. Get answers grounded in your data.',
                    style: TextStyle(
                      color: _figmaMuted,
                      fontSize: 14,
                      height: 1.45,
                    ),
                  ),
                ),
                Positioned(
                  right: 64,
                  top: 64,
                  child: _figmaButton(
                    label: 'Open AI analyst ↗',
                    onTap: _canUi('analysis.run')
                        ? () => openInsightFlowAnalysis(
                              context,
                              authorized: true,
                              initialView: 'AI_ANALYTICS',
                            )
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ),
        const Positioned(
          left: 32,
          top: 432,
          child: Text(
            'Your datasets',
            style: TextStyle(
              color: _figmaText,
              fontSize: 20,
              height: 1.45,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Positioned(
          left: 32,
          top: 468,
          child: Text(
            '$datasetCount in your catalog',
            style: const TextStyle(
              color: _figmaMuted,
              fontSize: 12,
              height: 1.45,
            ),
          ),
        ),
        Positioned(
          right: 56,
          top: 432,
          width: 112,
          height: 36,
          child: GestureDetector(
            onTap: _figmaSectionTap(ManagementSection.dataAccess),
            child: const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'View all datasets →',
                style: TextStyle(
                  color: _figmaViolet,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ),
          ),
        ),
        if (datasets.isEmpty)
          const Positioned(left: 32, top: 504, child: Text('No datasets to show in this catalog', style: TextStyle(color: _figmaMuted))),
        for (var index = 0; index < datasets.length; index++)
          Positioned(
            left: 32 + index * (cardWidth + 24),
            top: 504,
            child: _figmaDatasetCard(datasets[index], width: cardWidth),
          ),
        Positioned(
          left: 32,
          top: 704,
          child: _figmaRecentAnalyses(width: contentWidth),
        ),
      ],
    );
  }

  Widget _figmaLoadingSection({required bool desktop}) => ManagementShimmer(
    label: 'Loading ${_sectionLabel(section)}',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (section != ManagementSection.dataAccess) ...[
          _sectionSkeletonBlock(width: 260, height: 43),
          if (desktop) ...[
            const SizedBox(height: 4),
            _sectionSkeletonBlock(width: 340, height: 20),
            const SizedBox(height: 28),
          ] else
            const SizedBox(height: 24),
        ],
        _sectionLoadingSkeleton(),
        if (section == ManagementSection.organization) ...[
          const SizedBox(height: 16),
          _sectionSkeletonBlock(width: 180, height: 44, radius: 10),
          const SizedBox(height: 16),
          _sectionSkeletonPanel(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionSkeletonBlock(width: 180, height: 18),
              const SizedBox(height: 12),
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(height: 9),
                _sectionSkeletonBlock(height: 42, radius: 9),
              ],
            ],
          )),
        ],
      ],
    ),
  );

  Widget _buildFigmaDesktopSection() {
    Widget content;
    if (_waitingForContent) {
      content = _figmaLoadingSection(desktop: true);
    } else if (_contentError != null) {
      content = Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: _figmaPanel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _figmaLine),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Management service unavailable',
              style: TextStyle(
                color: _figmaText,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _contentError!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: _figmaMuted, height: 1.45),
            ),
            const SizedBox(height: 16),
            _figmaButton(label: 'Retry', onTap: loadAll),
          ],
        ),
      );
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (section != ManagementSection.dataAccess) ...[
            Text(
              _sectionLabel(section),
              style: const TextStyle(
                color: _figmaText,
                fontSize: 30,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _sectionDetail(section),
              style: const TextStyle(
                color: _figmaMuted,
                fontSize: 14,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 28),
          ],
          body(),
          if (section == ManagementSection.organization) ...[
            const SizedBox(height: 16),
            actions(),
            const SizedBox(height: 16),
            assignmentList(),
          ],
        ],
      );
    }
    return Positioned(
      left: 32,
      top: 112,
      right: 32,
      bottom: 0,
      child: WorkspaceRefresh(onRefresh: _pullRefresh, child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: SkeletonReveal(
          loading: _waitingForContent,
          child: ManagementPageContent(child: content),
        ),
      )),
    );
  }

  Widget _buildFigmaDesktopFrame(BoxConstraints viewport) {
    // Clip overflow at the viewport edge without rounding the navigation chrome.
    return ClipRect(
      child: ColoredBox(
        color: _figmaBackground,
        child: Stack(
          children: [
            _buildFigmaDesktopTopBar(),
            if (_contentError == null && section == ManagementSection.overview)
              Positioned.fill(
                top: 72,
                child: SkeletonReveal(
                  viewport: true,
                  loading: _waitingForContent,
                  child: _waitingForContent
                    ? ManagementOverviewSkeleton(
                        desktop: true,
                        viewportWidth: viewport.maxWidth,
                        viewportHeight: viewport.maxHeight,
                      )
                    : WorkspaceRefresh(onRefresh: _pullRefresh, child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: ManagementPageContent(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: math.max(_figmaWorkspaceHeight, viewport.maxHeight) - 72,
                        child: Stack(children: [
                          Positioned(left: 0, right: 0, top: -72, bottom: 0,
                            child: _buildFigmaWorkspaceOverview(viewport.maxWidth)),
                        ]),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(32, 0, 32, 40),
                        child: _figmaManagementOverviewDetails(),
                      ),
                    ],
                  )),
                )),
                ),
              )
            else
              _buildFigmaDesktopSection(),
          ],
        ),
      ),
    );
  }

  ManagementDrawerDestination _drawerItem({
    required String label,
    required bool active,
    required VoidCallback? onTap,
  }) => (
    label: label,
    active: active,
    onTap: onTap == null ? null : () {
      Navigator.of(context).pop();
      onTap();
    },
  );

  Widget _buildNavigationDrawer() {
    final navigation = _figmaNavigationItems();
    final wide = MediaQuery.sizeOf(context).width >= _figmaDesktopBreakpoint;
    return Drawer(
      width: 216,
      backgroundColor: _figmaBackground.withValues(alpha: .78),
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
      ),
      child: ManagementSidePanel(child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(23, 18, 16, 28),
              child: Text(
                '◈ InsightFlow',
                style: TextStyle(
                  color: _figmaText,
                  fontSize: 22,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                primary: false,
                children: [
                  ManagementDrawerMenu(
                    items: [
                      for (final item in navigation)
                        _drawerItem(
                          label: '${item.$3} ${item.$2}',
                          active: _figmaNavigationActive(item.$1),
                          onTap: _figmaNavigationTap(item.$1),
                        ),
                    ],
                  ),
                  if (wide && _sectionAllowed(ManagementSection.dataAccess))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: ManagementDashboardCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Dataset access', style: TextStyle(color: _figmaText, fontSize: 13)),
                            const SizedBox(height: 8),
                            Text('${workspaceDatasets.length} in catalog', style: const TextStyle(color: _figmaMuted, fontSize: 11)),
                            TextButton(
                              onPressed: () {
                                Navigator.of(context).pop();
                                _figmaSectionTap(ManagementSection.dataAccess)?.call();
                              },
                              child: const Text('View datasets ↗', style: TextStyle(color: _figmaViolet, fontSize: 12)),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (wide)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: SizedBox(
                  height: 48,
                  child: PopupMenuButton<ManagementSection>(
                    color: _figmaRaised,
                    tooltip: 'Settings & help',
                    onSelected: (value) {
                      if (_sectionAllowed(value)) {
                        Navigator.of(context).pop();
                        setState(() => section = value);
                      }
                    },
                    itemBuilder: (context) => <PopupMenuEntry<ManagementSection>>[
                      if (_sectionAllowed(ManagementSection.organization))
                        const PopupMenuItem(
                          value: ManagementSection.organization,
                          child: Text('Organization', style: TextStyle(color: _figmaText)),
                        ),
                      if (_sectionAllowed(ManagementSection.people))
                        const PopupMenuItem(
                          value: ManagementSection.people,
                          child: Text('People', style: TextStyle(color: _figmaText)),
                        ),
                      if (_sectionAllowed(ManagementSection.invitations))
                        const PopupMenuItem(
                          value: ManagementSection.invitations,
                          child: Text('Invitations', style: TextStyle(color: _figmaText)),
                        ),
                      if (_sectionAllowed(ManagementSection.audit))
                        const PopupMenuItem(
                          value: ManagementSection.audit,
                          child: Text('Audit activity', style: TextStyle(color: _figmaText)),
                        ),
                    ],
                    child: const Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: EdgeInsets.only(left: 8),
                        child: Text(
                          '⚙ Settings & help',
                          style: TextStyle(
                            color: _figmaMuted,
                            fontSize: 13,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ),
                  ).withManagementGlass(),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(23, 0, 16, 24),
              child: Text(
                _figmaOrganizationName().toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _figmaMuted,
                  fontSize: 10,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      )),
    );
  }

  Widget _figmaResponsiveOverview() {
    final datasets = _figmaDatasetSlots();
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Welcome, ${_figmaActorFirstName()}',
            style: const TextStyle(
              color: _figmaText,
              fontSize: 30,
              height: 1.45,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Text(
            'Your next insight is already waiting.',
            style: TextStyle(
              color: _figmaMuted,
              fontSize: 14,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerLeft,
            child: _figmaButton(
              label: '+ Upload dataset',
              onTap: _figmaSectionTap(ManagementSection.dataAccess),
            ),
          ),
          const SizedBox(height: 24),
          ManagementDashboardCard(
            constraints: const BoxConstraints(minHeight: 176),
            padding: const EdgeInsets.all(24),
            accent: const Color(0xFFA995FF),
            child: Wrap(
              spacing: 24,
              runSpacing: 20,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const SizedBox(
                  width: 520,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TURN QUESTIONS INTO CONFIDENCE',
                        style: TextStyle(
                          color: _figmaCyan,
                          fontSize: 10,
                          height: 1.45,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Your data has a story. Find it.',
                        style: TextStyle(
                          color: _figmaText,
                          fontSize: 28,
                          height: 1.45,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Ask a question in plain language. Get answers grounded in your data.',
                        style: TextStyle(
                          color: _figmaMuted,
                          fontSize: 14,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
                _figmaButton(
                  label: 'Open AI analyst ↗',
                  onTap: _canUi('analysis.run')
                      ? () => openInsightFlowAnalysis(
                            context,
                            authorized: true,
                            initialView: 'AI_ANALYTICS',
                          )
                      : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
          const Text(
            'Your datasets',
            style: TextStyle(
              color: _figmaText,
              fontSize: 20,
              height: 1.45,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          if (datasets.isEmpty)
            const Text('No datasets to show in this catalog', style: TextStyle(color: _figmaMuted))
          else
            OverviewDatasetGrid(
              count: datasets.length,
              buildCard: (width, index) => _figmaDatasetCard(datasets[index], width: width),
            ),
          const SizedBox(height: 32),
          _figmaRecentAnalyses(),
          const SizedBox(height: 32),
          _figmaManagementOverviewDetails(),
        ],
      ),
    );
  }

  Widget _figmaManagementOverviewDetails() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Management overview',
            style: TextStyle(
              color: _figmaText,
              fontSize: 20,
              height: 1.45,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          overviewView(),
        ],
      );

  Widget _figmaSectionContent() {
    if (_waitingForContent) {
      if (section == ManagementSection.overview) {
        final size = MediaQuery.sizeOf(context);
        return ManagementOverviewSkeleton(
          desktop: false,
          viewportWidth: size.width,
          viewportHeight: size.height,
        );
      }
      return _figmaLoadingSection(desktop: false);
    }
    if (_contentError != null) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_contentError!, style: const TextStyle(color: _figmaMuted)),
        _figmaButton(label: 'Retry', onTap: loadAll),
      ]);
    }
    if (section == ManagementSection.overview) {
      return _figmaResponsiveOverview();
    }
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (section != ManagementSection.dataAccess) ...[
            Text(
              _sectionLabel(section),
              style: const TextStyle(
                color: _figmaText,
                fontSize: 30,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 24),
          ],
          body(),
          if (section == ManagementSection.organization) ...[
            const SizedBox(height: 16),
            actions(),
            const SizedBox(height: 16),
            assignmentList(),
          ],
        ],
      ),
    );
  }

  Widget _buildFigmaTabletViewport(BoxConstraints viewport) {
    return Column(
      children: [
        ManagementNavigationSurface(
          height: 72,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: _figmaLine)),
          ),
          child: Row(
            children: [
              const ManagementMenuButton(),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Workspace / ${_sectionLabel(section)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _figmaMuted,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(width: viewport.maxWidth < 920 ? 216 : 300, child: _navbarSearch()),
              const SizedBox(width: 12),
              _workspaceBell(),
              const SizedBox(width: 8),
              SizedBox(
                width: 300,
                child: _workspaceAccountActions(
                  organization: _figmaOrganizationName().toUpperCase(),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: WorkspaceRefresh(onRefresh: _pullRefresh, child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(32, 32, 32, 40),
            child: SkeletonReveal(
              loading: _waitingForContent,
              child: ManagementPageContent(child: _figmaSectionContent()),
            ),
          )),
        ),
      ],
    );
  }

  Widget _buildFigmaMobileViewport(BoxConstraints viewport) {
    return Column(
      children: [
        ManagementNavigationSurface(
          height: 72,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: _figmaLine)),
          ),
          child: Row(
            children: [
              Expanded(
                child: _navbarSearch(
                  collapsedContent: Row(
                    children: [
                      const ManagementMenuButton(),
                      const SizedBox(width: 4),
                      Expanded(
                        child: const Text(
                          '◈ InsightFlow',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _figmaText,
                            fontSize: 18,
                            height: 1.45,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _workspaceBell(),
              const SizedBox(width: 8),
              _workspaceAccountActions(),
            ],
          ),
        ),
        Expanded(
          child: WorkspaceRefresh(onRefresh: _pullRefresh, child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 40),
            child: SkeletonReveal(
              loading: _waitingForContent,
              child: ManagementPageContent(child: _figmaSectionContent()),
            ),
          )),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    return Theme(
      data: baseTheme.copyWith(
        scaffoldBackgroundColor: _figmaBackground,
        colorScheme: baseTheme.colorScheme.copyWith(
          primary: _figmaPrimary,
          onPrimary: _figmaBackground,
          secondary: _figmaViolet,
          surface: _figmaPanel,
          onSurface: _figmaText,
          onSurfaceVariant: _figmaMuted,
          outline: _figmaLine,
        ),
        textTheme: GoogleFonts.interTextTheme(baseTheme.textTheme),
        primaryTextTheme: GoogleFonts.interTextTheme(baseTheme.primaryTextTheme),
      ),
      child: ManagementDrawerScaffold(
        drawer: _buildNavigationDrawer(),
        body: LiquidGlassScope(
          child: Stack(
            children: [
              const Positioned.fill(
                child: GlassBackgroundSource(
                  child: ColoredBox(color: _figmaBackground),
                ),
              ),
              Positioned.fill(
                child: SafeArea(
                  child: LayoutBuilder(
                    builder: (context, viewport) {
                      if (viewport.maxWidth >= _figmaDesktopBreakpoint &&
                          viewport.maxHeight >= 640) {
                        return SizedBox.expand(
                          key: const ValueKey('management-desktop-viewport'),
                          child: _buildFigmaDesktopFrame(viewport),
                        );
                      }
                      if (viewport.maxWidth >= _figmaTabletBreakpoint) {
                        return _buildFigmaTabletViewport(viewport);
                      }
                      return _buildFigmaMobileViewport(viewport);
                    },
                  ),
                ),
              ),
              if (_keepDatasetPanel && section != ManagementSection.dataAccess &&
                  _sectionAllowed(ManagementSection.dataAccess))
                Offstage(
                  child: ManagedDatasetAccessWorkspace(
                    key: _datasetPanelKey,
                    background: true,
                    readOnly: _uiPolicy()['read_only'] == true,
                    canRunAnalysis: _canUi('analysis.run'),
                    capabilities: _uiCapabilities(),
                    figmaWorkspaceUpload: true,
                  ),
                ),
              if (_refreshing)
                const Positioned(top: 0, left: 0, right: 0, child: IgnorePointer(
                  child: LinearProgressIndicator(minHeight: 2, color: Color(0xFF78DEAF)),
                )),
              if (_selectedAssignmentProfile != null)
                _buildAssignmentProfileOverlay(),
            ],
          ),
        ),
      ),
    );
  }

}
