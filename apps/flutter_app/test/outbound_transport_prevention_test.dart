import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:liquid_glass_widgets/core/security/privacy_mode.dart';
import 'package:liquid_glass_widgets/core/services/agentic_cleaning_service.dart';
import 'package:liquid_glass_widgets/core/services/agentic_command_executor.dart';
import 'package:liquid_glass_widgets/core/services/ai_command_executor.dart';
import 'package:liquid_glass_widgets/core/services/chat_reasoning_service.dart';
import 'package:liquid_glass_widgets/core/services/conversation_state_service.dart';
import 'package:liquid_glass_widgets/core/services/data_cleaning_service.dart';
import 'package:liquid_glass_widgets/core/services/diagnostic_telemetry_service.dart';
import 'package:liquid_glass_widgets/core/services/file_upload_handler_fixed.dart';
import 'package:liquid_glass_widgets/core/services/local_categorization_service.dart';
import 'package:liquid_glass_widgets/core/services/location_detection_service.dart';
import 'package:liquid_glass_widgets/core/services/powerbi_detail_analysis_service.dart';

class RecordingClient extends http.BaseClient {
  int sendCount = 0;
  final requests = <http.BaseRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    sendCount++;
    requests.add(request);
    return http.StreamedResponse(
      const Stream<List<int>>.empty(),
      200,
      request: request,
    );
  }
}

PlatformFile _datasetFile() => PlatformFile(
  name: 'customers.csv',
  size: 12,
  bytes: Uint8List.fromList(const [1, 2, 3]),
);

