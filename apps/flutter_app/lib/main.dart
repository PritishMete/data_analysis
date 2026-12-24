// lib/main.dart
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'core/auth/supabase_auth_service.dart';
import 'features/auth/auth_gate.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'core/interop/office_host.dart';
import 'core/services/backend_heartbeat.dart';
import 'core/services/diagnostic_telemetry_service.dart';
import 'core/auth/excel_auth_diagnostics.dart';

@pragma('vm:entry-point')
void callbackDispatcher() {}

@pragma('vm:entry-point')
void alarmDispatcher() {}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Report unhandled application errors centrally using only safe error types.
  // Never upload exception text, stack traces, user data, or request contents.
  final previousFlutterErrorHandler = FlutterError.onError;
  FlutterError.onError = (details) {
    InsightFlowDiagnosticTelemetry.record(
      category: 'application_error',
      status: 'failed',
      stage: 'flutter_framework_error',
      component: 'flutter_app',
      code: details.exception.runtimeType.toString(),
    );
    previousFlutterErrorHandler?.call(details);
  };
  final previousPlatformErrorHandler = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stackTrace) {
    InsightFlowDiagnosticTelemetry.record(
      category: 'application_error',
      status: 'failed',
      stage: 'uncaught_async_error',
      component: 'flutter_app',
      code: error.runtimeType.toString(),
    );
    return previousPlatformErrorHandler?.call(error, stackTrace) ?? false;
  };

  await LiquidGlassWidgets.initialize();

  // Supabase Auth is the only supported authentication provider.
  // A provider initialization failure is handled by AuthGate as a signed-out
  // state; it must never switch the application to a different identity system.
  try {
    await InsightFlowSupabaseAuthService.initialize();
    InsightFlowSupabaseAuthService.logSafeStatus();
  } catch (error, stackTrace) {
    InsightFlowDiagnosticTelemetry.record(
      category: 'authentication',
      status: 'failed',
      stage: 'supabase_initialization_failed',
      component: 'supabase_auth',
      code: error.runtimeType.toString(),
    );
    debugPrint('[supabase-auth] initialization failed: ${error.runtimeType}');
    debugPrintStack(stackTrace: stackTrace);
  }

  runApp(const InsightFlowApp());
}

class InsightFlowApp extends StatelessWidget {
  const InsightFlowApp({super.key});

  /// Detect if device has low available memory.
  ///
  /// Returns:
  /// - `true` on Android (assume memory-constrained, disable shaders)
  /// - `false` on web (no shader memory constraints)
  /// - `false` on iOS/desktop (sufficient memory for shaders)
  ///
  /// This prevents OutOfMemory crashes by using BackdropFilter-only
  /// (GlassQuality.minimal) rendering on constrained devices.
  bool _isLowMemoryDevice() {
    // Web has no memory constraints from shader rendering
    // (web uses Skia/CanvasKit which handles shaders differently)
    if (kIsWeb) return false;

    // dart:io is only available on native platforms (Android, iOS, desktop)
    // On web, this code path never executes
    if (!Platform.isAndroid) return false;

    // Conservative: assume Android phones may be memory-constrained
    // (typical Android heap: 256-512MB; shaders can add 40-60MB overhead)
    return true;
  }

  @override
  Widget build(BuildContext context) {
    // Office Add-in task panes run inside a WebView2 instance that, on some
    // machines, doesn't reliably support the fragment shaders that
    // GlassQuality.standard/premium depend on — GlassContainer/GlassCard
    // surfaces then paint as solid blank blocks instead of throwing a
    // catchable error (this doesn't happen in a plain Chrome tab, which is
    // why "flutter run -d chrome" during development looks fine while the
    // real Excel Add-in doesn't). GlassQuality.minimal is the only tier that
    // never touches a shader (BackdropFilter-only). Hosted Flutter Web is
    // also forced onto this tier because browser/WebGL shader failures can
    // otherwise turn dynamically-built analysis cards into blank white
    // surfaces. Excel Add-in and browser web therefore use the same robust
    // non-fragment-shader rendering path; native desktop/mobile keeps the
    // richer shader path where supported.
    final officeHost = isRunningInsideOffice;
    final lowMemory = _isLowMemoryDevice();
    final shouldForceMinimal = officeHost || lowMemory || kIsWeb;

    return LiquidGlassWidgets.wrap(
      adaptiveQuality: !shouldForceMinimal,
      theme: GlassThemeData(
        // Force dark — this app is a dark liquid glass surface regardless
        // of system brightness.
        brightness: Brightness.dark,
        dark: GlassThemeVariant(
          settings: const GlassThemeSettings(
            glassColor: Color(0x1FFFFFFF), // ~12% white
            thickness: 20,
            blur: 14,
            refractiveIndex: 0.9,
            saturation: 1.2,
            ambientStrength: 0.4,
            lightIntensity: 0.8,
          ),
          quality: shouldForceMinimal
              ? GlassQuality.minimal
              : GlassQuality.standard,
        ),
      ),
      child: CupertinoApp(
        title: 'InsightFlow',
        debugShowCheckedModeBanner: false,
        theme: const CupertinoThemeData(brightness: Brightness.dark),
        // CupertinoApp only wires up Cupertino localizations by default.
        // This app also uses Material widgets (Scaffold, DropdownButton,
        // SnackBar/ScaffoldMessenger) throughout, so those delegates must
        // be added explicitly — without them you get "No MaterialLocalizations
        // found" for any Material widget that needs one.
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => Theme(
          data: ThemeData(
            brightness: Brightness.dark,
            useMaterial3: true,
            scaffoldBackgroundColor: const Color(
              0xFF020715,
            ), // deep navy, matches glass_settings.dart
            fontFamily: 'SFPro', // swap out the old 'Courier' tech-console font
          ),
          // Provide the Material messenger for Scaffolds hosted by CupertinoApp.
          child: ScaffoldMessenger(
            // CupertinoApp can provide a null child during its first builder
            // pass. Keep startup renderable instead of turning that transient
            // state into a release-only null-check crash and blank page.
            child: ExcelDiagnosticsOverlay(
              child: BackendHeartbeatHost(
                child: kIsWeb
                    ? SelectionArea(
                        child: ScrollConfiguration(
                          behavior: const _WebBounceScrollBehavior(),
                          child: child ?? const SizedBox.shrink(),
                        ),
                      )
                    : child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        ),
        home: const AuthGate(),
      ),
    );
  }
}


class _WebBounceScrollBehavior extends MaterialScrollBehavior {
  const _WebBounceScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}
