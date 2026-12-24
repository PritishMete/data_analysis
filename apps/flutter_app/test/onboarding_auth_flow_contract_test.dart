import 'dart:io';

import '../lib/features/auth/company_registration_screen.dart';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cancel onboarding only completes after local session is cleared', () async {
    var active = true;
    expect(await cancelCompanyOnboardingSession(
      signOut: () async { active = false; },
      hasSession: () => active,
    ), isTrue);
    active = true;
    expect(await cancelCompanyOnboardingSession(
      signOut: () async {},
      hasSession: () => active,
    ), isFalse);
    expect(await cancelCompanyOnboardingSession(
      signOut: () async { throw StateError('network unavailable'); },
      hasSession: () => active,
    ), isFalse);
    expect(await cancelCompanyOnboardingSession(
      signOut: () async { active = false; throw StateError('remote sign-out failed'); },
      hasSession: () => active,
    ), isTrue);
  });

  test('company cancel refreshes the root auth gate without bypassing session checks', () {
    final company = File('lib/features/auth/company_registration_screen.dart').readAsStringSync();
    final gate = File('lib/features/auth/auth_gate.dart').readAsStringSync();
    expect(company, contains('onPressed: _busy ? null : _cancelOnboarding'));
    expect(company, contains('await cancelCompanyOnboardingSession('));
    expect(company, contains('InsightFlowSupabaseAuthService.signOut()'));
    expect(company, contains('Your session is still active. Please retry.'));
    expect(gate, contains('onCancelled: widget.onOnboardingCancelled'));
    expect(gate, contains('if (!mounted || InsightFlowSupabaseAuthService.currentSession != null) return;'));
    expect(gate, contains('_authStates = InsightFlowSupabaseAuthService.authStateChanges;'));
    expect(gate, contains('Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst)'));
    expect(gate, contains('const SignInScreen()'));
  });

  // Pages deployment trigger: keep the startup authorization contract deployed. CI runs the existing Flutter Pages pipeline for this source contract. This comment is intentionally non-functional.
  test('auth status errors reuse the initialization design', () {
    final gate = File('lib/features/auth/auth_gate.dart').readAsStringSync();
    for (final title in [
      'EMAIL / CONFIRMATION LINK',
      'AUTH / ROLE VERIFICATION',
      'AUTH / ACCESS DENIED',
      'AUTH / WORKSPACE LOOKUP',
      'AUTH / INITIALIZING',
      'AUTH / ERROR',
    ]) {
      final pattern = RegExp(
        r'_FigmaAuthStatusScaffold\(\s*title: ' + RegExp.escape("'$title'"),
      );
      expect(pattern.hasMatch(gate), isTrue, reason: title);
    }
    final transient = gate.substring(
      gate.indexOf('case InsightFlowOnboardingState.transientFailure:'),
      gate.indexOf('case InsightFlowOnboardingState.authoritativeDenial:'),
    );
    expect(transient, contains('return _FigmaAuthStatusScaffold('));
    expect(transient, contains('onAction: _refresh'));
    expect(transient, contains(r'Diagnostic code: $failureCode'));
    final denial = gate.substring(
      gate.indexOf('case InsightFlowOnboardingState.authoritativeDenial:'),
      gate.indexOf('// ManagementShell provides'),
    );
    expect(denial, contains('return _FigmaAuthStatusScaffold('));
    expect(denial, contains('onAction: InsightFlowSupabaseAuthService.signOut'));
  });

  test('startup authorization accommodates Render cold starts', () {
    final source = File('lib/core/auth/authenticated_http.dart')
        .readAsStringSync();
    expect(
      source,
      contains('insightFlowAuthorizationTimeout = Duration(seconds: 45)'),
    );
    expect(
      RegExp(r'\.timeout\(insightFlowAuthorizationTimeout\)')
          .allMatches(source)
          .length,
      2,
    );
  });

  test('AuthGate distinguishes active, invitation, no-membership and failure states', () {
    final source = File('lib/features/auth/auth_gate.dart').readAsStringSync();
    final http = File('lib/core/auth/authenticated_http.dart')
        .readAsStringSync();

    for (final state in [
      'InsightFlowOnboardingState.activeMember',
      'InsightFlowOnboardingState.pendingInvitation',
      'InsightFlowOnboardingState.noMembership',
      'InsightFlowOnboardingState.profileIncomplete',
      'InsightFlowOnboardingState.transientFailure',
      'InsightFlowOnboardingState.authoritativeDenial',
    ]) {
      expect(http, contains(state));
    }

    expect(source, contains('resolveInsightFlowOnboardingStateFromBackend'));
    expect(source, contains('OrganizationOnboardingScreen('));
    expect(source, contains('CompanyRegistrationScreen('));
    expect(source, contains('onCompleted: () => _refresh(showLoading: false)'));
    expect(source, contains('ManagementShell()'));
    expect(
      source,
      contains("case InsightFlowOnboardingState.transientFailure:"),
    );
    expect(
      source,
      contains("case InsightFlowOnboardingState.authoritativeDenial:"),
    );
    expect(
      source,
      contains("ORGANIZATION AUTHORIZATION TEMPORARILY UNAVAILABLE"),
    );
    expect(source, contains("Cached workspace data cannot restore access."));
    expect(source, contains("Your InsightFlow identity is still signed in"));
  });

  test(
    'authoritative user lookup refreshes an expired session before getUser',
    () {
      final auth = File('lib/core/auth/supabase_auth_service.dart')
          .readAsStringSync();
      final start = auth.indexOf('static Future<User?> fetchAuthoritativeUser');
      final end = auth.indexOf('static String userFacingAuthError', start);
      expect(start, greaterThanOrEqualTo(0));
      expect(end, greaterThan(start));
      final lookup = auth.substring(start, end);
      expect(lookup, contains('ensureSession(timeout: timeout)'));
      final getUserPattern = RegExp(
        r'client\.auth\.getUser\(\s*session\.accessToken\s*\)',
      );
      expect(lookup, contains('client.auth.getUser'));
      expect(getUserPattern.hasMatch(lookup), isTrue);
      expect(
        lookup.indexOf('ensureSession(timeout: timeout)'),
        lessThan(getUserPattern.firstMatch(lookup)!.start),
      );
    },
  );

  test('authorization denial does not terminate a valid Supabase login', () {
    final http = File('lib/core/auth/authenticated_http.dart')
        .readAsStringSync();
    final meStart = http.indexOf(
      '// A 403 is an authorization decision, not a logout instruction.',
    );
    final meEnd = http.indexOf('if (response.statusCode != 200)', meStart);
    expect(meStart, greaterThanOrEqualTo(0));
    expect(meEnd, greaterThan(meStart));
    final forbiddenBlock = http.substring(meStart, meEnd);
    expect(
      forbiddenBlock,
      contains('InsightFlowOnboardingState.authoritativeDenial'),
    );
    expect(forbiddenBlock, isNot(contains('signOut()')));
    expect(http, contains('if (response.statusCode == 401)'));
    expect(http, contains('_AuthenticationRequiredFailure()'));
  });

  test('company registration locks before session preflight and catches the whole operation', () {
    final company = File('lib/features/auth/company_registration_screen.dart')
        .readAsStringSync();
    final start = company.indexOf('Future<void> _register() async {');
    final end = company.indexOf('Widget _field(', start);
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));
    final registration = company.substring(start, end);
    expect(registration, contains('if (_busy) return;'));
    expect(
      registration.indexOf('_busy = true;'),
      lessThan(registration.indexOf('ensureSession(')),
    );
    expect(
      registration.indexOf('try {'),
      lessThan(registration.indexOf('ensureSession(')),
    );
    expect(registration, contains('organizationServiceRequest('));
    expect(registration, contains('on OrganizationServiceRequestException'));
  });

  test('signup prevents duplicate submissions and onboarding controllers are disposed', () {
    final signup = File('lib/features/auth/sign_up_screen.dart')
        .readAsStringSync();
    final company = File('lib/features/auth/company_registration_screen.dart')
        .readAsStringSync();
    final employee = File(
      'lib/features/auth/employee_profile_onboarding_screen.dart',
    ).readAsStringSync();
    final normalizedSignup = signup.replaceAll('\r\n', '\n');
    final normalizedCompany = company.replaceAll('\r\n', '\n');
    final normalizedEmployee = employee.replaceAll('\r\n', '\n');
    expect(
      normalizedSignup,
      contains('Future<void> _signUp() async {\n    if (_loading) return;'),
    );
    expect(normalizedCompany, contains('_proofNumber,\n    ])'));
    expect(normalizedEmployee, contains('_proofNumber,\n    ])'));
  });

  test(
    'pending invitation lookup and acceptance use Supabase authentication',
    () {
      final http = File('lib/core/auth/authenticated_http.dart')
          .readAsStringSync();
      final onboarding = File(
        'lib/features/auth/organization_onboarding_screen.dart',
      ).readAsStringSync();

      expect(http, contains('/v1/authz/invitations/pending'));
      expect(
        http,
        matches(RegExp(r'fetchInsightFlowPendingInvitations\(\{\s*String\? accessToken,')),
      );
      expect(http, contains(r"headers: {'Authorization': 'Bearer $token'}"));
      expect(
        RegExp(r'fetchInsightFlowPendingInvitations\(\s*accessToken: session\.accessToken,')
            .allMatches(http)
            .length,
        2,
      );
      expect(
        onboarding,
        contains('InsightFlowSupabaseAuthService.ensureSession()'),
      );
      expect(
        onboarding,
        contains('final headers = await supabaseAuthHeaders();'),
      );
      expect(onboarding, contains("invitation['organization_id']?.toString()"));
      expect(onboarding, isNot(contains('firebaseAuthHeaders(')));
      expect(onboarding, isNot(contains('InsightFlowAuthService.currentUser')));
    },
  );

  test('no-membership invitation lookup reuses the authoritative session token', () {
    final http = File('lib/core/auth/authenticated_http.dart')
        .readAsStringSync();
    expect(
      http,
      contains('var token = accessToken?.trim() ?? \'\';'),
    );
    expect(
      http,
      contains(r"headers: {'Authorization': 'Bearer $token'}"),
    );
    final pendingStart = http.indexOf(
      'Future<List<Map<String, dynamic>>> fetchInsightFlowPendingInvitations',
    );
    final pendingEnd = http.indexOf(
      'class _AuthenticationRequiredFailure',
      pendingStart,
    );
    expect(pendingStart, greaterThanOrEqualTo(0));
    expect(pendingEnd, greaterThan(pendingStart));
    final pendingLookup = http.substring(pendingStart, pendingEnd);
    expect(pendingLookup, isNot(contains('supabaseAuthHeaders()')));
  });

  test('transient authorization failures preserve safe diagnostic codes', () {
    final http = File('lib/core/auth/authenticated_http.dart')
        .readAsStringSync();
    final gate = File('lib/features/auth/auth_gate.dart').readAsStringSync();
    expect(http, contains('return lastTransient;'));
    for (final code in [
      'session_unavailable',
      'authorization_request_failed',
      'authorization_response_malformed',
      'invitation_lookup_failed',
      'workspace_id_missing',
      'workspace_membership_inconsistent',
    ]) {
      expect(http, contains("failureCode: '$code'"));
    }
    expect(gate, contains('workspace_lookup_failure code='));
    expect(gate, contains('_workspaceLookupFailureCode'));
  });

  test('transient workspace lookup screen surfaces the safe failure code', () {
    final gate = File('lib/features/auth/auth_gate.dart').readAsStringSync();
    final transientStart = gate.indexOf(
      'case InsightFlowOnboardingState.transientFailure:',
    );
    final denialStart = gate.indexOf(
      'case InsightFlowOnboardingState.authoritativeDenial:',
      transientStart,
    );
    expect(transientStart, greaterThanOrEqualTo(0));
    expect(denialStart, greaterThan(transientStart));
    final transientBlock = gate.substring(transientStart, denialStart);
    expect(
      transientBlock,
      contains('final failureCode = _workspaceLookupFailureCode;'),
    );
    expect(transientBlock, contains(r'Diagnostic code: $failureCode'));
    expect(
      transientBlock,
      contains('ORGANIZATION AUTHORIZATION TEMPORARILY UNAVAILABLE'),
    );
  });

  test('startup waits for authoritative organization lookup before rendering registration', () {
    final http = File('lib/core/auth/authenticated_http.dart')
        .readAsStringSync();
    final gate = File('lib/features/auth/auth_gate.dart').readAsStringSync();

    expect(http, contains('reconcileInsightFlowOnboardingWithRetry'));
    expect(http, contains('maxAttempts = 4'));
    expect(http, contains('InsightFlowOnboardingState.authoritativeDenial'));
    expect(http, contains('InsightFlowOnboardingState.noMembership'));
    expect(gate, contains('_loading = true;'));
    expect(
      gate,
      contains('resolveInsightFlowOnboardingStateFromBackend(widget.user.uid)'),
    );
    expect(gate, contains('if (_loading) return const _AuthLoading();'));
    expect(gate, contains('case InsightFlowOnboardingState.noMembership:'));
    expect(gate, contains('Registration is never the default/fallback state'));
    expect(gate, isNot(contains('_hasCachedWorkspace')));
    expect(gate, isNot(contains('unawaited(_scheduleBackgroundRetry());')));
  });

  test('active invited employees are gated by backend profile completion before Management Cell', () {
    final http = File('lib/core/auth/authenticated_http.dart')
        .readAsStringSync();
    final gate = File('lib/features/auth/auth_gate.dart').readAsStringSync();
    // Profile completion is read from the authoritative top-level /me response.
    expect(http, contains("decoded['profile_complete']"));
    expect(http, contains('InsightFlowOnboardingState.profileIncomplete'));
    expect(
      gate,
      contains('case InsightFlowOnboardingState.profileIncomplete:'),
    );
    expect(gate, contains('EmployeeProfileOnboardingScreen('));
    expect(gate, contains('case InsightFlowOnboardingState.activeMember:'));
    expect(gate, contains('ManagementShell()'));
  });

  test('authoritative /me top-level state controls onboarding before workspace details', () {
    final http = File('lib/core/auth/authenticated_http.dart')
        .readAsStringSync();
    final gate = File('lib/features/auth/auth_gate.dart').readAsStringSync();

    expect(http, contains("decoded['membership_status']"));
    expect(http, contains("decoded['profile_complete']"));
    expect(http, contains("decoded['role_ids']"));
    expect(http, contains("decoded['workspaces']"));
    expect(http, contains("if (membershipStatus == 'active')"));
    expect(http, contains("if (profileComplete != true)"));
    expect(http, contains('InsightFlowOnboardingState.profileIncomplete'));
    expect(http, isNot(contains("selected.containsKey('profile_complete')")));
    expect(http, isNot(contains("_roleIdsFromWorkspace")));
    expect(gate, contains('_authoritativeWorkspaceId'));
    expect(gate, contains('workspaceId: _authoritativeWorkspaceId ?? \'\''));
  });

  test(
    'active employee with missing profile_complete cannot become activeMember',
    () {
      final http = File('lib/core/auth/authenticated_http.dart')
          .readAsStringSync();
      final profileGuard = http.indexOf('if (profileComplete != true)');
      final activeReturn = http.indexOf(
        'InsightFlowOnboardingState.activeMember',
        profileGuard,
      );

      expect(profileGuard, greaterThanOrEqualTo(0));
      expect(activeReturn, greaterThan(profileGuard));
      expect(
        http.substring(profileGuard, activeReturn),
        contains('InsightFlowOnboardingState.profileIncomplete'),
      );
    },
  );

  test(
    'stale cached workspace cannot bypass authoritative profileIncomplete',
    () {
      final http = File('lib/core/auth/authenticated_http.dart')
          .readAsStringSync();
      final activeBranch = http.indexOf("if (membershipStatus == 'active')");
      final profileGuard = http.indexOf(
        'if (profileComplete != true)',
        activeBranch,
      );

      expect(activeBranch, greaterThanOrEqualTo(0));
      expect(profileGuard, greaterThan(activeBranch));
      expect(
        http.substring(activeBranch, profileGuard),
        contains('setInsightFlowWorkspaceId(uid, authoritativeWorkspaceId)'),
      );
      expect(
        http.substring(profileGuard, profileGuard + 260),
        contains('InsightFlowOnboardingState.profileIncomplete'),
      );
    },
  );

  test('active members route according to authoritative role, with employee analysis access', () {
    final gate = File('lib/features/auth/auth_gate.dart').readAsStringSync();
    final activeStart = gate.indexOf(
      'case InsightFlowOnboardingState.activeMember:',
    );
    final pendingStart = gate.indexOf(
      'case InsightFlowOnboardingState.pendingInvitation:',
      activeStart,
    );

    expect(activeStart, greaterThanOrEqualTo(0));
    expect(pendingStart, greaterThan(activeStart));
    final activeBlock = gate.substring(activeStart, pendingStart);
    expect(activeBlock, contains('resolveInsightFlowLandingRole'));
    expect(activeBlock, contains("case 'branch_head':"));
    expect(activeBlock, contains("case 'manager':"));
    expect(activeBlock, contains("case 'employee':"));
    final employeeBlock = activeBlock.substring(
      activeBlock.indexOf("case 'employee':"),
      activeBlock.indexOf("case 'external_viewer':"),
    );
    expect(employeeBlock, contains('isRunningInsideOffice'));
    expect(employeeBlock, contains('analysisAuthorized: _excelAnalysisAuthorized'));
    expect(employeeBlock, contains('ManagedDatasetAccessWorkspace(memberView: true)'));
    final datasets = File('lib/features/auth/managed_dataset_access_workspace.dart').readAsStringSync();
    expect(datasets, contains("_memberPermissions.contains('analysis.run')"));
    expect(datasets, contains('managedWorkingCopyId: workingCopyId'));
    expect(datasets, contains('authorized: _analysisAllowed && !widget.readOnly'));
    expect(activeBlock, contains("case 'external_viewer':"));
    expect(activeBlock, contains('ManagedDatasetAccessWorkspace('));
    expect(activeBlock, contains('readOnly: true'));

    final management = File('lib/features/auth/management_shell.dart')
        .readAsStringSync();
    expect(management, contains("contextData['role_ids']"));
    expect(management, contains("'organization_owner'"));
    // The shared shell retains a legacy employee access-policy mapping;
    // routing and invitation-role contracts are asserted separately.
  });

  test(
    'profile onboarding uses dropdowns without phone OTP and without email OTP',
    () {
      final registration = File(
        'lib/features/auth/company_registration_screen.dart',
      ).readAsStringSync();
      final employee = File(
        'lib/features/auth/employee_profile_onboarding_screen.dart',
      ).readAsStringSync();
      final geo = File('lib/core/profile/profile_geo_data.dart')
          .readAsStringSync();
      expect(registration, contains('Country *'));
      expect(registration, contains('State / Province / Region *'));
      expect(registration, contains('ID Proof Type *'));
      expect(registration, contains('phone_country_calling_code'));
      expect(registration, isNot(contains('EMAIL OTP')));
      expect(employee, contains('Country *'));
      expect(employee, contains('State / Province / Region *'));
      expect(employee, contains("label: 'COUNTRY CODE *'"));
      expect(employee, isNot(contains('Email OTP')));
      expect(employee, isNot(contains("_field('Address Line 2'")));
      expect(geo, contains('subdivisionsForCountry'));
      expect(geo, contains('allCountries'));
      expect(geo, contains('idProofOptions'));
    },
  );

  test(
    'confirmation callback errors are rendered as a usable InsightFlow route',
    () {
      final gate = File('lib/features/auth/auth_gate.dart').readAsStringSync();
      final handler = File('lib/core/auth/oauth_callback_cleanup_logic.dart').readAsStringSync();
      expect(gate, contains('insightFlowRedirectError(Uri.base)'));
      expect(handler, contains('uri.fragment'));
      expect(handler, contains('uri.queryParameters'));
      expect(handler, contains('otp_expired'));
      expect(handler, contains('This email link has expired'));
      expect(gate, contains('_SupabaseRedirectErrorScreen'));
    },
  );

  test('company registration explains branch identity and initial role', () {
    final source = File('lib/features/auth/company_registration_screen.dart')
        .readAsStringSync();

    expect(source, contains('initial Branch Head'));
    expect(source, contains('AUTO-GENERATED'));
    expect(source, isNot(contains("'employee_id':")));
    expect(source, contains("decoded['employee_id']"));
    expect(source, contains('Special characters are allowed.'));
    expect(source, contains('widget.onCompleted()'));
    expect(source, isNot(contains('ManagementShell')));
    expect(source, isNot(contains('Navigator.of(context).pushReplacement')));
  });

  test('management analysis route uses the existing DataScreen and returns to ManagementShell', () {
    final navigation = File('lib/features/auth/management_navigation.dart')
        .readAsStringSync();
    final dataScreen = File('lib/features/dashboard/data_screen.dart')
        .readAsStringSync();

    expect(navigation, contains('DataScreen('));
    expect(navigation, contains('const ManagementShell()'));
    expect(navigation, contains('required bool authorized'));
    expect(navigation, contains('if (!authorized)'));
    expect(dataScreen, contains('analysisAuthorized = false'));
    expect(dataScreen, contains('if (!widget.analysisAuthorized)'));
    expect(dataScreen, contains('openInsightFlowManagement(context)'));
  });

  test('protected Supabase headers restore or refresh the current session', () {
    final http = File('lib/core/auth/authenticated_http.dart')
        .readAsStringSync();

    expect(
      http,
      contains(
        'final session = await InsightFlowSupabaseAuthService.ensureSession();',
      ),
    );
    expect(http, contains('final token = session?.accessToken;'));
    expect(
      http,
      contains("throw StateError('Supabase authentication required.')"),
    );
  });

  test('execute pipeline uses the shared dock glass constants', () {
    final execute = File('lib/features/dashboard/execute_pipeline_fab.dart')
        .readAsStringSync();
    final dock = File('lib/widgets/shared/dock_glass_material.dart')
        .readAsStringSync();

    for (final constant in [
      'kDockLightIntensity',
      'kDockRefractiveIndex',
      'kDockSaturation',
    ]) {
      expect(dock, contains(constant));
      expect(execute, contains(constant));
    }
    expect(
      execute,
      contains("import '../../widgets/shared/dock_glass_material.dart'"),
    );
  });
  test('management Data Access is an integrated managed dataset workspace', () {
    final shell = File('lib/features/auth/management_shell.dart')
        .readAsStringSync();
    final workspace = File(
      'lib/features/auth/managed_dataset_access_workspace.dart',
    ).readAsStringSync();

    expect(shell, contains('ManagedDatasetAccessWorkspace'));
    expect(shell, isNot(contains("actionLabel: 'OPEN MANAGED DATASETS'")));
    expect(workspace, contains('/v1/managed-datasets'));
    final grid = workspace.substring(workspace.indexOf('Future<void> _select('),
        workspace.indexOf('Future<void> _requestCopy('));
    final rows = grid.indexOf("_get(path + '/rows?'");
    final fallback = grid.indexOf('if (names == null)');
    expect(rows, greaterThanOrEqualTo(0));
    expect(fallback, greaterThan(rows));
    expect(grid.indexOf('/profile?'), greaterThan(fallback));
    expect(grid, contains("page['column_names']"));
    expect(grid, contains('selection == _selectionGeneration'));
    expect(workspace, contains('/rows?'));
    expect(workspace, contains("'limit=' + pageSize.toString()"));
    expect(workspace, contains('/working-copies'));
    expect(workspace, contains('/v1/authz/datasets/grants'));
    expect(workspace, contains('openInsightFlowAnalysis(context'));
    expect(workspace, contains('DOWNLOAD CSV'));
  });

  test('managed dataset backend reads physical tables when data_table_name is present', () {
    final repository = File('../../datasets/repository.py').readAsStringSync();
    final physical = File('../../datasets/physical_table.py')
        .readAsStringSync();

    expect(
      repository,
      contains('if version is None or not version.data_table_name'),
    );
    expect(repository, contains('version.data_table_name'));
    expect(repository, contains('schema="managed_data"'));
    expect(repository, contains('offset(max(0, offset))'));
    expect(repository, contains('limit(min(max(1, limit), 10000))'));
    expect(physical, contains('PHYSICAL_SCHEMA = "managed_data"'));
    expect(physical, contains('def physical_table_name(version_pk: str)'));
  });

  test(
    'all website password creation and change flows enforce the shared policy',
    () {
      final sourceByFlow = <String, String>{
        'Sign in and signup': File('lib/features/auth/sign_in_screen.dart')
            .readAsStringSync(),
        'Standalone signup': File('lib/features/auth/sign_up_screen.dart')
            .readAsStringSync(),
        'Employee invitation password setup': File(
          'lib/features/auth/employee_invitation_password_setup_screen.dart',
        ).readAsStringSync(),
        'Account password change': File(
          'lib/features/auth/account_management_screen.dart',
        ).readAsStringSync(),
      };

      for (final entry in sourceByFlow.entries) {
        expect(entry.value, contains('insightFlowPasswordIsValid(password)'), reason: entry.key);
      }
    },
  );
}
