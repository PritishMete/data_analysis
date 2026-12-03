import 'package:flutter_test/flutter_test.dart';

import 'package:liquid_glass_widgets/core/auth/supabase_auth_service.dart';
import 'package:liquid_glass_widgets/core/config/backend_origin.dart';

void main() {
  test('uses a supplied origin and removes trailing slash', () {
    expect(
      normalizeInsightFlowBackendOrigin('https://api.example.test///'),
      'https://api.example.test',
    );
  });

  test('empty configuration uses the Render rollback fallback', () {
    expect(
      normalizeInsightFlowBackendOrigin(''),
      insightFlowDefaultBackendOrigin,
    );
  });

  test('rejects endpoint paths, query strings, fragments, and credentials', () {
    for (final value in <String>[
      'https://api.example.test/v1',
      'https://api.example.test?x=1',
      'https://api.example.test/#fragment',
      'https://user:password@api.example.test',
    ]) {
      expect(
        normalizeInsightFlowBackendOrigin(value),
        insightFlowDefaultBackendOrigin,
      );
    }
  });

  test('staging rejects missing, invalid, or production backend origins', () {
    for (final invalid in <String>[
      '',
      'https://data-analysis-oajs.onrender.com',
      'https://data-analysis-oajs.onrender.com/',
      'http://staging.example.test',
      'https://staging.example.test/api',
      'https://user:secret@staging.example.test',
      'https://data-analysis-oajs.onrender.com.',
      'https://insightflow-api.jaiphotoshoot.workers.dev',
      'https://zfdgwnipdyrpbardqoql.supabase.co',
      'https://localhost',
      'https://127.0.0.1',
    ]) {
      expect(
        () => normalizeInsightFlowBackendOrigin(invalid, stagingBuild: true),
        throwsStateError,
        reason: 'unsafe staging backend: $invalid',
      );
    }
    expect(
      normalizeInsightFlowBackendOrigin(
        'https://isolated.example.test/',
        stagingBuild: true,
      ),
      'https://isolated.example.test',
    );
  });

  test('staging auth redirects stay on the approved HTTPS origin', () {
    const origin = 'https://isolated.example.test';
    final callback = Uri.parse('$origin/callback?dialog=1');
    expect(InsightFlowSupabaseConfig.stagingRedirect(origin, callback), callback.toString());
    for (final invalid in ['', 'http://isolated.example.test', 'https://insightflow-3e8.pages.dev']) {
      expect(() => InsightFlowSupabaseConfig.stagingRedirect(origin, Uri.parse(invalid)), throwsStateError);
    }
  });

  test('supports endpoint composition from the normalized origin', () {
    final origin = normalizeInsightFlowBackendOrigin(
      'https://api.example.test/',
    );
    expect('$origin/v1/build-info', 'https://api.example.test/v1/build-info');
  });
}
