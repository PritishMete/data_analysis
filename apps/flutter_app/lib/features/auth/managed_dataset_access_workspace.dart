import 'swipe_actions.dart';
import 'package:liquid_glass_widgets/widgets/overlays/app_toast.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../app_colors.dart';
import 'managed_workbook.dart';
import 'management_dataset_preview.dart';
import 'management_control_glass.dart';
import 'management_dashboard_card.dart';
import '../../core/auth/authenticated_http.dart';
import '../../core/auth/supabase_auth_service.dart';
import '../../core/services/diagnostic_telemetry_service.dart';
import '../../core/navigation/refresh_navigation.dart';
import 'dataset_fingerprint.dart';
import 'dataset_preview_lines.dart';
import 'dataset_preview_read.dart';
import 'dataset_upload_dialog.dart';
import 'management_navigation.dart';
import 'workspace_refresh.dart';
import 'management_shimmer.dart';
import 'hold_to_delete_button.dart';
import 'particle_feedback.dart';

class ManagedDatasetAccessWorkspace extends StatefulWidget {
  const ManagedDatasetAccessWorkspace({
    super.key,
    this.readOnly = false,
    this.canRunAnalysis = false,
    this.capabilities = const <String>{},
    this.figmaWorkspaceUpload = false,
    this.memberView = false,
    this.background = false,
    this.onCoreReady,
    this.onNotice,
  });

  final ValueChanged<String>? onNotice;
  /// External viewers can inspect explicitly authorized resources only.
  final bool readOnly;
  final bool canRunAnalysis;
  final Set<String> capabilities;
  final bool figmaWorkspaceUpload;
  final bool memberView;
  final bool background;
  final VoidCallback? onCoreReady;
  @override
  State<ManagedDatasetAccessWorkspace> createState() => ManagedDatasetAccessWorkspaceState();
}

class ManagedDatasetAccessSkeleton extends StatelessWidget {
  const ManagedDatasetAccessSkeleton({
    super.key,
    this.capabilities = const <String>{},
    this.readOnly = false,
  });

  final Set<String> capabilities;
  final bool readOnly;

  Widget _block({double height = 12, double? width, double radius = 8}) =>
      ManagementShimmerBlock(height: height, width: width, radius: radius);

  Widget _panel({required Widget child, EdgeInsets padding = const EdgeInsets.all(14)}) =>
      ManagementDashboardCard(
        placeholder: true,
        padding: padding,
        radius: 14,
        child: child,
      );

  Widget _datasetRow() => _panel(
    child: LayoutBuilder(builder: (context, constraints) {
      final identity = Row(children: [
        _block(width: 38, height: 38, radius: 10),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _block(width: 165, height: 12),
          const SizedBox(height: 7),
          _block(width: 115, height: 9),
        ])),
      ]);
      final metadata = Wrap(spacing: 10, runSpacing: 7, children: [
        _block(width: 54, height: 18, radius: 20),
        _block(width: 65, height: 18, radius: 20),
      ]);
      return constraints.maxWidth < 560
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              identity, const SizedBox(height: 10), metadata,
              const SizedBox(height: 10), _block(width: 130, height: 32, radius: 8),
            ])
          : Row(children: [
              Expanded(flex: 4, child: identity),
              const SizedBox(width: 12),
              Expanded(flex: 2, child: metadata),
              const SizedBox(width: 12),
              _block(width: 130, height: 32, radius: 8),
            ]);
    }),
  );

  @override
  Widget build(BuildContext context) {
    final showProposalQueue = !readOnly &&
        (capabilities.contains('dataset.proposal.submit') ||
            capabilities.contains('dataset.proposal.review'));
    final showAccessManagement = !readOnly &&
        (capabilities.contains('dataset.copy.request') ||
            capabilities.contains('dataset.copy_requests.review') ||
            capabilities.contains('dataset.upload_grants.manage'));
    final showUpload = !readOnly && capabilities.contains('dataset.upload.direct');

    Widget stat(double width) => SizedBox(
      width: width,
      child: _panel(
        padding: const EdgeInsets.all(11),
        child: Row(children: [
          _block(width: 18, height: 18, radius: 5),
          const SizedBox(width: 8),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _block(width: 54, height: 23),
              const SizedBox(height: 3),
              _block(width: 92, height: 14),
            ],
          )),
        ]),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panel(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                _block(width: 42, height: 42, radius: 12),
                const SizedBox(width: 12),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _block(width: 235, height: 28),
                    const SizedBox(height: 5),
                    _block(width: 295, height: 17),
                  ],
                )),
              ]),
              const SizedBox(height: 16),
              LayoutBuilder(builder: (context, constraints) {
                final columns = constraints.maxWidth < 340 ? 1 : constraints.maxWidth < 680 ? 2 : 4;
                const gap = 9.0;
                final width =
                    (constraints.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(spacing: gap, runSpacing: gap,
                  children: [for (var i = 0; i < 4; i++) stat(width)],
                );
              }),
              const SizedBox(height: 14),
              Wrap(spacing: 10, runSpacing: 9,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _block(width: 110, height: 15),
                  _block(width: 320, height: 40, radius: 9),
                  _block(width: 150, height: 40, radius: 9),
                  _block(width: 145, height: 40, radius: 9),
                  if (showUpload)
                    KeyedSubtree(
                      key: const ValueKey('dataset-upload-skeleton'),
                      child: _block(width: 110, height: 36, radius: 9),
                    ),
                  _block(width: 90, height: 36, radius: 9),
                ],
              ),
            ],
          ),
        ),
        if (showProposalQueue) ...[
          const SizedBox(height: 12),
          KeyedSubtree(
            key: const ValueKey('dataset-proposal-skeleton'),
            child: _panel(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _block(width: 185, height: 20),
                const SizedBox(height: 8),
                _block(width: 265, height: 15),
                const SizedBox(height: 12),
                _datasetRow(),
                const SizedBox(height: 8),
                _datasetRow(),
              ],
            )),
          ),
        ],
        const SizedBox(height: 12),
        _panel(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _block(width: 150, height: 20),
            const SizedBox(height: 8),
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              _datasetRow(),
            ],
          ],
        )),
        if (showAccessManagement) ...[
          const SizedBox(height: 12),
          KeyedSubtree(
            key: const ValueKey('dataset-access-skeleton'),
            child: _panel(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _block(width: 165, height: 20),
                const SizedBox(height: 12),
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _datasetRow(),
                ],
              ],
            )),
          ),
        ],
      ],
    );
  }
}

/// Mirrors the two Figma dataset views while their core data is loading.
class FigmaDatasetLoadingSkeleton extends StatelessWidget {
  const FigmaDatasetLoadingSkeleton({
    super.key,
    required this.access,
    this.showTabs = false,
    this.capabilities = const <String>{},
    this.readOnly = false,
  });

  final bool access;
  final bool showTabs;
  final Set<String> capabilities;
  final bool readOnly;

  Widget _line(double width, double height, {double radius = 7}) =>
      ManagementShimmerBlock(width: width, height: height, radius: radius);

  Widget _panel(Widget child, {double? width, double? height}) => ManagementDashboardCard(
        placeholder: true,
    width: width,
    height: height,
    radius: 16,
    child: child,
  );

  Widget _zone(double width) => _panel(
    Stack(children: [
      Positioned(left: (width - 44) / 2, top: 31,
          child: _line(44, 44, radius: 12)),
      Positioned(left: (width - 300) / 2, top: 96,
          child: _line(300, 29)),
      Positioned(left: (width - 240) / 2, top: 137,
          child: _line(240, 19)),
      Positioned(left: (width - 140) / 2, top: 182,
          child: _line(140, 21)),
    ]),
    width: width, height: 240,
  );

  Widget _smoothStart() => _panel(
    Stack(children: [
      Positioned(left: 24, top: 24, child: _line(160, 29)),
      for (var i = 0; i < 3; i++) ...[
        Positioned(left: 24, top: 80.0 + i * 88,
            child: _line(28, 20)),
        Positioned(left: 64, top: 80.0 + i * 88,
            child: _line(245, 22)),
        Positioned(left: 64, top: 112.0 + i * 88,
            child: _line(290, 17)),
      ],
    ]),
    width: 432, height: 352,
  );

  Widget _uploadedRow(double width) => _panel(
    Stack(children: [
      Positioned(left: 24, top: 28, child: _line(30, 30)),
      Positioned(left: 72, top: 15, child: _line(210, 22)),
      Positioned(left: 72, top: 51, child: _line(260, 18)),
    ]),
    width: width, height: 88,
  );

  Widget _desktopUpload(double width) {
    final leftWidth = width - 456;
    return SizedBox(
      width: width,
      height: 680,
      child: Stack(children: [
        Positioned(left: 0, top: 4, child: _line(330, 43)),
        Positioned(left: 0, top: 48, child: _line(300, 20)),
        Positioned(left: 0, top: 106, child: _line(510, 19)),
        Positioned(left: 0, top: 160, child: _zone(leftWidth)),
        Positioned(right: 0, top: 160, child: _smoothStart()),
        Positioned(left: 0, top: 424, child: _uploadedRow(leftWidth)),
        Positioned(left: 0, top: 648, child: _line(355, 16)),
        Positioned(right: 0, top: 632,
            child: _line(208, 48, radius: 16)),
      ]),
    );
  }

  Widget _responsiveUpload(BoxConstraints constraints) {
    final tablet = constraints.maxWidth >= 720;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _line(330, 43),
      _line(300, 20),
      const SizedBox(height: 28),
      _line(300, 18),
      const SizedBox(height: 28),
      if (tablet)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: FittedBox(fit: BoxFit.fitWidth,
              alignment: Alignment.topLeft, child: _zone(704))),
          const SizedBox(width: 24),
          SizedBox(width: 320, child: FittedBox(fit: BoxFit.fitWidth,
              alignment: Alignment.topLeft, child: _smoothStart())),
        ])
      else ...[
        FittedBox(fit: BoxFit.fitWidth,
            alignment: Alignment.topLeft, child: _zone(704)),
        const SizedBox(height: 20),
        FittedBox(fit: BoxFit.fitWidth,
            alignment: Alignment.topLeft, child: _smoothStart()),
      ],
      const SizedBox(height: 24),
      FittedBox(fit: BoxFit.fitWidth,
          alignment: Alignment.topLeft, child: _uploadedRow(704)),
      const SizedBox(height: 28),
      Wrap(alignment: WrapAlignment.spaceBetween, runSpacing: 20, children: [
        _line(300, 16),
        _line(208, 48, radius: 16),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (showTabs) ...[
        Wrap(spacing: 8, runSpacing: 8, children: [
          _line(207, 48, radius: 10),
          _line(249, 48, radius: 10),
        ]),
        const SizedBox(height: 20),
      ],
      if (access)
        ManagedDatasetAccessSkeleton(
          capabilities: capabilities,
          readOnly: readOnly,
        )
      else
        LayoutBuilder(builder: (context, constraints) =>
          constraints.maxWidth >= 1100
              ? _desktopUpload(constraints.maxWidth)
              : _responsiveUpload(constraints)),
    ],
  );
}

class _ManagedDatasetRequestException implements Exception {
  const _ManagedDatasetRequestException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => message;
}

class ManagedDatasetAccessWorkspaceState extends State<ManagedDatasetAccessWorkspace> {
  bool loading = true, rowsLoading = false;
  bool _uploading = false;
  bool _cancelUploadRequested = false;
  bool _deletingDataset = false;
  bool _openingWorkingCopy = false;
  int _loadGeneration = 0;
  int _selectionGeneration = 0;
  int _rowsGeneration = 0;
  final Set<String> _pendingAccessOperations = <String>{};
  String _uploadStatus = 'Preparing upload…';
  double _uploadProgress = 0;
  String? _pendingFilename;
  http.Client? _activeUploadClient;
  bool _hasLoadedCoreSnapshot = false;
  String? error, rowsError, search, refreshError;
  String _sortBy = 'newest';
  String _statusFilter = 'all';
  String _locationFilter = 'all';
  late bool _showAccessControls = widget.figmaWorkspaceUpload &&
      (RefreshNavigation.read('dataset_panel') == 'access' ||
          (RefreshNavigation.read('dataset_panel') == null &&
              !canViewOriginal &&
              !_can('dataset.upload') &&
              !_can('dataset.upload.direct')));

  void _selectDatasetPanel(bool access) {
    if (_showAccessControls == access) return;
    setState(() => _showAccessControls = access);
    RefreshNavigation.write('dataset_panel', access ? 'access' : 'upload');
    if (!access && selected == null && canViewOriginal && datasets.isNotEmpty) {
      unawaited(_select(datasets.first));
    }
  }
  String? catalogError, requestsError;
  List<Map<String,dynamic>> datasets = [], catalog = [], members = [], requests = [], rows = [];
  List<Map<String,dynamic>> proposals = [];
  List<Map<String,dynamic>> managerUploadGrants = [];
  String? managerUploadGrantsError;
  String? proposalsError;
  Map<String,dynamic>? selected, profile;
  int offset = 0;
  static const pageSize = 100;

  Future<Map<String,String>> _headers() async {
    final session = await InsightFlowSupabaseAuthService.ensureSession(timeout: const Duration(seconds: 8));
    if (session == null || session.accessToken.isEmpty) throw StateError('Authenticated session could not be restored.');
    // Resolve a missing cache from the authoritative membership response. The
    // management endpoint requires an explicit workspace selector, but the
    // selector must come from server authorization rather than a client guess.
    if (insightFlowWorkspaceId.isEmpty) {
      await resolveInsightFlowOnboardingStateFromBackend(session.user.id);
    }
    final h = <String, String>{'Authorization': 'Bearer ${session.accessToken}'};
    if (insightFlowWorkspaceId.isNotEmpty) h['X-InsightFlow-Workspace-ID'] = insightFlowWorkspaceId;
    if (insightFlowWorkspaceId.isEmpty) {
      throw StateError('Workspace authorization context could not be restored.');
    }
    return h;
  }

  String _httpFailureMessage(int statusCode, dynamic decoded, {String fallback = 'Managed dataset request failed.'}) {
    final rawDetail = decoded is Map ? decoded['detail'] : null;
    // FastAPI sometimes returns structured details (for example, a duplicate
    // conflict object). Never stringify the entire map into a user-facing
    // error; extract only a deliberate message when one is available.
    final detail = rawDetail is String
        ? rawDetail.trim()
        : rawDetail is Map
            ? (rawDetail['message'] ?? rawDetail['error'])?.toString().trim()
            : null;
    final normalizedDetail = (detail ?? '').toLowerCase();

    if (statusCode == 403 &&
        (normalizedDetail.contains('authorization context') ||
            normalizedDetail.contains('active branch assignment') ||
            normalizedDetail.contains('workspace authorization'))) {
      return 'InsightFlow could not verify your active branch access. Refresh the page and sign in again. If the problem continues, ask your Organization Owner to verify your branch assignment. No change was confirmed.';
    }
    if (statusCode >= 500) {
      return 'The service is temporarily unavailable. Your change was not confirmed; refresh the dataset list before retrying.';
    }
    if (detail != null && detail.isNotEmpty) return detail;
    switch (statusCode) {
      case 400: return 'The request is invalid. Check the selected dataset and try again.';
      case 401: return 'Your session has expired. Sign in again and retry.';
      case 403: return 'You do not have permission to perform this action in the current branch.';
      case 404: return 'This resource is no longer available in your authorized scope. Refresh the list.';
      case 409: return 'This resource changed or conflicts with another operation. Refresh and try again.';
      case 422: return 'The submitted data did not pass validation. Check the input and try again.';
      case 429: return 'Too many requests. Wait a moment and retry.';
      default: return fallback;
    }
  }

