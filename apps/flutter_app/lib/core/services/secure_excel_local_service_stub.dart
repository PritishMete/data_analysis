/// Non-web implementation. Excel secure query execution is provided by the
/// web implementation because it must operate on the live Office worksheet.
import 'package:flutter/widgets.dart';

import 'delivery_query.dart';
import 'link_extraction.dart';

class SecureExcelLocalService {
  static bool isLinkExtraction(String text) => matchesLinkExtraction(text);
  static const String baseUrl = 'http://127.0.0.1:8000';

  static Future<Map<String, dynamic>?> visibleSupply(String query) async => null;

  static bool supportsQuery(String text) {
    if (isLinkExtraction(text)) return true;
    final lower = text.trim().toLowerCase();
    if (isDeliveryAnalysis(text)) return true;
    final hasCheckVerb = RegExp(r'\b(?:check|inspect|find|show|report|identify)\b').hasMatch(lower);
    final hasMissing = RegExp(r'\b(?:missing|null|blank|empty)\b').hasMatch(lower);
    final hasDuplicate = RegExp(r'\b(?:duplicate|duplicates|duplicated)\b').hasMatch(lower);
    if (hasCheckVerb && hasMissing && hasDuplicate) return true;
    final hasCount = RegExp(r'\b(?:count|how many|number of)\b').hasMatch(lower);
    final hasGrouping = RegExp(r'\b(?:each|per|by|group(?:ed)?\s+by)\b').hasMatch(lower);
    return hasCount && hasGrouping;
  }

  static void registerDialogContext(BuildContext Function() contextProvider) {}

  static Future<Map<String, dynamic>> execute({
    required List<List<dynamic>> sourceRows,
    required String query,
  }) async {
    return {
      'success': false,
      'route': 'operation',
      'error': 'Secure Excel worksheet operations are available only in the Office web host.',
    };
  }
}
