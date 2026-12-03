import 'dart:io';

import 'package:test/test.dart';

String source(String path) => File(path).readAsStringSync();

void main() {
  test('onboarding and sign-up share the split-screen viewport layout', () {
    final scaffold = source('lib/features/auth/figma_auth_widgets.dart');
    expect(scaffold, contains('auth-right-panel-scroll'));
    expect(scaffold, contains('auth-compact-scroll'));
    expect(scaffold, contains('leftPanelWidth = 720'));
    expect(scaffold, contains('rightPanelWidth = 720'));
    for (final path in [
      'lib/features/auth/company_registration_screen.dart',
      'lib/features/auth/employee_profile_onboarding_screen.dart',
      'lib/features/auth/organization_onboarding_screen.dart',
      'lib/features/auth/sign_up_screen.dart',
      'lib/features/auth/employee_invitation_password_setup_screen.dart',
    ]) {
      expect(source(path), contains('FigmaAuthFormScaffold('), reason: path);
      expect(source(path), isNot(contains('AuthGlassScaffold(')), reason: path);
    }
  });

  test('profile selectors support keyboard navigation and searchable selection', () {
    final widgets = source('lib/core/profile/profile_form_widgets.dart');
    final glassField = source('lib/widgets/input/glass_text_field.dart');
    final company = source('lib/features/auth/company_registration_screen.dart');
    final employee =
        source('lib/features/auth/employee_profile_onboarding_screen.dart');

    expect(widgets, contains('canRequestFocus: widget.onTap != null'));
    expect(widgets, contains('LogicalKeyboardKey.arrowDown'));
    expect(widgets, contains('LogicalKeyboardKey.arrowUp'));
    expect(widgets, contains('LogicalKeyboardKey.numpadEnter'));
    expect(widgets, contains('autofocus: true'));
    expect(widgets, contains('onSubmitted: (_) => selectHighlighted()'));
    expect(widgets, contains('return await showModalBottomSheet'));
    expect(glassField, contains('SizedBox.expand(child: rowContent)'));

    for (final screen in [company, employee]) {
      expect(screen, contains('textInputAction: TextInputAction.next'));
      expect(screen, contains('FocusScope.of(context).nextFocus()'));
    }
  });

  test('Branch Head registration has no email OTP step', () {
    final text = source('lib/features/auth/company_registration_screen.dart');
    expect(text, contains("['Workspace', 'Your profile', 'Review']"));
    expect(text, contains('_profileValid()'));
    expect(text, contains('_reviewStep()'));
    expect(text, contains("'Create your workspace'"));
    expect(text, contains("'Set up your Branch Head profile'"));
    expect(text, contains("'Review before you launch'"));
    expect(text, contains('EMAIL CONFIRMED'));
    expect(text, isNot(contains('sendEmailOtp')));
    expect(text, isNot(contains('verifyEmailOtp')));
    expect(text, isNot(contains('OTP SENT TO EMAIL')));
  });

  test('employee onboarding uses confirmation-link state and without phone OTP', () {
    final text = source('lib/features/auth/employee_profile_onboarding_screen.dart');
    expect(text, isNot(contains('PHONE VERIFIED')));
    expect(text, isNot(contains('SEND OTP')));
    expect(text, isNot(contains('VERIFY PHONE')));
    expect(text, isNot(contains('resendPhoneChangeOtp')));
    expect(text, isNot(contains('verifyPhoneChangeOtp')));
    expect(text, isNot(contains('sendEmailOtp')));
    expect(text, isNot(contains('email OTP')));
  });

  test('profile geography is data-driven and dependent', () {
    final geo = source('lib/core/profile/profile_geo_data.dart');
    final company = source('lib/features/auth/company_registration_screen.dart');
    final employee =
        source('lib/features/auth/employee_profile_onboarding_screen.dart');
    expect(geo, contains('CountryCodes.allCountries'));
    expect(geo, contains('CountryCodes.subdivisionsForCountry'));
    expect(geo, contains('notApplicableState'));
    expect(company, contains("label: 'Country *'"));
    expect(company, contains('Not applicable for this country'));
    expect(employee, contains('Not applicable for this country'));
    expect(company, contains("label: 'State / Province / Region *'"));
    expect(company, contains('_state = _states.isEmpty'));
  });

  test('profile form keeps the requested two-column grid and phone ratio', () {
    final company = source('lib/features/auth/company_registration_screen.dart');
    final employee =
        source('lib/features/auth/employee_profile_onboarding_screen.dart');

    for (final screen in [company, employee]) {
      expect(screen, contains('Widget _phoneInputRow()'));
      expect(screen, contains("label: 'COUNTRY CODE *'"));
      expect(screen, contains("const FigmaAuthLabel('PHONE NUMBER *')"));
      expect(screen, contains("placeholder: 'Phone number'"));
      expect(screen, contains('Expanded(flex: 1, child: countryCode)'));
      expect(screen, contains('Expanded(flex: 2, child: nationalNumber)'));
      expect(screen, contains("_field('Full Name'"));
      expect(screen, contains("_field('Address Line 1'"));
      expect(screen, contains("label: 'Country *'"));
      expect(screen, contains("_field('PIN / Postal Code'"));
      expect(screen, contains("label: 'ID Proof Type *'"));
      expect(screen, contains("'ID Proof Number'"));
      expect(screen, isNot(contains("_field('Address Line 2'")));
      expect(screen, isNot(contains("label: 'PHONE *'")));
      expect(screen, contains('Row('));
      expect(screen, contains('if (constraints.maxWidth < 520)'));
      expect(screen, isNot(contains('ProfileFloatingLabelField(')));

      final layoutStart = screen.indexOf('final rows = <List<Widget>>[');
      final layoutEnd = screen.indexOf('if (constraints.maxWidth < 520)');
      expect(layoutStart, greaterThanOrEqualTo(0));
      expect(layoutEnd, greaterThan(layoutStart));
      final layout = screen.substring(layoutStart, layoutEnd);

      // The runtime rows list is the authoritative desktop/tablet field order.
      // Each of the five row starts must occur exactly once.
      expect(
        layout.split("final rows = <List<Widget>>[").length - 1,
        1,
      );
      final rowMarkers = <String>[
        "_field('Full Name'",
        screen.contains('_emailField()')
            ? '_emailField()'
            : "_readonly('Email'",
        "_field('Address Line 1'",
        "label: 'State / Province / Region *'",
        "label: 'ID Proof Type *'",
      ];
      for (final marker in rowMarkers) {
        expect(
          layout.split(marker).length - 1,
          1,
          reason: 'Expected exactly one profile row marker: $marker',
        );
      }

      final nameIndex = layout.indexOf("_field('Full Name'");
      final employeeIndex = layout.indexOf('_employeeIdInfo()') >= 0
          ? layout.indexOf('_employeeIdInfo()')
          : layout.indexOf("_readonly('Employee ID'");
      final emailIndex = layout.indexOf('_emailField()') >= 0
          ? layout.indexOf('_emailField()')
          : layout.indexOf("_readonly('Email'");
      final phoneIndex = layout.indexOf('_phoneInputRow()');
      final address1Index = layout.indexOf("_field('Address Line 1'");
      final countryIndex = layout.indexOf("label: 'Country *'");
      final stateIndex = layout.indexOf("label: 'State / Province / Region *'");
      final postalIndex = layout.indexOf("_field('PIN / Postal Code'");
      final idTypeIndex = layout.indexOf("label: 'ID Proof Type *'");
      final idNumberIndex = layout.indexOf("'ID Proof Number'");

      expect(nameIndex, lessThan(employeeIndex));
      expect(employeeIndex, lessThan(emailIndex));
      expect(emailIndex, lessThan(phoneIndex));
      expect(phoneIndex, lessThan(address1Index));
      expect(address1Index, lessThan(countryIndex));
      expect(countryIndex, lessThan(stateIndex));
      expect(stateIndex, lessThan(postalIndex));
      expect(postalIndex, lessThan(idTypeIndex));
      expect(idTypeIndex, lessThan(idNumberIndex));
    }

    expect(company, isNot(contains("_field('Employee Number'")));
    expect(company, contains('AUTO-GENERATED'));
    expect(company, isNot(contains("'employee_id': _employeeId")));
  });

  test('address country is names-only while phone country code is separate', () {
    final company = source('lib/features/auth/company_registration_screen.dart');
    final employee =
        source('lib/features/auth/employee_profile_onboarding_screen.dart');
    for (final screen in [company, employee]) {
      expect(screen, contains("label: 'Country *'"));
      expect(screen, contains("showOptionSubtitle: false"));
      expect(screen, contains('Future<void> _pickPhoneCountry()'));
      expect(screen, contains(
        'options: _countries.where((item) => item.subtitle.isNotEmpty).toList()',
      ));
      expect(screen, contains('_country'));
      expect(screen, contains('_phoneCountry'));
      expect(screen, isNot(contains('_country = _phoneCountry')));
      expect(screen, isNot(contains('_phoneCountry = _country')));
    }
  });

  test('phone field stays static and shared field heights remain uniform', () {
    final widgets = source('lib/core/profile/profile_form_widgets.dart');
    final company = source('lib/features/auth/company_registration_screen.dart');
    final employee =
        source('lib/features/auth/employee_profile_onboarding_screen.dart');

    expect(widgets, isNot(contains('ProfileFloatingLabelField')));
    expect(widgets, contains('kProfileFieldHeight'));
    for (final screen in [company, employee]) {
      expect(screen, contains('height: kProfileFieldHeight'));
      expect(screen, contains("placeholder: 'Phone number'"));
      expect(screen, isNot(contains('AnimatedPositioned')));
      expect(screen, isNot(contains('AnimatedDefaultTextStyle')));
      expect(screen, contains('Expanded(flex: 1, child: countryCode)'));
      expect(screen, contains('Expanded(flex: 2, child: nationalNumber)'));
    }
  });


  test('phone payload and E.164 normalization remain unchanged', () {
    final company = source('lib/features/auth/company_registration_screen.dart');
    final employee = source('lib/features/auth/employee_profile_onboarding_screen.dart');
    for (final screen in [company, employee]) {
      expect(screen, contains('_phoneCountry!.subtitle'));
      expect(screen, contains("_phone.text.replaceAll(RegExp(r'\\D'), '')"));
      expect(screen, contains("'phone_country_calling_code'"));
      expect(screen, contains("'phone_national_number'"));
      expect(screen, contains("'phone': phone"));
      expect(screen, contains('return dial + national;'));
    }
  });

  test('address country and phone calling code remain independent selectors', () {
    final company = source('lib/features/auth/company_registration_screen.dart');
    final employee = source('lib/features/auth/employee_profile_onboarding_screen.dart');
    for (final screen in [company, employee]) {
      expect(screen, contains("label: 'Country *'"));
      expect(screen, contains('Future<void> _pickPhoneCountry()'));
      expect(screen, contains('options: _countries.where((item) => item.subtitle.isNotEmpty).toList()'));
      expect(screen, contains('_country'));
      expect(screen, contains('_phoneCountry'));
      expect(screen, isNot(contains('_country = _phoneCountry')));
      expect(screen, isNot(contains('_phoneCountry = _country')));
    }
  });

  test('profile UI omits address line 2 while preserving ID-provided semantics', () {
    final company = source('lib/features/auth/company_registration_screen.dart');
    final employee = source('lib/features/auth/employee_profile_onboarding_screen.dart');
    expect(company, isNot(contains("'Address Line 2'")));
    expect(employee, isNot(contains("'Address Line 2'")));
    expect(employee, contains('ID PROOF • PROVIDED'));
    expect(company, isNot(contains('ID PROOF VERIFIED')));
    expect(employee, isNot(contains('ID PROOF VERIFIED')));
  });

  test('confirmation redirect failures get a user-facing route', () {
    final gate = source('lib/features/auth/auth_gate.dart');
    expect(gate, contains('otp_expired'));
    expect(gate, contains('This confirmation link has expired.'));
    expect(gate, contains('CONTINUE TO SIGN IN'));
  });

  test('management detail keeps the requested profile fields', () {
    final shell = source('lib/features/auth/management_shell.dart');
    expect(shell, contains("ADDRESS LINE 1"));
    expect(shell, contains("ADDRESS LINE 2"));
    expect(shell, contains("PIN / POSTAL CODE"));
    expect(shell, contains("BRANCH HEAD"));
    expect(shell, contains("MANAGER"));
  });
}