  Future<dynamic> _get(String path) async {
    final scope = RefreshNavigation.scope;
    final headers = await _headers();
    final workspace = headers['X-InsightFlow-Workspace-ID'];
    void checkContext() {
      if (!mounted || scope != RefreshNavigation.scope ||
          workspace != insightFlowWorkspaceId) {
        throw StateError('Workspace changed. Please reopen the dataset.');
      }
    }

    Future<http.Response> fetch(int attempt) async {
      checkContext();
      final abort = Completer<void>();
      final client = http.Client();
      final request = http.AbortableRequest('GET', Uri.parse(insightFlowBackendBaseUrl + path),
          abortTrigger: abort.future)..headers.addAll(headers);
      try {
        return await client.send(request).then(http.Response.fromStream).timeout(
          Duration(seconds: attempt == 0 ? 20 : 30),
          onTimeout: () {
            if (!abort.isCompleted) abort.complete();
            throw TimeoutException('The dataset service took too long to respond.');
          },
        );
      } finally {
        client.close();
      }
    }

    const retryableStatuses = {429, 500, 502, 503, 504};
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        late final http.Response response;
        try {
          response = await fetch(attempt);
        } on TimeoutException {
          if (attempt == 1) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 350));
          continue;
        } on http.ClientException {
          if (attempt == 1) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 350));
          continue;
        }
        checkContext();
        if (retryableStatuses.contains(response.statusCode) && attempt == 0) {
          final retryAfter = response.headers['retry-after'];
          final seconds = int.tryParse(retryAfter ?? '');
          // Never shorten a server-supplied delay. Let the user retry later
          // if the server asks for a long delay or provides an HTTP date.
          if (retryAfter == null || (seconds != null && seconds >= 0 && seconds <= 5)) {
            final delayMs = seconds == null
                ? (response.statusCode == 429 ? 1500 : 350)
                : (seconds * 1000).clamp(350, 5000).toInt();
            await Future<void>.delayed(Duration(milliseconds: delayMs));
            continue;
          }
        }
        dynamic decoded;
        try {
          decoded = jsonDecode(response.body);
        } catch (_) {}
        if (response.statusCode < 200 || response.statusCode >= 300) {
          InsightFlowDiagnosticTelemetry.record(
            category: 'managed_branch_data',
            status: 'failed',
            stage: 'http_${response.statusCode}',
            component: 'managed_dataset_access',
            operation: 'branch_data_get',
            code: 'http_${response.statusCode}',
            metadata: {'http_status': response.statusCode},
          );
          throw _ManagedDatasetRequestException(
            response.statusCode,
            _httpFailureMessage(response.statusCode, decoded),
          );
        }
        InsightFlowDiagnosticTelemetry.record(
          category: 'managed_branch_data',
          status: 'success',
          stage: 'http_success',
          component: 'managed_dataset_access',
          operation: 'branch_data_get',
          metadata: {'http_status': response.statusCode},
        );
        return decoded;
      }
      throw StateError('Managed dataset request failed after retrying.');
    } on _ManagedDatasetRequestException {
      rethrow;
    } on TimeoutException {
      InsightFlowDiagnosticTelemetry.record(
        category: 'managed_branch_data',
        status: 'failed',
        stage: 'timeout',
        component: 'managed_dataset_access',
        operation: 'branch_data_get',
        code: 'request_timeout',
      );
      rethrow;
    } on http.ClientException {
      InsightFlowDiagnosticTelemetry.record(
        category: 'managed_branch_data',
        status: 'failed',
        stage: 'network_error',
        component: 'managed_dataset_access',
        operation: 'branch_data_get',
        code: 'network_error',
      );
      rethrow;
    }
  }

  Future<dynamic> _loadAllAuthorizedDatasets() async {
    const pageSize = 100;
    final collected = <Map<String, dynamic>>[];
    var offset = 0;
    int? expectedTotal;
    while (true) {
      final result = await _get(
        '/v1/managed-datasets?limit=$pageSize&offset=$offset',
      );
      if (result is! Map) {
        throw StateError('The dataset catalogue returned an invalid response.');
      }
      final page = ((result['datasets'] as List?) ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      final pagination = result['pagination'];
      if (pagination is Map) {
        expectedTotal = int.tryParse((pagination['total'] ?? '').toString());
      }
      collected.addAll(page);
      offset += page.length;
      if (page.isEmpty ||
          (expectedTotal != null && offset >= expectedTotal) ||
          (pagination is Map && pagination['has_more'] == false) ||
          (pagination is! Map && page.length < pageSize)) {
        break;
      }
      if (page.length < pageSize) break;
    }

    // Deduplicate repeated records from retries or inconsistent pages. Prefer
    // the newest representation while keeping a stable first-seen ordering.
    final unique = <String, Map<String, dynamic>>{};
    for (final item in collected) {
      final id = (item['dataset_id'] ?? '').toString().trim();
      final fallback = [
        item['location_id'] ?? '',
        item['dataset_name'] ?? item['display_name'] ?? item['original_filename'] ?? '',
      ].join('|').toLowerCase();
      final key = id.isNotEmpty ? id : 'fallback:$fallback';
      final normalized = Map<String, dynamic>.from(item);
      final status = (normalized['status'] ?? '').toString().trim().toLowerCase();
      if (status.isNotEmpty) normalized['status'] = status;
      unique[key] = {...?unique[key], ...normalized};
    }
    return {
      'datasets': unique.values.toList(),
      'pagination': {
        'offset': 0,
        'limit': unique.length,
        'total': unique.length,
        'has_more': false,
      },
    };
  }

  String _errorMessage(Object error) {
    if (error is TimeoutException) return 'The request timed out. Please retry.';
    if (error is http.ClientException) return 'Connection interrupted. Please retry.';
    return error.toString().replaceFirst('Bad state: ', '');
  }

  bool _isTransientRefreshFailure(Object error) {
    if (error is TimeoutException || error is http.ClientException) {
      return true;
    }
    return error is _ManagedDatasetRequestException &&
        const {429, 500, 502, 503, 504}.contains(error.statusCode);
  }

  Future<void> _loadCatalog([int? generation]) async {
    final expectedGeneration = generation ?? _loadGeneration;
    try {
      final result =
          await _get('/v1/authz/management/data-access/catalog');
      final items = ((result as Map?)?['datasets'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted && expectedGeneration == _loadGeneration) {
        setState(() {
          catalog = items;
          catalogError = null;
        });
      }
    } catch (e) {
      if (mounted && expectedGeneration == _loadGeneration) {
        setState(() {
          catalog = [];
          catalogError = _errorMessage(e);
        });
      }
    }
  }

  Future<void> _loadCopyRequests([int? generation]) async {
    final expectedGeneration = generation ?? _loadGeneration;
    try {
      final result =
          await _get('/v1/authz/management/data-access/requests');
      final items = ((result as Map?)?['requests'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted && expectedGeneration == _loadGeneration) {
        setState(() {
          requests = items;
          requestsError = null;
        });
      }
    } catch (e) {
      if (mounted && expectedGeneration == _loadGeneration) {
        setState(() {
          requests = [];
          requestsError = _errorMessage(e);
        });
      }
    }
  }

  Future<dynamic> _post(
    String path,
    Map<String,dynamic> body, {
    Map<String,String>? extraHeaders,
    Map<String,String>? headersOverride,
  }) async {
    final h = headersOverride == null
        ? await _headers()
        : Map<String,String>.from(headersOverride);
    h['Content-Type'] = 'application/json';
    if (extraHeaders != null) h.addAll(extraHeaders);
    try {
      final r = await http.post(
        Uri.parse(insightFlowBackendBaseUrl + path),
        headers: h,
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 45));
      dynamic d;
      try { d = jsonDecode(r.body); } catch (_) {}
      if (r.statusCode < 200 || r.statusCode >= 300) {
        InsightFlowDiagnosticTelemetry.record(
          category: 'managed_branch_data',
          status: 'failed',
          stage: 'http_${r.statusCode}',
          component: 'managed_dataset_access',
          operation: 'branch_data_post',
          code: 'http_${r.statusCode}',
          metadata: {'http_status': r.statusCode},
        );
        throw StateError(_httpFailureMessage(
          r.statusCode,
          d,
          fallback: 'The authorization change was rejected. Refresh the page and retry.',
        ));
      }
      InsightFlowDiagnosticTelemetry.record(
        category: 'managed_branch_data',
        status: 'success',
        stage: 'http_success',
        component: 'managed_dataset_access',
        operation: 'branch_data_post',
        metadata: {'http_status': r.statusCode},
      );
      return d;
    } on TimeoutException {
      InsightFlowDiagnosticTelemetry.record(
        category: 'managed_branch_data',
        status: 'failed',
        stage: 'timeout',
        component: 'managed_dataset_access',
        operation: 'branch_data_post',
        code: 'request_timeout',
      );
      rethrow;
    } on http.ClientException {
      InsightFlowDiagnosticTelemetry.record(
        category: 'managed_branch_data',
        status: 'failed',
        stage: 'network_error',
        component: 'managed_dataset_access',
        operation: 'branch_data_post',
        code: 'network_error',
      );
      rethrow;
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load().whenComplete(_notifyCoreReady));
  }

  DatasetPreviewRead? _warmPreview;
  bool _reportedCore = false;
  void _notifyCoreReady() {
    if (!mounted || _reportedCore) return;
    _reportedCore = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onCoreReady?.call();
    });
  }

  @override
  void didUpdateWidget(ManagedDatasetAccessWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.background && !widget.background && _hasLoadedCoreSnapshot &&
        canViewOriginal && !rowsLoading && profile == null && rowsError == null) {
      final item = selected ?? (!_showAccessControls ? datasets.firstOrNull : null);
      final preview = _warmPreview;
      _warmPreview = null;
      if (item != null) unawaited(_select(item, preview: preview));
    }
  }

  bool _directoryReady = false;
  bool _directoryFailed = false;

  Future<void> _loadDirectory(int generation) async {
    final scope = RefreshNavigation.scope;
    final workspace = insightFlowWorkspaceId;
    bool current() => mounted && generation == _loadGeneration &&
        scope == RefreshNavigation.scope && workspace == insightFlowWorkspaceId;
    try {
      final result = await _get('/v1/authz/management');
      if (!current()) return;
      final people = ((result as Map)['members'] as List? ?? const [])
          .whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      setState(() { members = people; _directoryReady = true; });
    } catch (e) {
      if (!current()) return;
      setState(() {
        members = [];
        _directoryReady = false;
        _directoryFailed = true;
        if (e is _ManagedDatasetRequestException && (e.statusCode == 401 || e.statusCode == 403)) {
          ++_selectionGeneration;
          ++_loadGeneration;
          _hasLoadedCoreSnapshot = false;
          datasets = []; selected = null; profile = null; rows = [];
          error = _errorMessage(e);
        }
      });
    }
  }

  Future<void>? _manualRefresh;
  Future<void> refreshData() {
    if (loading || _uploading) return Future.value();
    return _manualRefresh ??= _load().whenComplete(() => _manualRefresh = null);
  }

  Future<void> _load() async {
    if (!mounted) return;
    final generation = ++_loadGeneration;
    final hadCoreSnapshot = _hasLoadedCoreSnapshot;
    setState(() {
      loading = !hadCoreSnapshot;
      error = null;
      refreshError = null;
    });
    try {
      // The catalogue authorizes each dataset. Member-only views still need
      // the current permission snapshot before showing any actions.
      final scope = RefreshNavigation.scope;
      final workspace = insightFlowWorkspaceId;
      final savedId = !hadCoreSnapshot ? RefreshNavigation.read('dataset_selection') : null;
      _warmPreview = null;
      DatasetPreviewRead? preview;
      void startPreview(String? id) {
        if (widget.background || hadCoreSnapshot || !mounted || generation != _loadGeneration ||
            widget.memberView || !canViewOriginal ||
            scope != RefreshNavigation.scope || workspace != insightFlowWorkspaceId) return;
        preview ??= DatasetPreviewRead.start(
          id: id, scope: scope, workspace: workspace,
          canViewOriginal: canViewOriginal,
          fetch: (key) => _get('/v1/managed-datasets/' + Uri.encodeComponent(key) +
              '/rows?limit=$pageSize&offset=0'),
        );
      }

      final catalogue = _loadAllAuthorizedDatasets();
      final management = widget.memberView || widget.readOnly
          ? _get('/v1/authz/me') : Future<dynamic>.value(const <String, dynamic>{});
      // Both panels reopen an explicitly selected dataset. Only the upload
      // panel chooses a default when there is no saved selection.
      if (savedId != null) startPreview(savedId);
      final values = await Future.wait([
        catalogue.then((result) {
          // On a first visit without a saved selection the grid opens the
          // first authorized dataset. Do not wait for the member list to read it.
          if (savedId == null && widget.figmaWorkspaceUpload && !_showAccessControls && result is Map) {
            final items = result['datasets'];
            if (items is List && items.isNotEmpty && items.first is Map) {
              startPreview(items.first['dataset_id']?.toString());
            }
          }
          return result;
        }),
        management,
      ]);
      if (!mounted || generation != _loadGeneration || scope != RefreshNavigation.scope ||
          (workspace.isNotEmpty && workspace != insightFlowWorkspaceId)) return;
      final ds = ((values[0] as Map?)?['datasets'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .where((item) => (item['dataset_id']?.toString() ?? '').trim().isNotEmpty)
          .toList();
      final mg = values[1] is Map
          ? Map<String, dynamic>.from(values[1] as Map)
          : <String, dynamic>{};
      if (!mounted || generation != _loadGeneration) return;
      final selectedDatasetId = selected?['dataset_id']?.toString() ??
          savedId;
      Map<String, dynamic>? refreshedSelected;
      if (selectedDatasetId != null) {
        for (final item in ds) {
          if (item['dataset_id']?.toString() == selectedDatasetId) {
            refreshedSelected = item;
            break;
          }
        }
      }
      final selectedStillAuthorized = selectedDatasetId == null || refreshedSelected != null;
      final selectedVersionChanged = selected != null &&
          refreshedSelected != null &&
          selected?['current_version']?.toString() != refreshedSelected['current_version']?.toString();
      setState(() {
        datasets = ds;
        if (!selectedStillAuthorized) {
          ++_selectionGeneration;
          rowsLoading = false;
          selected = null;
          profile = null;
          rows = [];
          offset = 0;
        } else if (refreshedSelected != null) {
          selected = refreshedSelected;
          if (selectedVersionChanged) {
            ++_selectionGeneration;
            rowsLoading = false;
            // Do not keep a preview from an older version attached to the
            // refreshed catalogue record.
            profile = null;
            rows = [];
            rowsError = null;
            offset = 0;
          }
        }
        _memberPermissions = (mg['permissions'] as List? ?? const []).whereType<String>().toSet();
        _directoryReady = false;
        _directoryFailed = false;
        members = (mg['members'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        loading = false;
        error = null;
        refreshError = null;
        _hasLoadedCoreSnapshot = true;
      });

      // Only warm the authorized first page, without changing navigation or
      // selecting a dataset on behalf of someone visiting another tab.
      if (widget.background && !widget.memberView && canViewOriginal) {
        final item = refreshedSelected ?? (!_showAccessControls ? ds.firstOrNull : null);
        final version = item?['current_version']?.toString();
        if (version != null && version.isNotEmpty) {
          _warmPreview = DatasetPreviewRead.start(
            id: item?['dataset_id']?.toString(), scope: scope, workspace: workspace,
            canViewOriginal: canViewOriginal,
            fetch: (key) => _get('/v1/managed-datasets/' + Uri.encodeComponent(key) +
                '/rows?limit=$pageSize&offset=0&version_id=' + Uri.encodeQueryComponent(version)),
          );
        }
      }
      _notifyCoreReady();
      if (!selectedStillAuthorized) {
        RefreshNavigation.write('dataset_selection', null);
      }
      final pending = _pendingSwipe;
      _pendingSwipe = null;
      if (!widget.background && pending != null) {
        openDataset(pending.$1, preview: pending.$2);
      } else if (!widget.background && (!hadCoreSnapshot || selectedVersionChanged) && refreshedSelected != null) {
        // The persisted ID is only a hint. Reopen it only from the freshly
        // fetched authorized dataset list and load its profile anew.
        unawaited(_select(refreshedSelected, preview: preview));
      } else if (!widget.background && widget.figmaWorkspaceUpload &&
          !_showAccessControls &&
          canViewOriginal &&
          selected == null &&
          ds.isNotEmpty) {
        unawaited(_select(ds.first, preview: preview));
      }

      if (!widget.readOnly) {
        if (!widget.memberView) unawaited(_loadDirectory(generation));
        // Leave room for a foreground profile or row read on a small backend.
        if (_can('dataset.copy.request')) await _loadCatalog(generation);
        if (!mounted || generation != _loadGeneration) return;
        if (_can('dataset.copy_requests.review')) await _loadCopyRequests(generation);
        if (!mounted || generation != _loadGeneration) return;
      }
      if (!mounted || generation != _loadGeneration || scope != RefreshNavigation.scope) return;
      if (_requiresManagerUploadGrant) await _loadManagerUploadGrants(generation);
      if (!mounted || generation != _loadGeneration || scope != RefreshNavigation.scope) return;
      if (_can('dataset.proposal.submit') || _can('dataset.proposal.review')) {
        await _loadProposals(generation);
      }
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      final keepLastSnapshot =
          _hasLoadedCoreSnapshot && _isTransientRefreshFailure(e);
      setState(() {
        loading = false;
        if (keepLastSnapshot) {
          // Preserve the last successful screen during a temporary gateway,
          // service or rate-limit failure. Authorization is still enforced by
          // every server mutation/read endpoint.
          refreshError = _errorMessage(e);
          error = null;
        } else {
          // Never retain stale role/member information after an auth or scope
          // failure; those values control which management actions are shown.
          error = _errorMessage(e);
          refreshError = null;
          _hasLoadedCoreSnapshot = false;
          datasets = [];
          catalog = [];
          members = [];
          requests = [];
          selected = null;
          profile = null;
          rows = [];
          offset = 0;
          managerUploadGrants = [];
          managerUploadGrantsError = null;
          proposals = [];
          catalogError = null;
          requestsError = null;
        }
      });
    }
  }

  Future<void> _loadManagerUploadGrants([int? generation]) async {
    final expectedGeneration = generation ?? _loadGeneration;
    if (expectedGeneration != _loadGeneration || !mounted) return;
    if (!_requiresManagerUploadGrant || widget.readOnly) {
      if (mounted && expectedGeneration == _loadGeneration) {
        setState(() {
          managerUploadGrants = [];
          managerUploadGrantsError = null;
        });
      }
      return;
    }
    try {
      final result = await _get('/v1/managed-datasets/upload-grants/me');
      final items = ((result as Map?)?['grants'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String,dynamic>.from(e))
          .where((e) => e['status']?.toString() == 'active').toList();
      if (mounted && expectedGeneration == _loadGeneration) setState(() {
        managerUploadGrants = items;
        managerUploadGrantsError = null;
      });
    } catch (e) {
      if (mounted && expectedGeneration == _loadGeneration) setState(() {
        // Fail closed: an unavailable grant endpoint must not leave upload
        // controls enabled from stale permissions or look like a valid empty
        // grant list. The backend independently rechecks every upload.
        managerUploadGrants = [];
        managerUploadGrantsError = _errorMessage(e);
      });
    }
  }

  bool _managerHasUploadGrantFor(Map<String,dynamic>? dataset) {
    if (!_requiresManagerUploadGrant) return false;
    if (dataset == null) return managerUploadGrants.isNotEmpty;
    final locationId = dataset['location_id']?.toString();
    return locationId != null && managerUploadGrants.any(
      (grant) => grant['location_id']?.toString() == locationId,
    );
  }

  Future<void> _grantManagerUpload() async {
    if (widget.readOnly || !_can('dataset.upload_grants.manage')) return;
    try {
      final scope = await _get('/v1/managed-datasets/upload-scope');
      final locations = ((scope as Map?)?['locations'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList();
      final managers = members.where((member) {
        final roleIds = (member['role_ids'] as List? ?? const []).map((e) => e.toString());
        return roleIds.contains('manager') && member['status']?.toString() == 'active'
            && member['principal_id'] != null;
      }).toList();
      if (locations.isEmpty || managers.isEmpty) {
        throw StateError('An active Manager and an authorized branch are required before granting upload access.');
      }
      String? locationId = locations.first['location_id']?.toString();
      String? managerId = managers.first['principal_id']?.toString();
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, setDialogState) =>
          AlertDialog(
            backgroundColor: const Color(0xFF0B1725),
            title: const Text('Grant Manager upload access', style: TextStyle(color: Colors.white)),
            content: SizedBox(width: 380, child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('This permits permanent original dataset uploads only within the selected branch. You can revoke it later.', style: TextStyle(color: TechColors.textMuted, fontSize: 11, height: 1.4)),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                isExpanded: true,
                  value: locationId,
                  dropdownColor: const Color(0xFF0B1725),
                  decoration: const InputDecoration(labelText: 'Branch'),
                  items: locations.map((location) => DropdownMenuItem(
                    value: location['location_id']?.toString(),
                    child: Text(location['location_name']?.toString() ?? 'Branch', overflow: TextOverflow.ellipsis),
                  )).toList(),
                  onChanged: (value) => setDialogState(() { locationId = value; }),
                ).withManagementGlass(),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                isExpanded: true,
                  value: managerId,
                  dropdownColor: const Color(0xFF0B1725),
                  decoration: const InputDecoration(labelText: 'Manager'),
                  items: managers.map((member) => DropdownMenuItem(
                    value: member['principal_id']?.toString(),
                    child: Text((member['employee_name'] ?? member['name'] ?? member['employee_id'] ?? member['principal_id']).toString(), overflow: TextOverflow.ellipsis),
                  )).toList(),
                  onChanged: (value) => setDialogState(() { managerId = value; }),
                ).withManagementGlass(),
              ],
            )),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('CANCEL')).withManagementGlass(radius: 24),
              FilledButton(onPressed: locationId == null || managerId == null
                ? null : () => Navigator.of(dialogContext).pop(true), child: const Text('GRANT ACCESS')).withManagementGlass(radius: 24),
            ],
          ),
        ),
      );
      if (confirmed != true || locationId == null || managerId == null) return;
      await _post('/v1/managed-datasets/upload-grants', {
        'manager_principal_id': managerId,
        'location_id': locationId,
      });
      _snack('Manager upload access granted for the selected branch.');
      await _loadManagerUploadGrants();
    } catch (e) {
      _snack(e, GlassToastType.error);
    }
  }

  Future<void> _revokeManagerUpload() async {
    if (widget.readOnly || !_can('dataset.upload_grants.manage')) return;
    try {
      final scope = await _get('/v1/managed-datasets/upload-scope');
      final locations = ((scope as Map?)?['locations'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList();
      if (locations.isEmpty) throw StateError('No branch is available within your authorization scope.');
      String? locationId = locations.first['location_id']?.toString();
      String? grantId;
      List<Map<String,dynamic>> grants = [];
      Future<void> refreshGrants() async {
        if (locationId == null) { grants = []; return; }
        final path = '/v1/managed-datasets/upload-grants?location_id=' + Uri.encodeQueryComponent(locationId!);
        final result = await _get(path);
        grants = ((result as Map?)?['grants'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String,dynamic>.from(e))
            .where((grant) => grant['status']?.toString() == 'active').toList();
        grantId = grants.isEmpty ? null : grants.first['grant_id']?.toString();
      }
      await refreshGrants();
      final selectedGrant = await showDialog<Map<String,String>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, setDialogState) =>
          AlertDialog(
            backgroundColor: const Color(0xFF0B1725),
            title: const Text('Revoke Manager upload access', style: TextStyle(color: Colors.white)),
            content: SizedBox(width: 380, child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                isExpanded: true,
                  value: locationId,
                  dropdownColor: const Color(0xFF0B1725),
                  decoration: const InputDecoration(labelText: 'Branch'),
                  items: locations.map((location) => DropdownMenuItem(
                    value: location['location_id']?.toString(),
                    child: Text(location['location_name']?.toString() ?? 'Branch', overflow: TextOverflow.ellipsis),
                  )).toList(),
                  onChanged: (value) async {
                    locationId = value;
                    await refreshGrants();
                    setDialogState(() {});
                  },
                ).withManagementGlass(),
                const SizedBox(height: 10),
                if (grants.isEmpty)
                  const Text('No active Manager upload grants exist for this branch.', style: TextStyle(color: TechColors.textMuted, fontSize: 11))
                else
                  DropdownButtonFormField<String>(
                isExpanded: true,
                    value: grantId,
                    dropdownColor: const Color(0xFF0B1725),
                    decoration: const InputDecoration(labelText: 'Manager grant'),
                    items: grants.map((grant) {
                      final matching = members.where((m) => m['principal_id']?.toString() == grant['manager_principal_id']?.toString());
                      final member = matching.isEmpty ? null : matching.first;
                      final name = member?['employee_name'] ?? member?['name'] ?? grant['manager_principal_id'];
                      return DropdownMenuItem(value: grant['grant_id']?.toString(), child: Text(name.toString(), overflow: TextOverflow.ellipsis));
                    }).toList(),
                    onChanged: (value) => setDialogState(() { grantId = value; }),
                  ).withManagementGlass(),
              ],
            )),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('CANCEL')).withManagementGlass(radius: 24),
              FilledButton(
                onPressed: grantId == null ? null : () => Navigator.of(dialogContext).pop({'grant_id': grantId!, 'location_id': locationId!}),
                child: const Text('REVOKE ACCESS'),
              ).withManagementGlass(radius: 24),
            ],
          ),
        ),
      );
      if (selectedGrant == null) return;
      final headers = await _headers();
      final response = await http.delete(
        Uri.parse(insightFlowBackendBaseUrl + '/v1/managed-datasets/upload-grants/' + Uri.encodeComponent(selectedGrant['grant_id']!)),
        headers: headers,
      ).timeout(const Duration(seconds: 45));
      dynamic body; try { body = jsonDecode(response.body); } catch (_) {}
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError(body is Map && body['detail'] != null ? body['detail'].toString() : 'Manager upload grant revocation was rejected.');
      }
      _snack('Manager upload access revoked.');
      await _loadManagerUploadGrants();
    } catch (e) {
      _snack(e, GlassToastType.error);
    }
  }

  Future<void> _loadProposals([int? generation]) async {
    final expectedGeneration = generation ?? _loadGeneration;
    if (expectedGeneration != _loadGeneration || !mounted) return;
    if (!_can('dataset.proposal.submit') && !_can('dataset.proposal.review')) {
      setState(() { proposals = []; proposalsError = null; });
      return;
    }
    try {
      final result = await _get('/v1/managed-datasets/proposals');
      final items = ((result as Map?)?['proposals'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList();
      if (mounted && expectedGeneration == _loadGeneration) setState(() { proposals = items; proposalsError = null; });
    } catch (e) {
      if (mounted && expectedGeneration == _loadGeneration) setState(() { proposalsError = e.toString().replaceFirst('Bad state: ', ''); });
    }
  }

  Future<void> _submitProposal(String datasetId) async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: managedFileTypes,
        withData: true,
      );
      if (picked == null || picked.files.isEmpty || picked.files.single.bytes == null) {
        return;
      }
      if (!mounted) return;
      final file = await prepareManagedFile(context, picked.files.single);
      if (file == null || !mounted) return;
      if (file.size > 100 * 1024 * 1024) {
        throw StateError('This CSV exceeds the 100 MB managed-dataset upload limit.');
      }
      final request = http.MultipartRequest(
        'POST',
        Uri.parse(
          insightFlowBackendBaseUrl +
              '/v1/managed-datasets/' +
              Uri.encodeComponent(datasetId) +
              '/proposals',
        ),
      );
      request.headers.addAll(await _headers());
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          file.bytes!,
          filename: file.name,
        ),
      );
      final response = await request.send().timeout(const Duration(minutes: 5));
      final body = await response.stream.bytesToString();
      dynamic decoded;
      try {
        decoded = jsonDecode(body);
      } catch (_) {}
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError(
          decoded is Map && decoded['detail'] != null
              ? decoded['detail'].toString()
              : 'Proposal submission was rejected.',
        );
      }
      _snack('Dataset proposal submitted for Branch Head review.');
      await _loadProposals();
    } catch (e) {
      _snack(e, GlassToastType.error);
    }
  }

  Future<void> _decideProposal(String proposalId, bool approve) async {
    final controller = TextEditingController();
    final note = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      backgroundColor: const Color(0xFF0B1725),
      title: Text(approve ? 'Approve dataset proposal?' : 'Reject dataset proposal?', style: const TextStyle(color: Colors.white)),
      content: TextField(controller: controller, maxLength: 1000, maxLines: 3,
        style: const TextStyle(color: Colors.white),
        decoration: const InputDecoration(labelText: 'Decision note (optional)', labelStyle: TextStyle(color: Color(0xFF9DBDDC)))),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')).withManagementGlass(radius: 24),
        TextButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: Text(approve ? 'APPROVE' : 'REJECT')).withManagementGlass(radius: 24)],
    ));
    controller.dispose();
    if (note == null) return;
    try {
      await _post('/v1/managed-datasets/proposals/' + Uri.encodeComponent(proposalId) + '/decision', {'approve': approve, 'decision_note': note});
      _snack(approve ? 'Proposal approved and published.' : 'Proposal rejected.');
      await _loadProposals();
      await _load();
    } catch (e) { _snack(e, GlassToastType.error); }
  }

  final _actionsAnchor = GlobalKey();
  final _previewAnchor = GlobalKey();
  (String, bool)? _pendingSwipe;

  void openDataset(String id, {required bool preview}) {
    if (loading) {
      _pendingSwipe = (id, preview);
      return;
    }
    final item = datasets.where((d) => d['dataset_id'] == id).firstOrNull;
    if (item == null) return;
    _selectDatasetPanel(true);
    unawaited(_select(item));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || selected?['dataset_id'] != id) return;
      final anchor = preview && canViewOriginal ? _previewAnchor : _actionsAnchor;
      final target = anchor.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(target, duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero : const Duration(milliseconds:260), curve:Curves.easeOut);
      }
    });
  }

  Future<void> _select(Map<String,dynamic> d, {DatasetPreviewRead? preview}) async {
    final id = d['dataset_id']?.toString();
    if (id == null || id.isEmpty || !mounted) return;
    ++_selectionGeneration;
    RefreshNavigation.write('dataset_selection', id);
    setState(() {
      selected = d;
      profile = null;
      rows = [];
      offset = 0;
      rowsLoading = canViewOriginal;
      rowsError = null;
    });
    if (!canViewOriginal) return;
    await _loadRows(preview: preview);
  }

  Future<void> _loadRows({DatasetPreviewRead? preview}) async {
    final id = selected?['dataset_id']?.toString();
    if (id == null || id.isEmpty || !mounted || !canViewOriginal) return;
    final generation = ++_rowsGeneration;
    final selection = _selectionGeneration;
    final requestedOffset = offset;
    final profileVersion = profile?['version_id']?.toString();
    final catalogVersion = selected?['current_version']?.toString();
    final versionId = profileVersion ?? (catalogVersion == '' ? null : catalogVersion);
    final scope = RefreshNavigation.scope;
    final workspace = insightFlowWorkspaceId;
    final path = '/v1/managed-datasets/' + Uri.encodeComponent(id);
    bool current() => mounted && generation == _rowsGeneration &&
        selection == _selectionGeneration && selected?['dataset_id']?.toString() == id &&
        requestedOffset == offset && profile?['version_id']?.toString() == profileVersion &&
        selected?['current_version']?.toString() == catalogVersion && canViewOriginal &&
        RefreshNavigation.scope == scope && insightFlowWorkspaceId == workspace;
    if (!rowsLoading || rowsError != null) setState(() { rowsLoading = true; rowsError = null; });
    try {
      final q = 'limit=' + pageSize.toString() + '&offset=' + requestedOffset.toString() +
          ((versionId == null || versionId.isEmpty) ? '' : '&version_id=' + Uri.encodeQueryComponent(versionId));
      Map? firstPage;
      if (preview != null && requestedOffset == 0 && preview.scope == scope &&
          preview.workspace == workspace) {
        firstPage = await preview.pageFor(
          datasetId: id, currentVersion: versionId, stillAuthorized: current,
        );
        if (!current()) return;
      }
      final page = firstPage ?? await _get(path + '/rows?' + q);
      if (!current()) return;
      if (page is! Map || page['dataset_id'] != id || page['rows'] is! List ||
          page['offset'] != requestedOffset || page['version_id'] == null ||
          (versionId != null && page['version_id'].toString() != versionId)) {
        throw StateError('Dataset preview changed. Please reopen the dataset.');
      }
      final version = page['version_id'].toString();
      var names = page['column_names'] ?? profile?['column_names'];
      if (names == null) {
        // Compatibility with an older server during a rolling deployment.
        final metadata = await _get(path + '/profile?preview_limit=1&version_id=' + Uri.encodeQueryComponent(version));
        if (!current()) return;
        if (metadata is Map && metadata['version_id']?.toString() == version) {
          names = metadata['column_names'];
        }
      }
      if (names is! List) throw StateError('Dataset columns unavailable. Please retry.');
      final loaded = (page['rows'] as List).whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList();
      setState(() {
        profile = {'column_names': names, 'row_count': page['row_count'], 'version_id': version};
        rows = loaded;
        rowsLoading = false;
      });
    } catch (e) {
      if (current()) setState(() { rowsLoading = false; rowsError = _errorMessage(e); });
    }
  }

  Future<void> _requestCopy(String datasetId) async {
    final operation = 'copy-request:$datasetId';
    if (!_pendingAccessOperations.add(operation)) return;
    if (mounted) setState(() {});
    try {
      await _post('/v1/authz/management/data-access/requests?dataset_id=' + Uri.encodeQueryComponent(datasetId), {});
      await _load();
      _snack('Copy request submitted to the Branch Head.');
    } catch (e) {
      _snack(e, GlassToastType.error);
    } finally {
      _pendingAccessOperations.remove(operation);
      if (mounted) setState(() {});
    }
  }

  Future<void> _decideRequest(String requestId, bool approve) async {
    final operation = 'copy-decision:$requestId';
    if (!_pendingAccessOperations.add(operation)) return;
    if (mounted) setState(() {});
    try {
      await _post('/v1/authz/management/data-access/requests/' + Uri.encodeQueryComponent(requestId) + '/decision?approve=' + approve.toString(), {});
      await _load();
      _snack(approve ? 'Copy request approved and assigned.' : 'Copy request rejected.');
    } catch (e) {
      _snack(e, GlassToastType.error);
    } finally {
      _pendingAccessOperations.remove(operation);
      if (mounted) setState(() {});
    }
  }

  bool get _canShareCopy => !widget.readOnly && !widget.memberView &&
      _can('dataset.authorize_copy') && selected?['status'] == 'ready';

  Future<void> _copyControls() async {
    final dataset = selected;
    final id = dataset?['dataset_id']?.toString() ?? '';
    if (dataset == null || id.isEmpty || widget.readOnly || widget.memberView ||
        dataset['copy_controls'] != true || _pendingAccessOperations.isNotEmpty) return;
    final path = '/v1/managed-datasets/' + Uri.encodeComponent(id) + '/copy-controls';
    final operation = 'copy-controls:$id';
    final workspace = insightFlowWorkspaceId;
    bool current() => mounted && selected?['dataset_id'] == id &&
        insightFlowWorkspaceId == workspace && !widget.readOnly;
    setState(() { _pendingAccessOperations.add(operation); });
    try {
      final response = await _post(path, {'workspace_id': workspace, 'kind': 'list'});
      if (!current()) return;
      final options = ((response as Map)['choices'] as List).whereType<Map>().toList();
      if (options.isEmpty) {
        _snack('No eligible team members for this dataset.', GlassToastType.info);
        return;
      }
      final chosen = await showDialog<Map>(context: context, builder: (dialog) => AlertDialog(
        title: const Text('Copy permissions'),
        content: SizedBox(width: 490, child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_name(dataset), style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('Each permission applies to one recipient on this dataset. The original stays protected.'),
          for (final kind in ['copy', 'delegate'])
            if (options.any((o) => o['kind'] == kind)) ...[
              const SizedBox(height: 16),
              Text(kind == 'copy' ? 'Copies you can manage' : 'Who can manage copies',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              for (final o in options.where((item) => item['kind'] == kind)) ...[
                const Divider(),
                ListTile(contentPadding: EdgeInsets.zero,
                  title: Text((kind == 'copy' ? o['member'] : o['name']).toString()),
                  subtitle: Text(kind == 'copy'
                      ? (o['active'] == true ? 'Assigned by you' : 'No copy assigned by you')
                      : 'For ${o["member"]}'),
                  trailing: OutlinedButton(
                    onPressed: () => Navigator.pop(dialog, o),
                    child: Text(o['active'] == true ? 'Revoke' : (kind == 'copy' ? 'Grant' : 'Authorize')),
                  ).withManagementGlass()).withManagementGlass(),
              ],
            ],
        ]))),
        actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Close')).withManagementGlass(radius: 24)],
      ));
      if (chosen == null || !current()) return;
      final delegate = chosen['kind'] == 'delegate';
      final allow = chosen['active'] != true;
      final member = chosen['member'].toString();
      final name = chosen['name'].toString();
      final message = delegate
          ? (allow ? 'Allow $name to grant and revoke working copies for $member? A Manager can also authorize a Team Lead if both people are approved.'
                   : 'Remove $name’s authority for $member? Dependent delegations and copies issued through them will also be revoked.')
          : (allow ? 'Assign a working copy to $member?' : 'Withdraw the working copy you assigned to $member?');
      final confirmed = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
        title: Text(_name(dataset)), content: Text(message), actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')).withManagementGlass(radius: 24),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(allow ? 'Confirm' : 'Confirm revoke')).withManagementGlass(radius: 24),
        ]));
      if (!current() || confirmed != true) return;
      final changed = await _post(path, {'workspace_id': workspace, 'kind': chosen['kind'],
        'delegate': chosen['delegate'], 'recipient': chosen['recipient'], 'allow': allow});
      if (changed is! Map || changed['success'] != true) throw StateError('Permission change was not confirmed.');
      if (current()) _snack(allow ? 'Permission granted for $member.' : 'Permission revoked for $member.');
    } catch (e) {
      if (mounted) _snack(e, GlassToastType.error);
    } finally {
      _pendingAccessOperations.remove(operation);
      if (mounted) setState(() {});
    }
  }

  Future<void> _manageCopyAccess() async {
    final dataset = selected;
    if (!_canShareCopy || dataset == null) return;
    final branch = dataset['location_id']?.toString() ?? '';
    if (branch.isEmpty) {
      _snack('Refresh the dataset to confirm its branch.', GlassToastType.warning);
      return;
    }
    final recipients = <String, String>{};
    for (final member in members) {
      final uid = member['uid']?.toString() ?? '';
      final employee = member['employee_id']?.toString() ?? '';
      final roles = (member['role_ids'] as List? ?? const []).whereType<String>().toSet();
      final locations = (member['location_ids'] as List? ?? const []).whereType<String>().toSet();
      if (uid.isEmpty || employee.isEmpty || member['status'] != 'active' ||
          roles.length != 1 || locations.length != 1 || !locations.contains(branch)) continue;
      final tier = resolveInsightFlowLandingRole(roles);
      if (tier != 'employee' && tier != 'team_lead') continue;
      recipients[uid] = '$employee · ${roles.single.replaceAll('_', ' ')}';
    }
    if (recipients.isEmpty) {
      _snack('No active Team Leads or analysts in this branch.', GlassToastType.info);
      return;
    }
    String? user;
    final grant = await showDialog<bool>(context: context, builder: (dialog) =>
      StatefulBuilder(builder: (context, update) => AlertDialog(
        title: const Text('Working-copy access'),
        content: SizedBox(width: 400, child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_name(dataset)),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(isExpanded: true,
            decoration: const InputDecoration(labelText: 'Choose a team member'),
            items: recipients.entries.map((entry) => DropdownMenuItem<String>(
              value: entry.key, child: Text(entry.value, overflow: TextOverflow.ellipsis))).toList(),
            onChanged: (value) => update(() => user = value)).withManagementGlass(),
          const SizedBox(height: 16),
          const Text('Grant assigns a working copy of the current version. Revoke removes this direct assignment. The original stays protected.'),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Cancel')).withManagementGlass(radius: 24),
          OutlinedButton(onPressed: user == null ? null : () => Navigator.pop(dialog, false), child: const Text('Revoke')).withManagementGlass(),
          FilledButton(onPressed: user == null ? null : () => Navigator.pop(dialog, true), child: const Text('Grant')).withManagementGlass(radius: 24),
        ],
      )));
    if (!mounted || grant == null || user == null || !_canShareCopy ||
        selected?['dataset_id'] != dataset['dataset_id'] || selected?['location_id'] != branch) return;
    await _grant(user!, grant ? const ['dataset.create_working_copy'] : const <String>[]);
  }

  Future<void> _grant(String uid, List<String> permissions) async {
    final id = selected?['dataset_id']?.toString();
    if (id == null || id.isEmpty) return;
    final operation = 'grant:$id:$uid';
    if (!_pendingAccessOperations.add(operation)) return;
    if (mounted) setState(() {});
    try {
      final result = await _post('/v1/authz/datasets/grants', {'workspace_id': insightFlowWorkspaceId, 'dataset_id': id, 'target_uid': uid, 'permissions': permissions});
      if (result is! Map || result['success'] != true) throw StateError('The server did not confirm the permission change.');
      // A direct assignment changes the recipient's copy, not this original.
      // The next permissions dialog obtains live state from the server.
      if (!mounted || selected?['dataset_id']?.toString() != id) return;
      _snack(permissions.isEmpty ? 'Dataset access revoked.' : 'Dataset access updated.');
    } catch (e) {
      _snack(e, GlassToastType.error);
    } finally {
      _pendingAccessOperations.remove(operation);
      if (mounted) setState(() {});
    }
  }

  Future<void> _originalDownloads() async {
    final item = selected;
    final id = item?['dataset_id']?.toString() ?? '';
    final version = item?['current_version']?.toString() ?? '';
    if (item == null || id.isEmpty || version.isEmpty || !canViewOriginal ||
        widget.memberView || widget.readOnly || _pendingAccessOperations.isNotEmpty) return;
    final scope = RefreshNavigation.scope;
    final workspace = insightFlowWorkspaceId;
    final selection = _selectionGeneration;
    bool current() => mounted && selection == _selectionGeneration &&
        selected?['dataset_id'] == id && selected?['current_version'] == version &&
        scope == RefreshNavigation.scope && workspace == insightFlowWorkspaceId && canViewOriginal;
    final path = '/v1/managed-datasets/' + Uri.encodeComponent(id) + '/copy-controls';
    final operation = 'original-export:$id';
    setState(() { _pendingAccessOperations.add(operation); });
    try {
      final response = await _post(path, {'workspace_id': workspace, 'version': version, 'kind': 'download_list'});
      if (!current() || !mounted) return;
      final review = (response as Map)['review'] == true;
      final choices = (response['choices'] as List).whereType<Map>().toList();
      if (choices.isEmpty) { _snack('No active Managers in this branch.', GlassToastType.info); return; }
      final result = await showDialog<Map<String, dynamic>>(context: context, builder: (dialog) {
        Widget decision(Map row, String label, String action) => OutlinedButton(
          onPressed: () => Navigator.pop(dialog, <String, dynamic>{'row': row, 'action': action}),
          child: Text(label),
        ).withManagementGlass();
        return AlertDialog(
          title: Text(review ? 'Manager download approvals' : 'Download original CSV'),
          content: SizedBox(width: 440, child: SingleChildScrollView(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(_name(item), style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('Branch Head approval applies to this version only. It ends when revoked or when the file is replaced.'),
              for (final row in choices) ...[
                const Divider(height: 24),
                Text((review ? row['member'].toString() + ' · ' : '') +
                    (row['status'] == 'approved' ? 'Approved' : row['status'] == 'pending' ? 'Awaiting approval' : 'No active request')),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 6, children: [
                  if (review && row['status'] == 'pending') ...[
                    decision(row, 'Approve', 'download_approve'),
                    decision(row, 'Deny', 'download_deny'),
                  ],
                  if (review && row['status'] == 'approved') decision(row, 'Revoke', 'download_revoke'),
                  if (!review && row['status'] == 'blocked') decision(row, 'Request approval', 'download_request'),
                  if (!review && row['status'] == 'approved') decision(row, 'Download CSV', 'save'),
                ]),
              ],
            ],
          ))),
          actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Close')).withManagementGlass(radius: 24)],
        );
      });
      if (result == null || !current() || !mounted) return;
      final action = result['action'] as String;
      if (action == 'save') { await _download(); return; }
      final row = result['row'] as Map;
      const messages = {'download_request': 'Request sent to the Branch Head.',
        'download_approve': 'Original download approved.', 'download_deny': 'Request denied.',
        'download_revoke': 'Original download revoked.'};
      final changed = await _post(path, {'workspace_id': workspace, 'version': version,
        'kind': action, 'recipient': row['recipient']});
      if (changed is! Map || changed['success'] != true) throw StateError('Download change was not confirmed.');
      if (current()) _snack(messages[action]!);
    } catch (e) {
      if (current()) _snack(e, GlassToastType.error);
    } finally {
      _pendingAccessOperations.remove(operation);
      if (mounted) setState(() {});
    }
  }

  // Backend authorization remains the source of truth; download surfaces its safe HTTP detail.
  Future<void> _download() async {
    final id = selected?['dataset_id']?.toString();
    if (id == null || !canViewOriginal) return;
    final selection = _selectionGeneration;
    final scope = RefreshNavigation.scope;
    final workspace = insightFlowWorkspaceId;
    try {
      final v = profile?['version_id']?.toString() ?? selected?['current_version']?.toString();
      var path = '/v1/managed-datasets/' + id + '/download';
      if (v != null && v.isNotEmpty) path += '?version_id=' + Uri.encodeQueryComponent(v);
      final r = await http.get(Uri.parse(insightFlowBackendBaseUrl + path), headers: await _headers()).timeout(const Duration(minutes: 2));
      if (r.statusCode != 200) {
        dynamic decoded;
        try { decoded = jsonDecode(r.body); } catch (_) {}
        late final String detail;
        if (decoded is Map && decoded['detail'] != null) {
          detail = decoded['detail'].toString();
        } else {
          switch (r.statusCode) {
            case 401:
              detail = 'Authentication required.';
              break;
            case 403:
              detail = 'Permission denied for this resource.';
              break;
            case 404:
              detail = 'Dataset version not found.';
              break;
            case 409:
              detail = 'Workspace context conflict.';
              break;
            default:
              detail = 'Managed dataset operation failed.';
              break;
          }
        }
        throw StateError(detail);
      }
      if (!mounted || selection != _selectionGeneration || !canViewOriginal ||
          selected?['dataset_id'] != id || scope != RefreshNavigation.scope ||
          workspace != insightFlowWorkspaceId) return;
      var filename = _name(selected!);
      if (!filename.toLowerCase().endsWith('.csv')) filename += '.csv';
      await FilePicker.platform.saveFile(dialogTitle: 'Save managed dataset', fileName: filename, bytes: r.bodyBytes);
    } catch (e) { _snack(e, GlassToastType.error); }
  }

  List<List<String>> _previewCsvRows(Uint8List bytes) {
    // Decode just the header and ten nonblank rows, even for a 100 MB file.
    final lines = datasetPreviewLines(bytes);
    final rows = <List<String>>[];
    for (final line in lines) {
      final values = <String>[];
      final buffer = StringBuffer();
      var quoted = false;
      for (var i = 0; i < line.length; i++) {
        final character = line[i];
        if (character == '"') {
          if (quoted && i + 1 < line.length && line[i + 1] == '"') {
            buffer.write('"');
            i++;
          } else {
            quoted = !quoted;
          }
        } else if (character == ',' && !quoted) {
          values.add(buffer.toString().trim());
          buffer.clear();
        } else {
          buffer.write(character);
        }
      }
      values.add(buffer.toString().trim());
      rows.add(values);
    }
    return rows;
  }

  Future<String?> _promptDatasetName(String suggestedName, List<List<String>> previewRows) async {
    final controller = TextEditingController(text: suggestedName);
    try {
      return await showDialog<String>(
        context: context,
        builder: (dialogContext) {
          final viewport = MediaQuery.sizeOf(dialogContext);
          return Dialog(
            backgroundColor: const Color(0xFF0B0D12),
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: Color(0xFF2B3344)),
            ),
            child: SizedBox(
              width: (viewport.width - 32).clamp(0.0, 880.0),
              height: (viewport.height - 32).clamp(0.0, 600.0),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 16, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Name this dataset',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: controller,
                      autofocus: viewport.width >= 600,
                      maxLength: 255,
                      textInputAction: TextInputAction.done,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: const InputDecoration(
                        labelText: 'Dataset name',
                        hintText: 'e.g. Retail Sales 2026',
                        counterText: '',
                      ),
                      onSubmitted: (value) {
                        final name = value.trim();
                        if (name.isNotEmpty) {
                          Navigator.of(dialogContext).pop(name);
                        }
                      },
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Preview',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Text(
                          'First 10 rows',
                          style: TextStyle(
                            color: TechColors.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: UploadPreviewTable(rows: previewRows).withManagementGlass(radius: 8),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.end,
                      runSpacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          child: const Text('Cancel'),
                        ).withManagementGlass(radius: 24),
                        const SizedBox(width: 10),
                        ContinueUploadButton(
                          onPressed: () {
                            final name = controller.text.trim();
                            if (name.isNotEmpty) {
                              Navigator.of(dialogContext).pop(name);
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    } finally {
      controller.dispose();
    }
  }

  Future<String?> _confirmDatasetReplacement(List conflicts) async {
    final hasCrossBranchConflict = conflicts.whereType<Map>().any((raw) {
      final reasons = raw['reasons'] is List
          ? (raw['reasons'] as List).map((value) => value.toString()).toSet()
          : <String>{};
      return raw['code'] == 'content_outside_branch' ||
          reasons.contains('content_outside_branch');
    });
    final hasUploadInProgress = conflicts.whereType<Map>().any((raw) {
      final reasons = raw['reasons'] is List
          ? (raw['reasons'] as List).map((value) => value.toString()).toSet()
          : <String>{};
      return raw['code'] == 'upload_in_progress' ||
          reasons.contains('upload_in_progress');
    });
    final hasPendingProposal = conflicts.whereType<Map>().any((raw) {
      final reasons = raw['reasons'] is List
          ? (raw['reasons'] as List).map((value) => value.toString()).toSet()
          : <String>{};
      return raw['code'] == 'proposal_pending' ||
          reasons.contains('proposal_pending');
    });
    final visibleConflictIds = <String>{
      for (final raw in conflicts.whereType<Map>())
        if ((raw['dataset_id']?.toString() ?? '').trim().isNotEmpty)
          raw['dataset_id'].toString(),
    };
    if (hasCrossBranchConflict ||
        hasUploadInProgress ||
        hasPendingProposal ||
        visibleConflictIds.length != 1) {
      final message = hasCrossBranchConflict
          ? 'This CSV already exists in another branch. To protect branch data, InsightFlow cannot show or replace that dataset here. This upload is blocked.'
          : hasUploadInProgress
              ? 'An upload for this dataset is still processing. Nothing has been replaced. Wait for it to finish, or try again after InsightFlow marks an interrupted upload as failed.'
              : hasPendingProposal
                  ? 'A new dataset with this name is already awaiting Branch Head review. Do not upload it again. Wait for the proposal decision or ask the Branch Head to resolve it.'
                  : 'This upload matches more than one existing dataset. A single replacement could update the wrong data, so nothing has been changed. Use a different dataset name or resolve the other duplicate first.';
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: const Color(0xFF0B1725),
          title: const Text('Cannot safely replace this dataset', style: TextStyle(color: Colors.white)),
          content: Text(message, style: const TextStyle(color: TechColors.textMuted, fontSize: 12, height: 1.45)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('CLOSE'),
            ).withManagementGlass(radius: 24),
          ],
        ),
      );
      return null;
    }

    String? selectedId;
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF0B1725),
          title: const Text('Duplicate dataset found', style: TextStyle(color: Colors.white)),
          content: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'This upload matches an existing dataset name or CSV content. Select the existing dataset, then explicitly confirm replacement. Nothing will change if you cancel.',
                  style: TextStyle(color: TechColors.textMuted, fontSize: 11, height: 1.4),
                ),
                const SizedBox(height: 10),
                ...conflicts.whereType<Map>().map((raw) {
                  final item = Map<String, dynamic>.from(raw);
                  final id = item['dataset_id']?.toString() ?? '';
                  final rawReasons = item['reasons'] is List
                      ? (item['reasons'] as List).map((value) => value.toString()).toList()
                      : [item['reason']?.toString() ?? 'duplicate'];
                  final labels = <String>[
                    if (rawReasons.contains('name')) 'Dataset name already exists',
                    if (rawReasons.contains('content')) 'Identical CSV content found',
                  ];
                  final selected = selectedId == id;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Radio<String>(
                      value: id,
                      groupValue: selectedId,
                      onChanged: id.isEmpty
                          ? null
                          : (value) => setDialogState(() => selectedId = value),
                    ),
                    title: Text(
                      item['dataset_name']?.toString() ?? 'Existing dataset',
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                    subtitle: Text(
                      labels.isEmpty ? 'Duplicate dataset' : labels.join(' · '),
                      style: const TextStyle(color: TechColors.textMuted, fontSize: 10),
                    ),
                    selected: selected,
                    onTap: id.isEmpty
                        ? null
                        : () => setDialogState(() => selectedId = id),
                  ).withManagementGlass();
                }),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('CANCEL'),
            ).withManagementGlass(radius: 24),
            FilledButton(
              onPressed: selectedId == null
                  ? null
                  : () => Navigator.of(dialogContext).pop(selectedId),
              child: const Text('REPLACE DATASET'),
            ).withManagementGlass(radius: 24),
          ],
        ),
      ),
    );
  }

  Future<dynamic> _loadUploadScopeSafely() async {
    try {
      return await _get('/v1/managed-datasets/upload-scope');
    } catch (error) {
      // The name prompt may be cancelled while this request is running.
      // Return failures as values so an abandoned prefetch is not unhandled.
      return error;
    }
  }

  Future<void> _upload({String? datasetId}) async {
    if (_uploading) return;
    _uploading = true;
    _uploadStatus = 'Preparing upload…';
    _pendingFilename = null;
    if (mounted) setState(() {});
    DialogRoute<bool>? uploadDialogRoute;
    var uploadAgain = false;
    try {
      // Keep the native/browser file picker immediate; ask for the dataset
      // label before resolving remote scope or starting the upload.
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: managedFileTypes,
        withData: true,
      );
      if (picked == null || picked.files.isEmpty || picked.files.single.bytes == null) {
        return;
      }
      if (!mounted) return;
      final pickedFile = picked.files.single;
      String? datasetName;
      if (pickedFile.extension?.toLowerCase() == 'xlsx') {
        setState(() {
          _pendingFilename = pickedFile.name;
          _uploadStatus = 'Reading Excel worksheet…';
        });
      }
      final file = await prepareManagedFile(context, pickedFile,
        onPreview: datasetId != null ? null : (rows) async {
          if (!mounted) return false;
          final suggested = pickedFile.name.replaceFirst(RegExp(r'\.xlsx$', caseSensitive: false), '').trim();
          datasetName = await _promptDatasetName(suggested, rows);
          if (datasetName == null || !mounted) return false;
          setState(() => _uploadStatus = 'Preparing the remaining Excel rows…');
          return true;
        },
      );
      if (file == null || !mounted) return;
      _pendingFilename = file.name;
      if (file.size > 100 * 1024 * 1024) {
        throw StateError('This CSV exceeds the 100 MB managed-dataset upload limit.');
      }
      // Start the full-file digest while the name and branch are being chosen.
      // Cancellation can leave the future unawaited. Awaiting it below still
      // propagates any error and prevents uploading an unchecked file.
      final fingerprint = datasetFingerprint(file.bytes!)..ignore();
      // Resolve the branch list while the user is naming the CSV so the
      // network lookup does not add another wait before duplicate checking.
      final uploadScopeFuture = datasetId == null
          ? _loadUploadScopeSafely()
          : null;
      if (datasetId == null && datasetName == null) {
        final suggestedName = file.name
            .replaceFirst(RegExp(r'\.csv$', caseSensitive: false), '')
            .trim();
        datasetName = await _promptDatasetName(suggestedName, _previewCsvRows(file.bytes!));
        if (datasetName == null || !mounted) return;
      }

      String? uploadLocationId;
      if (datasetId == null) {
        final scopeResult = await uploadScopeFuture!;
        if (scopeResult is Exception) throw scopeResult;
        if (scopeResult is Error) throw scopeResult;
        final scope = scopeResult;
        final locations = ((scope as Map?)?['locations'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        if (locations.isEmpty) {
          throw StateError('No branch is authorized for original dataset uploads.');
        }
        if (_can('dataset.upload.direct') && locations.length != 1) {
          throw StateError('Your Branch Head account must resolve to exactly one assigned branch. Upload is blocked until the branch assignment is corrected.');
        }
        if (locations.length == 1) {
          uploadLocationId = locations.single['location_id']?.toString();
        } else {
          uploadLocationId = await showDialog<String>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              backgroundColor: const Color(0xFF0B1725),
              title: const Text(
                'Choose upload branch',
                style: TextStyle(color: Colors.white),
              ),
              content: SizedBox(
                width: 360,
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final location in locations)
                      ListTile(
                        title: Text(
                          location['location_name']?.toString() ?? 'Branch',
                          style: const TextStyle(color: Colors.white),
                        ),
                        subtitle: Text(
                          location['location_id']?.toString() ?? '',
                          style: const TextStyle(
                            color: TechColors.textMuted,
                            fontSize: 10,
                          ),
                        ),
                        onTap: () => Navigator.of(dialogContext)
                            .pop(location['location_id']?.toString()),
                      ).withManagementGlass(),
                  ],
                ),
              ),
            ),
          );
          if (uploadLocationId == null) return;
        }
      } else if (_requiresManagerUploadGrant &&
          !_managerHasUploadGrantFor(selected)) {
        throw StateError(
          'A current upload grant for this exact branch is required.',
        );
      }

      // Hash locally and ask the backend about duplicates BEFORE sending
      // the CSV bytes. This is the fast path that makes the alert appear
      // without waiting for a potentially large multipart upload.
      final fileSha256 = await fingerprint;
      final preflightBody = <String, dynamic>{
        'file_sha256': fileSha256,
        if (datasetName != null) 'dataset_name': datasetName,
        if (datasetId != null) 'dataset_id': datasetId,
      };
      final uploadHeaders = await _headers();
      if (uploadLocationId != null) {
        uploadHeaders['X-InsightFlow-Location-ID'] = uploadLocationId;
      }
      final preflight = await _post(
        '/v1/managed-datasets/duplicate-check',
        preflightBody,
        headersOverride: uploadHeaders,
      );
      final conflicts = (preflight is Map && preflight['conflicts'] is List)
          ? preflight['conflicts'] as List
          : const <dynamic>[];
      String? preflightReplaceId;
      var preflightConfirmDuplicate = false;
      if (conflicts.isNotEmpty) {
        final selectedConflictId = await _confirmDatasetReplacement(conflicts);
        if (selectedConflictId == null || !mounted) return;
        if (datasetId == null) {
          preflightReplaceId = selectedConflictId;
        } else {
          if (selectedConflictId != datasetId) {
            throw StateError('The duplicate confirmation did not match the selected dataset.');
          }
          preflightConfirmDuplicate = true;
        }
      }

      if (!mounted) return;
      _cancelUploadRequested = false;
      _uploadProgress = 0;
      final start = Completer<bool>();
      StateSetter? updateUploadDialog;
      final route = DialogRoute<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) {
            updateUploadDialog = setDialogState;
            return DatasetUploadDialog(
              filename: file.name,
              bytes: file.size,
              progress: start.isCompleted ? _uploadProgress : null,
              onStart: () {
                if (start.isCompleted) return;
                setDialogState(() => start.complete(true));
              },
              onCancel: () {
                if (start.isCompleted) {
                  _cancelUploadRequested = true;
                  _activeUploadClient?.close();
                }
                Navigator.of(dialogContext).pop(false);
              },
              onAgain: () => Navigator.of(dialogContext).pop(true),
            );
          },
        ),
      );
      uploadDialogRoute = route;
      unawaited(Navigator.of(context, rootNavigator: true).push(route).then((_) {
        updateUploadDialog = null;
        if (!start.isCompleted) start.complete(false);
      }));
      if (!await start.future || !mounted || _cancelUploadRequested) return;
      setState(() => _uploadStatus = 'Sending CSV and waiting for storage confirmation…');
      final uploadClient = http.Client();
      _activeUploadClient = uploadClient;
      final reservation = await _post('/v1/managed-datasets/oracle/uploads',
          {'size': file.size}, headersOverride: uploadHeaders);
      if (_cancelUploadRequested || !mounted) return;
      final partBytes = reservation['part_bytes'] as int;
      final urls = (reservation['urls'] as List).cast<String>();
      final uploadId = reservation['upload_id'] as String;
      if (partBytes <= 0 || urls.length != (file.size / partBytes).ceil()) {
        throw StateError('The server returned an invalid Oracle upload reservation.');
      }
      var stored = 0;
      const parallelism = 3;
      const maxAttempts = 3;
      for (var batchStart = 0; batchStart < urls.length; batchStart += parallelism) {
        if (_cancelUploadRequested || !mounted) return;
        final batchEnd = (batchStart + parallelism).clamp(0, urls.length).toInt();
        final batch = <Future<void>>[];
        for (var index = batchStart; index < batchEnd; index++) {
          batch.add(() async {
            final start = index * partBytes;
            final end = (start + partBytes).clamp(0, file.size).toInt();
            final part = Uint8List.sublistView(file.bytes!, start, end);
            final uri = Uri.parse(urls[index]);
            if (uri.scheme != 'https' ||
                !uri.host.endsWith('.compat.objectstorage.ap-mumbai-1.oraclecloud.com')) {
              throw StateError('The upload destination is invalid.');
            }
            Object? lastError;
            for (var attempt = 1; attempt <= maxAttempts; attempt++) {
              try {
                final receipt = await uploadClient.put(uri, body: part)
                    .timeout(const Duration(minutes: 5));
                if (receipt.statusCode < 200 || receipt.statusCode >= 300) {
                  throw StateError('Oracle did not accept file part ${index + 1} (HTTP ${receipt.statusCode}).');
                }
                lastError = null;
                break;
              } catch (error) {
                lastError = error;
                if (attempt < maxAttempts && !_cancelUploadRequested) {
                  await Future<void>.delayed(Duration(milliseconds: 500 * attempt));
                }
              }
            }
            if (lastError != null) throw lastError;
            if (_cancelUploadRequested || !mounted) return;
            stored += part.length;
            _uploadProgress = (stored / file.size).clamp(0.0, 0.99).toDouble();
            setState(() {
              _uploadStatus = stored == file.size
                  ? 'File parts received. Verifying the dataset…'
                  : 'Oracle received ${(stored * 100 ~/ file.size)}% of the CSV';
            });
            updateUploadDialog?.call(() {});
          }());
        }
        await Future.wait(batch);
      }
      if (_cancelUploadRequested || !mounted) return;
      Future<http.StreamedResponse> sendUpload({String? replaceId, bool confirmDuplicate = false}) {
        final request = http.Request('POST', Uri.parse(
            '$insightFlowBackendBaseUrl/v1/managed-datasets/oracle/uploads/$uploadId/complete'));
        request.headers.addAll({...uploadHeaders, 'Content-Type': 'application/json'});
        request.body = jsonEncode({
          'filename': file.name,
          if (datasetName != null) 'dataset_name': datasetName,
          if (datasetId != null) 'dataset_id': datasetId,
          if (replaceId != null) 'replace_dataset_id': replaceId,
          'confirm_duplicate': confirmDuplicate,
        });
        return uploadClient.send(request).timeout(const Duration(minutes: 10));
      }

      var response = await sendUpload(
        replaceId: preflightReplaceId,
        confirmDuplicate: preflightConfirmDuplicate,
      );
      // Keep the upload endpoint's 409 handling as a race-condition fallback:
      // another user may upload the same file after preflight but before us.
      if (response.statusCode == 409) {
        final body = await response.stream.bytesToString().timeout(const Duration(seconds: 45));
        dynamic decoded;
        try { decoded = jsonDecode(body); } catch (_) {}
        final detail = decoded is Map ? decoded['detail'] : null;
        final conflicts = detail is Map && detail['conflicts'] is List
            ? detail['conflicts'] as List
            : const [];
        if (conflicts.isEmpty) throw StateError('A duplicate dataset was found, but its details could not be loaded.');
        final selectedConflictId = await _confirmDatasetReplacement(conflicts);
        if (selectedConflictId == null || !mounted) return;
        // A confirmed replacement starts another server request.
        _uploadStatus = 'Sending CSV and waiting for storage confirmation…';
        if (mounted) setState(() {});
        updateUploadDialog?.call(() {});
        if (datasetId == null) {
          response = await sendUpload(replaceId: selectedConflictId);
        } else {
          if (selectedConflictId != datasetId) {
            throw StateError('The duplicate confirmation did not match the selected dataset.');
          }
          response = await sendUpload(confirmDuplicate: true);
        }
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final body = await response.stream.bytesToString().timeout(const Duration(seconds: 45));
        dynamic decoded;
        try { decoded = jsonDecode(body); } catch (_) {}
        throw StateError(
          decoded is Map && decoded['detail'] != null
              ? decoded['detail'].toString()
              : 'Dataset import was rejected.',
        );
      }
      final successBody = await response.stream.bytesToString().timeout(const Duration(seconds: 45));
      dynamic successDecoded;
      try { successDecoded = jsonDecode(successBody); } catch (_) {}
      if (successDecoded is! Map || successDecoded['dataset'] is! Map) {
        throw StateError('The server did not confirm a published dataset.');
      }
      final datasetResult = Map<String, dynamic>.from(successDecoded['dataset']);
      final datasetStatus = (datasetResult['status'] ?? '').toString().toLowerCase();
      if (datasetStatus != 'ready') {
        throw StateError(
          'The CSV is not ready for use yet. Current status: '
          '${datasetStatus.isEmpty ? 'unknown' : datasetStatus}.',
        );
      }
      final uploadedDatasetId = datasetResult['dataset_id']?.toString();
      if (!mounted) return;
      setState(() { _uploadProgress = 0.99; _uploadStatus = 'Verifying the saved dataset in the library…'; });
      updateUploadDialog?.call(() {});
      final refreshed = await _loadAllAuthorizedDatasets();
      if (!mounted) return;
      final refreshedDatasets = refreshed['datasets'] as List? ?? const [];
      if (uploadedDatasetId == null ||
          !refreshedDatasets.whereType<Map>().any((item) =>
              item['dataset_id']?.toString() == uploadedDatasetId &&
              item['status'] == 'ready' &&
              item['current_version'] != null &&
              item['current_version'] == datasetResult['current_version'])) {
        throw StateError(
          'The server marked the CSV READY, but the refreshed dataset list did not confirm it. Use REFRESH before attempting another upload.',
        );
      }
      setState(() { _uploadProgress = 1; _uploadStatus = 'Dataset ready'; });
      updateUploadDialog?.call(() {});
      await _load();
      if (!mounted) return;
      uploadAgain = await route.popped.timeout(
        const Duration(seconds: 1), onTimeout: () => false,
      ) == true;
      if (!mounted) return;
      if (datasetResult['content_unchanged'] == true) {
        _snack('Identical CSV already exists. The existing dataset was kept; no duplicate data was uploaded.', GlassToastType.info);
      } else {
        showParticleFeedback(context);
        _snack(
          datasetId == null
              ? 'Managed dataset imported. Verified in dataset list.'
              : 'New dataset version imported and verified.',
        );
      }
    } catch (e) {
      if (_cancelUploadRequested) {
        _snack('Previous upload was cancelled before confirmation. Refresh the dataset list, then retry when ready.', GlassToastType.warning);
      } else if (e is TimeoutException || e is http.ClientException) {
        _snack('Previous upload failed because the connection ended before confirmation. Refresh the dataset list, then retry; the incomplete upload will be cleaned up automatically.', GlassToastType.error);
      } else {
        _snack('Previous upload failed: $e Refresh the dataset list, then retry when ready.', GlassToastType.error);
      }
    } finally {
      _activeUploadClient?.close();
      _activeUploadClient = null;
      final route = uploadDialogRoute;
      if (route != null && route.isActive) {
        route.navigator?.removeRoute(route);
      }
      if (mounted) {
        setState(() { _uploading = false; });
      } else {
        _uploading = false;
      }
    }
    if (uploadAgain && mounted) await _upload(datasetId: datasetId);
  }

  Future<void> _deleteDataset() async {
    final id = selected?['dataset_id']?.toString();
    if (id == null || id.isEmpty || _deletingDataset || !mounted) return;
    setState(() { _deletingDataset = true; });
    try {
      final response = await http.delete(
        Uri.parse(insightFlowBackendBaseUrl + '/v1/managed-datasets/' + Uri.encodeComponent(id)),
        headers: await _headers(),
      ).timeout(const Duration(seconds: 45));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        dynamic decoded;
        try { decoded = jsonDecode(response.body); } catch (_) {}
        throw StateError(_httpFailureMessage(response.statusCode, decoded, fallback: 'Dataset deletion was rejected.'));
      }
      if (!mounted) return;
      RefreshNavigation.write('dataset_selection', null);
      setState(() { selected = null; profile = null; rows = []; offset = 0; });
      await _load();
      _snack('Dataset deleted.');
    } catch (e) {
      _snack(e, GlassToastType.error);
    } finally {
      if (mounted) setState(() { _deletingDataset = false; });
    }
  }

  Future<void> _startWorking() async {
    final id = selected?['dataset_id']?.toString();
    if (id == null || id.isEmpty || _openingWorkingCopy || !mounted) return;
    setState(() { _openingWorkingCopy = true; });
    try {
      // The catalog only returns this caller's active assignment. The profile
      // endpoint independently checks it again, including after revocation.
      final assigned = selected?['assigned_copy_id']?.toString() ?? '';
      final ownCopy = selected?['private_copy_id']?.toString() ?? '';
      final handle = canCopy ? assigned : (canViewOriginal ? ownCopy : '');
      if (handle.isNotEmpty) {
        openInsightFlowAnalysis(context, managedWorkingCopyId: handle, initialView: "AI_ANALYTICS",
            authorized: _analysisAllowed && !widget.readOnly);
        return;
      }
      final d = await _post('/v1/managed-datasets/' + Uri.encodeComponent(id) + '/working-copies', {});
      final w = d is Map && d['working_copy'] is Map ? Map<String,dynamic>.from(d['working_copy']) : <String,dynamic>{};
      if (!mounted || selected?['dataset_id']?.toString() != id) return;
      final workingCopyId = w['working_copy_id']?.toString();
      if (workingCopyId == null || workingCopyId.isEmpty) {
        throw StateError('The backend did not return an authorized working-copy ID.');
      }
      // Never pass the original dataset ID into the analysis screen. The
      // backend resolves the pinned source version using this copy capability.
      openInsightFlowAnalysis(context, managedWorkingCopyId: workingCopyId, initialView: "AI_ANALYTICS", authorized: _analysisAllowed && !widget.readOnly);
    } catch (e) {
      _snack(e, GlassToastType.error);
    } finally {
      if (mounted) setState(() { _openingWorkingCopy = false; });
    }
  }

  void _snack(Object message, [GlassToastType? type]) {
    if (mounted) {
      if (message is String && type == null && !widget.background) widget.onNotice?.call(message);
      showAppToast(context, message, type ??
          (message is String ? GlassToastType.success : GlassToastType.error));
    }
  }

  String _name(Map<String,dynamic> d) {
    for (final key in const ['display_name', 'dataset_name', 'original_filename']) {
      final value = d[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return 'Managed dataset';
  }

  String _displayStatus(Map<String, dynamic> dataset) {
    final status = (dataset['status'] ?? '').toString().trim().toLowerCase();
    if (status.isEmpty) return 'STATUS UNKNOWN';
    const labels = {
      'ready': 'READY',
      'processing': 'PROCESSING',
      'uploading': 'UPLOADING',
      'pending': 'PENDING',
      'failed': 'FAILED',
      'deleted': 'DELETED',
      'proposal_pending': 'PENDING REVIEW',
    };
    return labels[status] ?? status.replaceAll('_', ' ').toUpperCase();
  }
  Widget _eye(String s) => Text(s.toUpperCase(), style: const TextStyle(color: _figmaMuted, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.0));
  Widget _surface(Widget child) => Container(
    clipBehavior: Clip.antiAlias,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: _figmaPanel,
      border: Border.all(color: _figmaLine),
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );
  Set<String> _memberPermissions = const {};
  bool get _analysisAllowed => widget.memberView
      ? _memberPermissions.contains('analysis.run') : widget.canRunAnalysis;

  // Never inherit original or management capabilities in a member view.
  bool _can(String capability) => widget.memberView
      ? capability == 'dataset.copy.request' && _memberPermissions.contains('dataset.create_working_copy')
      : widget.capabilities.contains(capability);

  bool get canViewOriginal => _can('dataset.view_original');

  // A Branch Head has direct branch authority. A Manager needs a current
  // explicit grant for the exact branch before the upload control is shown.
  bool get _requiresManagerUploadGrant =>
      _can('dataset.upload') && !_can('dataset.upload.direct');
  bool get canUpload => !widget.readOnly &&
      (_can('dataset.upload.direct') ||
       (_requiresManagerUploadGrant && managerUploadGrants.isNotEmpty));
  bool get canDelete => !widget.readOnly && _can('dataset.delete');
  bool get canCopy => !widget.readOnly &&
      _analysisAllowed && !canViewOriginal &&
      (!widget.memberView || _memberPermissions.contains('working_copy.view'));

  Widget _action(String label, IconData icon, VoidCallback onTap, {bool active = false}) =>
      OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 16),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: active ? const Color(0xFF0B0D12) : _figmaText,
          backgroundColor: Colors.transparent,
          side: BorderSide.none,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
      ).withManagementGlass(
        radius: 10,
        tint: active ? _figmaPrimary.withValues(alpha: .86) : null,
      );


  static const Color _figmaPanel = Color(0xFF151922);
  static const Color _figmaLine = Color(0xFF2B3344);
  static const Color _figmaText = Color(0xFFF3F5FA);
  static const Color _figmaMuted = Color(0xFFA6B0C3);
  static const Color _figmaViolet = Color(0xFFA995FF);
  static const Color _figmaCyan = Color(0xFF66DFE8);
  static const Color _figmaPrimary = Color(0xFF78DEAF);

  Map<String, dynamic>? _figmaDataset() {
    if (selected != null) return selected;
    if (datasets.isEmpty) return null;
    return datasets.first;
  }

  String _figmaFileName(Map<String, dynamic>? dataset) {
    if (_uploading && _pendingFilename != null) return _pendingFilename!;
    if (dataset == null) return 'Choose a dataset to preview';
    final original = dataset['original_filename']?.toString().trim() ?? '';
    if (original.isNotEmpty) return original;
    final name = _name(dataset).trim();
    if (name.isEmpty) return 'Uploaded dataset';
    return name.toLowerCase().endsWith('.csv') ? name : name + '.csv';
  }

  String _figmaUploadMeta(Map<String, dynamic>? dataset) {
    if (_uploading) {
      return _uploadStatus;
    }
    if (dataset == null) return 'No dataset uploaded yet';
    final rowCount =
        (dataset['row_count'] ?? profile?['row_count'] ?? '—').toString();
    final bytes = int.tryParse(
      (dataset['file_size_bytes'] ??
              dataset['size_bytes'] ??
              dataset['byte_size'] ??
              '')
          .toString(),
    );
    final size = bytes == null
        ? ''
        : bytes >= 1024 * 1024
            ? (bytes / (1024 * 1024)).toStringAsFixed(1) + ' MB · '
            : (bytes / 1024).toStringAsFixed(0) + ' KB · ';
    if (dataset['status'] != 'ready') return 'Dataset status: ${dataset['status'] ?? 'unconfirmed'}';
    return size + 'Upload complete · ' + rowCount + ' rows detected';
  }

  Widget _figmaUploadDropZone({required bool enabled, double width = 704}) {
    return CustomPaint(
      painter: const _FigmaDatasetDashedBorderPainter(),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled && !_uploading ? () => _upload() : null,
          borderRadius: BorderRadius.circular(16),
          child: Ink(
            width: width,
            height: 240,
            decoration: BoxDecoration(
              color: _figmaPanel,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Stack(
              children: [
                Positioned(
                  left: (width - 142) / 2,
                  top: 31,
                  width: 142,
                  child: const Text(
                    '↑',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _figmaViolet,
                      fontSize: 44,
                      height: 1,
                      fontWeight: FontWeight.w300,
                    ),
                  ),
                ),
                Positioned(
                  left: (width - 360) / 2,
                  top: 92,
                  width: 360,
                  child: const Text(
                    'Drop your dataset here',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _figmaText,
                      fontSize: 20,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Positioned(
                  left: (width - 360) / 2,
                  top: 132,
                  width: 360,
                  child: const Text(
                    'CSV or Excel (.xlsx) · Up to 100 MB',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _figmaMuted,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ),
                Positioned(
                  left: (width - 210) / 2,
                  top: 182,
                  width: 210,
                  child: Text(
                    enabled
                        ? (_uploading ? 'upload in progress' : 'or browse files')
                        : 'upload unavailable',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: _figmaViolet,
                      fontSize: 14,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _figmaSmoothStart() {
    Widget item({
      required double top,
      required String number,
      required String title,
      required String detail,
    }) {
      return Positioned(
        left: 24,
        top: top,
        width: 384,
        height: 66,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              width: 28,
              child: Text(
                number,
                style: const TextStyle(
                  color: _figmaViolet,
                  fontSize: 13,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Positioned(
              left: 40,
              top: 0,
              width: 320,
              child: Text(
                title,
                style: const TextStyle(
                  color: _figmaText,
                  fontSize: 15,
                  height: 1.45,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Positioned(
              left: 40,
              top: 32,
              width: 320,
              child: Text(
                detail,
                style: const TextStyle(
                  color: _figmaMuted,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      width: 432,
      height: 352,
      decoration: BoxDecoration(
        color: _figmaPanel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _figmaLine),
      ),
      child: Stack(
        children: [
          const Positioned(
            left: 24,
            top: 24,
            child: Text(
              'A smooth start',
              style: TextStyle(
                color: _figmaText,
                fontSize: 20,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          item(
            top: 80,
            number: '01',
            title: 'Choose your source',
            detail: 'CSV or Excel (.xlsx) up to 100 MB.',
          ),
          item(
            top: 168,
            number: '02',
            title: 'Let us check the details',
            detail: 'We detect types, gaps and duplicates.',
          ),
          item(
            top: 256,
            number: '03',
            title: 'Keep control of your data',
            detail: 'Review every fix before it is applied.',
          ),
        ],
      ),
    );
  }

  Widget _figmaUploadedRow(Map<String, dynamic>? dataset, {double width = 704}) {
    return ManagementDashboardCard(
      width: width,
      height: 88,
      radius: 16,
      child: Stack(
        children: [
          const Positioned(
            left: 24,
            top: 31,
            child: Text(
              '▤',
              style: TextStyle(
                color: _figmaCyan,
                fontSize: 22,
                height: 1,
              ),
            ),
          ),
          Positioned(
            left: 72,
            top: 15,
            right: 112,
            child: Text(
              _figmaFileName(dataset),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _figmaText,
                fontSize: 15,
                height: 1.45,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Positioned(
            left: 72,
            top: 51,
            right: 72,
            child: Text(
              _figmaUploadMeta(dataset),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _figmaMuted,
                fontSize: 12,
                height: 1.45,
              ),
            ),
          ),
          Positioned(
            right: 28,
            top: 30,
            child: _uploading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: _figmaViolet,
                    ),
                  )
                : Text(
                    dataset?['status'] == 'ready' ? '✓' : '',
                    style: TextStyle(
                      color: _figmaPrimary,
                      fontSize: 22,
                      height: 1,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFigmaDatasetUploadDesktop(double width) {
    final leftWidth = width - 432 - 24;
    final dataset = _figmaDataset();
    return SizedBox(
      width: width,
      height: 680,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Positioned(
            left: 0,
            top: 4,
            child: Text(
              'Bring your data into focus',
              style: TextStyle(
                color: _figmaText,
                fontSize: 30,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Positioned(
            left: 0,
            top: 48,
            child: Text(
              'Upload once. Ask better questions, instantly.',
              style: TextStyle(
                color: _figmaMuted,
                fontSize: 14,
                height: 1.45,
              ),
            ),
          ),
          const Positioned(
            left: 0,
            top: 106,
            child: Text(
              '1  Upload dataset      →      2  Review quality      →      3  Start exploring',
              style: TextStyle(
                color: _figmaCyan,
                fontSize: 13,
                height: 1.45,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: 160,
            child: _figmaUploadDropZone(enabled: canUpload, width: leftWidth),
          ),
          Positioned(
            right: 0,
            top: 160,
            child: _figmaSmoothStart(),
          ),
          Positioned(
            left: 0,
            top: 424,
            child: _figmaUploadedRow(dataset, width: leftWidth),
          ),
          const Positioned(
            left: 0,
            top: 648,
            width: 620,
            child: Text(
              '◊ Private by default. Your source data is never modified.',
              style: TextStyle(
                color: _figmaMuted,
                fontSize: 11,
                height: 1.45,
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 632,
            width: 208,
            height: 48,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: dataset == null
                    ? null
                    : () {
                        if (selected == null ||
                            selected?['dataset_id']?.toString() !=
                                dataset['dataset_id']?.toString()) {
                          _select(dataset);
                        }
                      },
                borderRadius: BorderRadius.circular(16),
                child: Ink(
                  decoration: BoxDecoration(
                    color: _figmaPrimary,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _figmaLine),
                  ),
                  child: const Center(
                    child: Text(
                      'Continue to quality →',
                      style: TextStyle(
                        color: _figmaText,
                        fontSize: 14,
                        height: 1.45,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFigmaDatasetUploadResponsive(BoxConstraints constraints) {
    final dataset = _figmaDataset();
    final tablet = constraints.maxWidth >= 720;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Bring your data into focus',
          style: TextStyle(
            color: _figmaText,
            fontSize: 30,
            height: 1.45,
            fontWeight: FontWeight.w600,
          ),
        ),
        const Text(
          'Upload once. Ask better questions, instantly.',
          style: TextStyle(
            color: _figmaMuted,
            fontSize: 14,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 28),
        const Text(
          '1  Upload dataset   →   2  Review quality   →   3  Start exploring',
          style: TextStyle(
            color: _figmaCyan,
            fontSize: 12,
            height: 1.45,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 28),
        if (tablet)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.fitWidth,
                  alignment: Alignment.topLeft,
                  child: _figmaUploadDropZone(enabled: canUpload),
                ),
              ),
              const SizedBox(width: 24),
              SizedBox(
                width: 320,
                child: FittedBox(
                  fit: BoxFit.fitWidth,
                  alignment: Alignment.topLeft,
                  child: _figmaSmoothStart(),
                ),
              ),
            ],
          )
        else ...[
          FittedBox(
            fit: BoxFit.fitWidth,
            alignment: Alignment.topLeft,
            child: _figmaUploadDropZone(enabled: canUpload),
          ),
          const SizedBox(height: 20),
          FittedBox(
            fit: BoxFit.fitWidth,
            alignment: Alignment.topLeft,
            child: _figmaSmoothStart(),
          ),
        ],
        const SizedBox(height: 24),
        FittedBox(
          fit: BoxFit.fitWidth,
          alignment: Alignment.topLeft,
          child: _figmaUploadedRow(dataset),
        ),
        const SizedBox(height: 28),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 20,
          children: [
            const Text(
              '◊ Private by default. Your source data is never modified.',
              style: TextStyle(
                color: _figmaMuted,
                fontSize: 11,
                height: 1.45,
              ),
            ),
            SizedBox(
              width: 208,
              height: 48,
              child: FilledButton(
                onPressed: dataset == null ? null : () => _select(dataset),
                style: FilledButton.styleFrom(
                  backgroundColor: _figmaPrimary.withValues(alpha: .86),
                  foregroundColor: _figmaText,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text('Continue to quality →'),
              ).withManagementGlass(radius: 16),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFigmaDatasetUpload() {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 1100) {
          return _buildFigmaDatasetUploadDesktop(constraints.maxWidth);
        }
        return _buildFigmaDatasetUploadResponsive(constraints);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.background) return const SizedBox.shrink();
    if (!widget.figmaWorkspaceUpload) {
      return WorkspaceRefresh(
        onRefresh: refreshData,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: SkeletonReveal(loading: loading, child: _buildManagedAccessControls()),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _datasetPanelTab('Upload & preview', Icons.upload_file_outlined, false),
            _datasetPanelTab('Manage datasets & access', Icons.shield_outlined, true),
          ],
        ),
        const SizedBox(height: 20),
        SkeletonReveal(
          loading: loading,
          child: !_showAccessControls && error == null
            ? loading
              ? ManagementShimmer(
                  label: 'Loading dataset upload and preview',
                  child: const FigmaDatasetLoadingSkeleton(access: false),
                )
              : _buildFigmaDatasetUpload()
            : _buildManagedAccessControls(),
        ),
      ],
    );
  }

  Widget _datasetPanelTab(String label, IconData icon, bool access) {
    final active = _showAccessControls == access;
    return Semantics(
      selected: active,
      child: OutlinedButton.icon(
        onPressed: () => _selectDatasetPanel(access),
        icon: Icon(icon, size: 18),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: active ? _figmaViolet : _figmaMuted,
          backgroundColor: Colors.transparent,
          side: BorderSide.none,
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ).withManagementGlass(
        radius: 10,
        tint: active ? const Color(0x28A995FF) : null,
      ),
    );
  }

  Widget _resourcePanel({
    required Widget child,
    required EdgeInsetsGeometry padding,
    double radius = 11,
  }) => ManagementDashboardCard(
    padding: padding,
    radius: radius,
    child: child,
  );

  Widget _buildManagedAccessControls() {
    if (loading) return ManagementShimmer(
      label: 'Loading managed datasets and access',
      child: FigmaDatasetLoadingSkeleton(
        access: true,
        capabilities: widget.capabilities,
        readOnly: widget.readOnly,
      ),
    );
    if (error != null) return _surface(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Access is temporarily unavailable', style: TextStyle(color: _figmaText, fontSize: 15, fontWeight: FontWeight.w700)),
      const SizedBox(height: 7),
      const Text('We could not load the current access information. Please retry; no access settings were changed.', style: TextStyle(color: _figmaMuted, fontSize: 11, height: 1.4)),
      const SizedBox(height: 12), _action('RETRY', Icons.refresh, _load, active: true),
    ]));
    final q = (search ?? '').trim().toLowerCase();
    final canManage = !widget.readOnly && _can('dataset.upload_grants.manage');
    final locationOptions = <String, String>{};
    for (final dataset in datasets) {
      final id = dataset['location_id']?.toString() ?? '';
      if (id.isNotEmpty) {
        locationOptions[id] = (dataset['location_name']?.toString().trim().isNotEmpty == true)
            ? dataset['location_name'].toString()
            : id;
      }
    }
    final filtered = datasets.where((d) {
      final values = [
        _name(d), d['original_filename'], d['dataset_name'], d['display_name'],
        d['dataset_id'], d['current_version'], d['location_name'],
        d['status'], d['owner_name'], d['created_at'],
      ];
      final matchesSearch = q.isEmpty ||
          values.any((v) => v?.toString().toLowerCase().contains(q) == true);
      final status = (d['status'] ?? '').toString().toLowerCase();
      final matchesStatus = _statusFilter == 'all' || status == _statusFilter;
      final location = d['location_id']?.toString() ?? '';
      final matchesLocation = _locationFilter == 'all' || location == _locationFilter;
      return matchesSearch && matchesStatus && matchesLocation;
    }).toList()
      ..sort((a, b) {
        switch (_sortBy) {
          case 'name':
            return _name(a).toLowerCase().compareTo(_name(b).toLowerCase());
          case 'status':
            final statusOrder = (a['status'] ?? 'unknown').toString()
                .toLowerCase().compareTo((b['status'] ?? 'unknown').toString().toLowerCase());
            return statusOrder != 0 ? statusOrder : _name(a).toLowerCase().compareTo(_name(b).toLowerCase());
          default:
            final aDate = DateTime.tryParse((a['created_at'] ?? a['updated_at'] ?? '').toString());
            final bDate = DateTime.tryParse((b['created_at'] ?? b['updated_at'] ?? '').toString());
            if (aDate == null && bDate == null) return _name(a).toLowerCase().compareTo(_name(b).toLowerCase());
            if (aDate == null) return 1;
            if (bDate == null) return -1;
            return bDate.compareTo(aDate);
        }
      });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (refreshError != null) ...[
        _surface(Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          const Icon(Icons.cloud_off_outlined, color: Color(0xFFFFB454), size: 18),
          const SizedBox(width: 9),
          const Expanded(child: Text(
            'The latest refresh could not be completed. Showing the last successfully loaded data; retry to sync again.',
            style: TextStyle(color: _figmaMuted, fontSize: 10, height: 1.4),
          )),
          _action('RETRY', Icons.refresh, _load, active: true),
        ])),
        const SizedBox(height: 10),
      ],
      if (managerUploadGrantsError != null && _requiresManagerUploadGrant) ...[
        _surface(Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          const Icon(Icons.shield_outlined, color: Color(0xFFFFB454), size: 18),
          const SizedBox(width: 9),
          const Expanded(child: Text(
            'Manager upload permissions could not be verified. Upload is disabled until permissions refresh successfully.',
            style: TextStyle(color: _figmaMuted, fontSize: 10, height: 1.4),
          )),
          _action('RETRY', Icons.refresh, _load, active: true),
        ])),
        const SizedBox(height: 10),
      ],
      _surface(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 42, height: 42, alignment: Alignment.center, decoration: BoxDecoration(color: const Color(0xFF1C2230), borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.shield_outlined, color: _figmaViolet, size: 22)),
          const SizedBox(width: 12),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Branch Data & Access', style: TextStyle(color: _figmaText, fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -.4)),
            SizedBox(height: 5),
            Text('Manage source datasets, review access requests, and work within your authorized scope.', style: TextStyle(color: _figmaMuted, fontSize: 12, height: 1.45)),
          ])),
        ]),
        const SizedBox(height: 16),
        LayoutBuilder(builder: (context, constraints) {
          final gap = 9.0, columns = constraints.maxWidth < 340 ? 1 : constraints.maxWidth < 680 ? 2 : 4;
          final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
          Widget stat(String label, String value, IconData icon, Color accent) => Container(
            width: width, padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(color: const Color(0xFF1C2230), borderRadius: BorderRadius.circular(11), border: Border.all(color: accent.withValues(alpha: .35))),
            child: Row(children: [Icon(icon, color: accent, size: 18), const SizedBox(width: 8), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 3), Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _figmaMuted, fontSize: 9)),
            ]))]),
          );
          return Wrap(spacing: gap, runSpacing: gap, children: [
            stat('Managed datasets', datasets.length.toString(), Icons.dataset_outlined, _figmaCyan),
            stat('Catalog resources', catalogError == null ? catalog.length.toString() : '—', Icons.storage_outlined, _figmaViolet),
            stat('Access requests', requestsError == null ? requests.length.toString() : '—', Icons.pending_actions_outlined, const Color(0xFFFFB454)),
            stat('People in scope', _directoryReady ? members.length.toString() : '—', Icons.groups_outlined, _figmaPrimary),
          ]);
        }),
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 9, crossAxisAlignment: WrapCrossAlignment.center, children: [
        const SizedBox(height: 10),
        if (_uploading && _pendingFilename != null)
          Text('$_pendingFilename · $_uploadStatus'),
        _eye('RESOURCE SEARCH'),
        LayoutBuilder(builder: (context, constraints) => SizedBox(width: constraints.maxWidth < 350 ? constraints.maxWidth : 320, child: TextField(onChanged: (v) => setState(() => search = v), style: const TextStyle(color: _figmaText, fontSize: 12), decoration: InputDecoration(hintText: 'Search managed resources', prefixIcon: const Icon(Icons.search, size: 16), isDense: true, suffixIcon: (search ?? '').isEmpty ? null : IconButton(tooltip: 'Clear search', onPressed: () => setState(() => search = ''), icon: const Icon(Icons.close, size: 16)))).withManagementGlass(radius: managementSearchRadius))),
        SizedBox(width: 150, child: DropdownButtonFormField<String>(
          value: _sortBy,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Sort by', isDense: true),
          items: const [
            DropdownMenuItem(value: 'newest', child: Text('Newest first')),
            DropdownMenuItem(value: 'name', child: Text('Name A–Z')),
            DropdownMenuItem(value: 'status', child: Text('Status')),
          ],
          onChanged: (value) => setState(() => _sortBy = value ?? 'newest'),
        ).withManagementGlass()),
        SizedBox(width: 145, child: DropdownButtonFormField<String>(
          value: _statusFilter,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Status', isDense: true),
          items: const [
            DropdownMenuItem(value: 'all', child: Text('All statuses')),
            DropdownMenuItem(value: 'ready', child: Text('Ready')),
            DropdownMenuItem(value: 'processing', child: Text('Processing')),
            DropdownMenuItem(value: 'uploading', child: Text('Uploading')),
            DropdownMenuItem(value: 'pending', child: Text('Pending')),
            DropdownMenuItem(value: 'failed', child: Text('Failed')),
          ],
          onChanged: (value) => setState(() => _statusFilter = value ?? 'all'),
        ).withManagementGlass()),
        if (locationOptions.isNotEmpty)
          SizedBox(width: 170, child: DropdownButtonFormField<String>(
            value: locationOptions.containsKey(_locationFilter) || _locationFilter == 'all' ? _locationFilter : 'all',
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Branch', isDense: true),
            items: [
              const DropdownMenuItem(value: 'all', child: Text('All branches')),
              ...locationOptions.entries.map((entry) => DropdownMenuItem(value: entry.key, child: Text(entry.value, overflow: TextOverflow.ellipsis))),
            ],
            onChanged: (value) => setState(() => _locationFilter = value ?? 'all'),
          ).withManagementGlass()),
        if (!widget.readOnly && _analysisAllowed)
          _action('OPEN AI ANALYTICS', Icons.auto_awesome,
            // If the user has selected a managed dataset, preserve that
            // selection through the same authorized working-copy handoff used
            // by the dataset action panel.  The old top-level action opened a
            // blank analyst and silently discarded the selected dataset.
            selected == null
                ? () => openInsightFlowAnalysis(
                    context,
                    initialView: 'AI_ANALYTICS',
                    authorized: _analysisAllowed && !widget.readOnly,
                  )
                : _startWorking,
            active: true),
        if (_directoryFailed) _action('RETRY PEOPLE', Icons.refresh, _load),
        if (canManage && _directoryReady) _action('MANAGER UPLOAD GRANTS', Icons.admin_panel_settings_outlined, _grantManagerUpload),
        if (canManage && _directoryReady) _action('REVOKE MANAGER UPLOAD', Icons.remove_moderator_outlined, _revokeManagerUpload),
        if (canUpload) _action('IMPORT CSV / EXCEL', Icons.file_upload_outlined, () => _upload(), active: true),
        _action('REFRESH', Icons.refresh, refreshData),
        ]),
      ])),
      if (!widget.readOnly &&
          (_can('dataset.proposal.submit') || _can('dataset.proposal.review'))) ...[
        const SizedBox(height: 12),
        _proposalPanel(),
      ],
      const SizedBox(height: 12),
      _surface(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(filtered.length.toString() + (filtered.length == 1 ? ' managed resource' : ' managed resources'), style: const TextStyle(color: _figmaText, fontSize: 13, fontWeight: FontWeight.w700)), const SizedBox(height: 8),
        if (filtered.isEmpty) Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            datasets.isEmpty && q.isEmpty && _statusFilter == 'all' && _locationFilter == 'all'
                ? 'No managed resources are available in this authorized scope yet.'
                : 'No resources match the current search and filters. Clear a filter or try another term.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: _figmaMuted, fontSize: 11, height: 1.4),
          ),
        ),
        ...filtered.map((d) {
          final sel = d['dataset_id']?.toString() == selected?['dataset_id']?.toString();
          final id = d['dataset_id'].toString();
          return SwipeActions(key: ValueKey(id),right:canViewOriginal?'Preview':'Details',left:'More actions',
            onRight:()=>openDataset(id,preview:true),onLeft:()=>openDataset(id,preview:false),
            child:Padding(padding: const EdgeInsets.only(bottom: 6), child: _resourcePanel(radius: 13, padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9), child: InkWell(onTap: () => _select(d), borderRadius: BorderRadius.circular(13), child: Row(children: [
            Icon(sel ? Icons.dataset_rounded : Icons.insert_drive_file_outlined, size: 16, color: sel ? _figmaViolet : _figmaMuted), const SizedBox(width: 9),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_name(d), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _figmaText, fontSize: 11, fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text(_displayStatus(d) + ' · ' + (d['row_count'] ?? '—').toString() + ' ROWS · ' + (d['column_count'] ?? '—').toString() + ' COLUMNS · ' + (d['current_version'] ?? '—').toString(), style: const TextStyle(color: _figmaMuted, fontSize: 8, fontFamily: 'monospace')),
            ])),
            if (sel) const Icon(CupertinoIcons.chevron_right, size: 14, color: _figmaViolet),
          ])))));
        }),
      ])),
      if (!widget.readOnly && (_can('dataset.copy.request') ||
          _can('dataset.copy_requests.review') ||
          _can('dataset.upload_grants.manage'))) ...[
        const SizedBox(height: 12),
        _accessPanel(),
        const SizedBox(height: 12),
      ],
      if (selected != null) ...[const SizedBox(height: 12), KeyedSubtree(key:_actionsAnchor,child:_detail())],
    ]);
  }

  Widget _detail() {
    final d = selected!;
    final cols = ((profile?['column_names'] as List?) ?? const []).map((e) => e.toString()).toList();
    final total = int.tryParse((profile?['row_count'] ?? d['row_count'] ?? 0).toString()) ?? 0;
    final end = (offset + rows.length).clamp(0, total);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _surface(Wrap(spacing: 10, runSpacing: 9, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_eye('SELECTED DATASET'), const SizedBox(height: 3), Text(_name(d), style: const TextStyle(color: _figmaText, fontSize: 17, fontWeight: FontWeight.w700))]),
        _stat('ROWS', (d['row_count'] ?? '—').toString()), _stat('COLUMNS', (d['column_count'] ?? '—').toString()), _stat('VERSION', (d['current_version'] ?? '—').toString()), _stat('STATUS', _displayStatus(d)),
        if (_canShareCopy && _directoryReady && _pendingAccessOperations.isEmpty)
          _action('MANAGE COPY ACCESS', Icons.group_outlined, _manageCopyAccess),
        if (!widget.readOnly && !widget.memberView && d['copy_controls'] == true && d['status'] == 'ready')
          if (_pendingAccessOperations.isEmpty)
            _action('COPY PERMISSIONS', Icons.admin_panel_settings_outlined, _copyControls)
          else
            const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
        if (canCopy) _action('OPEN WORKING COPY', Icons.copy_outlined, _startWorking, active: true),
        if (canViewOriginal) ...[
          if (!widget.readOnly && _analysisAllowed)
            _action('OPEN AI ANALYTICS', Icons.auto_awesome, _startWorking, active: true),
          if (d['original_download'] == 'approval_required' || _requiresManagerUploadGrant) ...[
            if (_pendingAccessOperations.isEmpty && !widget.readOnly && d['status'] == 'ready')
              _action('ORIGINAL DOWNLOAD', Icons.lock_outline, _originalDownloads),
          ] else ...[
            _action('DOWNLOAD CSV', Icons.download_outlined, _download),
            if (d['original_download'] == 'review' && !widget.readOnly && d['status'] == 'ready' && _pendingAccessOperations.isEmpty)
              _action('DOWNLOAD APPROVALS', Icons.fact_check_outlined, _originalDownloads),
          ],
          if (canUpload && (!_requiresManagerUploadGrant || _managerHasUploadGrantFor(d)))
            _action('NEW VERSION', Icons.upload_file_outlined, () => _upload(datasetId: d['dataset_id']?.toString())),
          if (!widget.readOnly && _requiresManagerUploadGrant && _managerHasUploadGrantFor(d))
            _action('SUBMIT PROPOSAL', Icons.rate_review_outlined, () => _submitProposal(d['dataset_id']?.toString() ?? ''), active: true),
          if (canDelete)
            HoldToDeleteButton(
              key: ValueKey(selected?['dataset_id']),
              label: 'Hold to delete dataset',
              enabled: !_deletingDataset,
              onConfirmed: _deleteDataset,
            ),
        ],
      ])),
      const SizedBox(height: 12),
      if (canViewOriginal) _surface(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        KeyedSubtree(key:_previewAnchor,child:_eye('DATASET PREVIEW')), const SizedBox(height: 5), Text(rowsLoading ? 'LOADING ROWS' : rowsError != null ? 'PREVIEW UNAVAILABLE' :
            total == 0 ? 'EMPTY DATASET' : rows.isEmpty ? 'NO ROWS ON THIS PAGE' : 'SHOWING ' + (offset + 1).toString() + '–' + end.toString() + ' OF ' + total.toString(), style: const TextStyle(color: _figmaMuted, fontSize: 9, fontFamily: 'monospace')), const SizedBox(height: 8),
        if (rowsLoading) const SizedBox(height: 220, child: Center(child: CircularProgressIndicator(strokeWidth: 1.7, color: _figmaViolet)))
        else if (rowsError != null) Column(children: [Text(rowsError!, style: const TextStyle(color: TechColors.statusRed)), const SizedBox(height: 8), _action('RETRY', Icons.refresh, profile == null ? () => _select(d) : _loadRows, active: true)])
        else if (cols.isEmpty || total == 0) _eye('NO ROWS / NO COLUMNS')
        else LayoutBuilder(builder: (context, constraints) {
          if (constraints.maxWidth < 600 || cols.length * 165 + 48 > constraints.maxWidth) {
            return SizedBox(
              height: 320,
              child: ManagementDatasetPreview(
                key: ValueKey((d['dataset_id'], offset, d['current_version'])),
                columns: cols, rowCount: rows.length, offset: offset,
                valueAt: (row, column) {
                  final data = rows[row]['row_data'];
                  return data is Map ? data[cols[column]]?.toString() ?? '—' : '—';
                },
              ),
            ).withManagementGlass(radius: 10);
          }
          return DataTable(
          headingRowHeight: 36, dataRowMinHeight: 32, dataRowMaxHeight: 44, columnSpacing: 20,
          headingTextStyle: const TextStyle(color: _figmaViolet, fontSize: 8, fontFamily: 'monospace', fontWeight: FontWeight.w700),
          dataTextStyle: const TextStyle(color: _figmaText, fontSize: 9),
          columns: cols.map((c) => DataColumn(label: SizedBox(width: 145, child: Text(c, maxLines: 2, overflow: TextOverflow.ellipsis)))).toList(),
          rows: rows.map((r) {
            final data = r['row_data'] is Map ? Map<String,dynamic>.from(r['row_data']) : <String,dynamic>{};
            return DataRow(cells: cols.map((c) => DataCell(SizedBox(width: 145, child: Text(data[c]?.toString() ?? '—', maxLines: 2, overflow: TextOverflow.ellipsis)))).toList());
          }).toList(),
          ).withManagementGlass(radius: 10);
        }),
        if (!rowsLoading && rowsError == null && total > 0) Padding(padding: const EdgeInsets.only(top: 9), child: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
          _action('PREVIOUS', Icons.chevron_left, offset == 0 ? () {} : () { setState(() => offset = (offset - pageSize).clamp(0, total)); _loadRows(); }),
          Text('PAGE ' + ((offset ~/ pageSize) + 1).toString() + ' / ' + (total / pageSize).ceil().toString(), style: const TextStyle(color: _figmaMuted, fontSize: 8, fontFamily: 'monospace')),
          _action('NEXT', Icons.chevron_right, offset + pageSize >= total ? () {} : () { setState(() => offset += pageSize); _loadRows(); }),
        ])),
      ])),

      _surface(Wrap(spacing: 8, runSpacing: 8, children: [
        _action('BACK TO DATASETS', Icons.arrow_back, () {
          RefreshNavigation.write('dataset_selection', null);
          setState(() {
            selected = null;
            profile = null;
            rows = [];
          });
        }),
      ])),
    ]);
  }

  Widget _proposalPanel() => _surface(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Text('Original dataset proposals', style: TextStyle(color: _figmaText, fontSize: 15, fontWeight: FontWeight.w700)),
    const SizedBox(height: 4),
    Text(_can('dataset.proposal.review') ? 'Review proposals only for branches currently assigned to you.' : 'Your proposals remain private until the assigned Branch Head reviews them.', style: const TextStyle(color: _figmaMuted, fontSize: 10, height: 1.4)),
    const SizedBox(height: 9),
    if (proposalsError != null) Text(proposalsError!, style: const TextStyle(color: TechColors.statusRed, fontSize: 10)),
    if (proposals.isEmpty && proposalsError == null) const Text('No proposals in your authorized scope.', style: TextStyle(color: _figmaMuted, fontSize: 10)),
    ...proposals.map((p) {
      final status = (p['status']?.toString() ?? 'pending').toLowerCase();
      final pending = status == 'pending' || status == 'submitted';
      final statusLabel = switch (status) {
        'draft' => 'DRAFT',
        'submitted' => 'SUBMITTED',
        'pending' => 'AWAITING BRANCH HEAD APPROVAL',
        'approved' => 'APPROVED',
        'rejected' => 'REJECTED',
        _ => status.replaceAll('_', ' ').toUpperCase(),
      };
      final canReview = _can('dataset.proposal.review') && pending;
      final rejection = p['decision_note']?.toString();
      return Padding(padding: const EdgeInsets.only(bottom: 7), child: _resourcePanel(radius: 11, padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.fact_check_outlined, color: _figmaViolet, size: 17), const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text((p['original_filename'] ?? p['dataset_id'] ?? 'Dataset proposal').toString(), style: const TextStyle(color: _figmaText, fontSize: 10, fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text('STATUS: ' + statusLabel + ' · BASE: ' + (p['base_version_id'] ?? '—').toString(), style: const TextStyle(color: _figmaMuted, fontSize: 8, fontFamily: 'monospace')),
            ])),
          ]),
          if (canReview) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                _action('APPROVE', Icons.check, () => _decideProposal(p['proposal_id'].toString(), true), active: true),
                _action('REJECT', Icons.close, () => _decideProposal(p['proposal_id'].toString(), false)),
              ],
            ),
          ],
          if (rejection != null && rejection.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Review note: ' + rejection, style: const TextStyle(color: _figmaMuted, fontSize: 10))),
        ]),
      ));
    }),
    Align(alignment: Alignment.centerRight, child: _action('REFRESH PROPOSALS', Icons.refresh, _loadProposals)),
  ]));

  Widget _stat(String label, String value) => _resourcePanel(radius: 11, padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_eye(label), const SizedBox(height: 2), Text(value, style: const TextStyle(color: _figmaText, fontSize: 10, fontWeight: FontWeight.w700, fontFamily: 'monospace'))]));

  Widget _accessPanel() => _surface(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Text('Dataset authorization workflow', style: TextStyle(color: _figmaText, fontSize: 15, fontWeight: FontWeight.w700)),
    const SizedBox(height: 5),
    const Text('The assigned Branch Head manages the trusted branch original. Managers may publish only when they hold an active explicit upload grant for the exact branch; otherwise changes remain proposals. Organization Owners have organization-wide read and oversight access, not branch master-data write authority. Team Leads and employees work only on individually authorized copies.', style: TextStyle(color: _figmaMuted, fontSize: 11, height: 1.4)),
    const SizedBox(height: 10),
    if (_can('dataset.copy.request')) ...[
      const Text('BRANCH DATA CATALOG', style: TextStyle(color: _figmaViolet, fontSize: 9, fontWeight: FontWeight.w700, fontFamily: 'monospace')),
      const SizedBox(height: 6),
      if (catalogError != null)
        Row(children: [
          const Expanded(child: Text('The branch catalog could not be loaded. Retry this section without reloading the dataset list.', style: TextStyle(color: TechColors.statusRed, fontSize: 10))),
          _action('RETRY', Icons.refresh, _loadCatalog, active: true),
        ])
      else if (catalog.isEmpty)
        const Text('No copyable datasets are available in your authorized scope.', style: TextStyle(color: _figmaMuted, fontSize: 10)),
      ...catalog.map((d) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: _resourcePanel(radius: 11, padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(d['dataset_name']?.toString() ?? d['dataset_id']?.toString() ?? 'Dataset', style: const TextStyle(color: _figmaText, fontSize: 10, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(d['location_name']?.toString() ?? 'Branch', style: const TextStyle(color: _figmaMuted, fontSize: 8, fontFamily: 'monospace')),
            ])),
            _action('REQUEST COPY', Icons.lock_open_outlined, () => _requestCopy(d['dataset_id'].toString()), active: true),
          ]),
        ),
      )),
    ],
    if (_can('dataset.copy_requests.review')) ...[
      const Text('PENDING / RECENT REQUESTS', style: TextStyle(color: _figmaViolet, fontSize: 9, fontWeight: FontWeight.w700, fontFamily: 'monospace')),
      const SizedBox(height: 6),
      if (requestsError != null)
        Row(children: [
          const Expanded(child: Text('Copy requests could not be loaded. Retry this section without hiding the dataset list.', style: TextStyle(color: TechColors.statusRed, fontSize: 10))),
          _action('RETRY', Icons.refresh, _loadCopyRequests, active: true),
        ])
      else if (requests.isEmpty)
        const Text('No copy authorization requests.', style: TextStyle(color: _figmaMuted, fontSize: 10)),
      ...requests.map((r) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: _resourcePanel(radius: 11, padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text((r['requester_name']?.toString() ?? r['requester_employee_id']?.toString() ?? 'Employee') + ' · ' + (r['dataset_id']?.toString() ?? 'dataset'), style: const TextStyle(color: _figmaText, fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text((r['status']?.toString() ?? 'pending').toUpperCase(), style: const TextStyle(color: _figmaMuted, fontSize: 10)),
            if (r['status']?.toString() == 'pending') ...[
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: [
                _action('APPROVE', Icons.check, () => _decideRequest(r['request_id'].toString(), true), active: true),
                _action('REJECT', Icons.close, () => _decideRequest(r['request_id'].toString(), false)),
              ]),
            ],
          ]),
        ),
      )),
    ],
  ]));
}


class _FigmaDatasetDashedBorderPainter extends CustomPainter {
  const _FigmaDatasetDashedBorderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFA995FF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final rect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(16),
    );
    final path = Path()..addRRect(rect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end =
            (distance + 8).clamp(0.0, metric.length).toDouble();
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += 16;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FigmaDatasetDashedBorderPainter oldDelegate) =>
      false;
}