void main() {
  setUp(PrivacyConsent.revokeAll);

  test(
    'Power BI multipart is never handed to the client without consent',
    () async {
      final client = RecordingClient();
      final future = PowerBiDetailAnalysisService(
        client: client,
      ).analyze([_datasetFile()]);

      expect(future, throwsA(isA<PrivacyConsentDenied>()));
      await future.catchError((_) => <String, dynamic>{});
      expect(client.sendCount, 0);
    },
  );

  test('cleaning multipart paths stop before transport', () async {
    final client = RecordingClient();
    final result = await DataCleaningService.cleanData(
      fileBytes: const [1, 2, 3],
      fileName: 'rows.csv',
      client: client,
    );
    expect(result.success, isFalse);
    expect(result.error, isNotNull);
    expect(client.sendCount, 0);

    final agentic = await AgenticCleaningService.cleanWithQuery(
      fileBytes: const [1, 2, 3],
      fileName: 'rows.csv',
      query: 'fill missing values',
      client: client,
    );
    expect(agentic.success, isFalse);
    expect(agentic.error, isNotNull);
    expect(client.sendCount, 0);
  });

  test(
    'cleaning preview and chat planning stop before JSON transport',
    () async {
      final client = RecordingClient();
      final preview = await AgenticCleaningService.previewSteps(
        text: 'fill missing values',
        availableColumns: const ['amount'],
        client: client,
      );
      expect(preview['step_count'], 0);

      final chat = ChatReasoningService(
        client: client,
      ).plan('profile the customer file', [_datasetFile()]);
      if (secureLocalOnly) {
        expect(await chat, isNull);
      } else {
        expect(chat, throwsA(isA<PrivacyConsentDenied>()));
        try {
          await chat;
        } catch (_) {}
      }
      expect(client.sendCount, 0);
    },
  );

  test(
    'conversation, location, and command JSON paths stop before transport',
    () async {
      final client = RecordingClient();
      final conversation = ConversationStateService(
        client: client,
        baseUri: Uri.parse('https://remote.example'),
      );
      final meta = conversation.meta('help me understand this report');
      if (secureLocalOnly) {
        expect((await meta)['error'], contains('SECURE_LOCAL_ONLY'));
      } else {
        expect(meta, throwsA(isA<PrivacyConsentDenied>()));
        await meta.catchError((_) => <String, dynamic>{});
      }

      final location = await detectMissingLocations(
        columns: const ['city'],
        rows: const [
          {'city': 'Delhi'},
        ],
        client: client,
      );
      expect(location['success'], isFalse);

      final command = await executeNaturalCommand(
        userText: 'show preview',
        availableColumns: const ['city'],
        availableSheets: const ['Sheet1'],
        client: client,
      );
      if (secureLocalOnly) {
        expect(command['success'], isTrue);
      } else {
        expect(command['success'], isFalse);
      }

      final correction = await submitCorrection(
        text: 'show preview',
        wrongIntent: 'unknown',
        correctIntent: 'show_preview',
        client: client,
      );
      expect(correction, isFalse);
      expect(client.sendCount, 0);
    },
  );

  test('agentic command categories stop before every JSON transport', () async {
    final client = RecordingClient();
    final command = await parseAgenticCommand(
      userText: 'do something unsupported',
      availableColumns: const ['city'],
      availableSheets: const ['Sheet1'],
      client: client,
    );
    expect(command['action'], isNotNull);

    final plan = await parseAgenticFilterPlan(
      userText: 'do something unsupported',
      availableColumns: const ['city'],
      client: client,
    );
    expect(plan['success'], isFalse);

    final intent = await parseAgenticFilterIntent(
      redactedQuery: 'do something unsupported',
      client: client,
    );
    expect(intent['success'], isFalse);

    final categorization = await executeAgenticCategorization(
      userText: 'categorize the rows',
      rows: const [
        {'country': 'India'},
      ],
      categorize: const {'sourceColumn': 'country'},
      client: client,
    );
    if (secureLocalOnly) {
      expect(categorization['local'], isTrue);
    } else {
      expect(categorization['success'], isFalse);
    }

    final sheetName = await suggestAgenticSheetName(
      query: 'customer analysis',
      operation: 'analysis',
      client: client,
    );
    if (secureLocalOnly) {
      expect(sheetName, isNotNull);
    } else {
      expect(sheetName, isNull);
    }
    expect(client.sendCount, 0);
  });

  test('currency-rate lookup stops before the non-multipart GET', () async {
    final client = RecordingClient();
    final future = LocalCategorizationService.execute(
      sourceRows: const [
        ['Amount USD'],
        [10],
      ],
      sourceColumns: const ['Amount USD'],
      allColumns: false,
      targetCurrency: 'INR',
      client: client,
    );
    if (secureLocalOnly) {
      expect(future, throwsA(isA<StateError>()));
    } else {
      expect(future, throwsA(isA<PrivacyConsentDenied>()));
    }
    try {
      await future;
      fail('currency lookup should have been blocked');
    } catch (error) {
      if (secureLocalOnly) {
        expect(error, isA<StateError>());
      } else {
        expect(error, isA<PrivacyConsentDenied>());
      }
    }
    expect(client.sendCount, 0);
  });

  test('Dio file upload stops before the post hand-off', () async {
    final temp = await Directory.systemTemp.createTemp('insightflow-upload');
    final file = File('${temp.path}${Platform.pathSeparator}rows.csv');
    await file.writeAsBytes(const [1, 2, 3]);
    var dioPostCount = 0;
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            dioPostCount++;
            handler.next(options);
          },
        ),
      );
    try {
      final future = FileUploadHandler(
        dio: dio,
      ).uploadLargeFile(file.path, onProgress: (_, _) {});
      if (secureLocalOnly) {
        final result = await future;
        expect(result['success'], isFalse);
      } else {
        expect(future, throwsA(isA<PrivacyConsentDenied>()));
        await future.catchError((_) => <String, dynamic>{});
      }
      expect(dioPostCount, 0);
    } finally {
      await temp.delete(recursive: true);
    }
  });

  test('diagnostics remain separately consented and sanitized', () async {
    final destination = Uri.parse('https://diagnostics.example/events');
    final request = InsightFlowDiagnosticTelemetry.consentRequestFor(
      destination,
    );
    expect(request.operation, PrivacyOperation.telemetry);
    expect(PrivacyConsent.has(request), isFalse);
    InsightFlowDiagnosticTelemetry.record(
      category: 'test',
      status: 'failed',
      stage: 'network',
      component: 'test',
      metadata: const {
        'http_status': 500,
        'response_body': 'must not be transmitted',
      },
    );
    await Future<void>.delayed(Duration.zero);
    expect(PrivacyConsent.has(request), isFalse);
  });
}
