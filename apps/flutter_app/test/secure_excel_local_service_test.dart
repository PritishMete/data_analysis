import 'package:flutter_test/flutter_test.dart';

import '../lib/core/services/secure_excel_local_service.dart';

void main() {
  test('routes order and delay questions to the local Excel engine', () {
    for (final query in [
      'What share of orders are loss-making?',
      'What is the 90th percentile delay in days?',
      'Which payment statuses create the most delays?',
      'Which day of the week has the highest delay rate?',
      'What is the on-time delivery rate?',
      'What is the average profit by delay days?',
      'How many order lines are there in total?',
      'Can we predict late deliveries before fulfillment?',
    ]) {
      expect(SecureExcelLocalService.supportsQuery(query), isTrue, reason: query);
    }
  });

  test('extracts product IDs locally without requiring a scan verb', () {
    expect(SecureExcelLocalService.supportsQuery(
      'Extract the product ID from product_link, place product_id as the first '
      'column, and use it as the unique ID. Write the result to a new worksheet '
      'without changing the source.',
    ), isTrue);
    expect(SecureExcelLocalService.isLinkExtraction('Show product_link'), isFalse);
  });

  test('routes missing plus duplicate quality questions to local secure Excel', () {
    expect(
      SecureExcelLocalService.supportsQuery(
        'Check for missing values and duplicate restaurant IDs',
      ),
      isTrue,
    );
    expect(
      SecureExcelLocalService.supportsQuery(
        'Find blank values and duplicated outlet IDs',
      ),
      isTrue,
    );
  });

  test('routes grouped count questions to local secure Excel', () {
    for (final query in [
      'Show the number of restaurants in each city',
      'Count restaurants per city',
      'How many restaurants are there by city?',
      'Group restaurants by city and count them',
    ]) {
      expect(SecureExcelLocalService.supportsQuery(query), isTrue, reason: query);
    }
  });

  test('does not route unrelated analytical questions to local secure Excel', () {
    expect(
      SecureExcelLocalService.supportsQuery('Compare average rating by city'),
      isFalse,
    );
    expect(
      SecureExcelLocalService.supportsQuery('Show restaurants with online delivery'),
      isFalse,
    );
  });

  test('secure Excel local service is loopback-only', () {
    expect(SecureExcelLocalService.baseUrl, 'http://127.0.0.1:8000');
    expect(SecureExcelLocalService.baseUrl, isNot(contains('data-analysis-oajs.onrender.com')));
  });
}
