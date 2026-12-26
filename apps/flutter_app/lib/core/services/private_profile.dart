// Only correct a closed, read-only grammar. Never rewrite filters or edits.
const _aliases = {
  'shw': 'show',
  'sho': 'show',
  'hw': 'how',
  'mny': 'many',
  'manny': 'many',
  'hwo': 'how',
  'mnay': 'many',
  'rws': 'rows',
  'row': 'rows',
  'roes': 'rows',
  'col': 'columns',
  'cols': 'columns',
  'column': 'columns',
  'colums': 'columns',
  'coloumns': 'columns',
  'colmns': 'columns',
  'collumns': 'columns',
  'colomns': 'columns',
  'cloumns': 'columns',
  'mising': 'missing',
  'missng': 'missing',
  'missin': 'missing',
  'misssing': 'missing',
  'missign': 'missing',
  'misisng': 'missing',
  'valus': 'values',
  'value': 'values',
  'vaues': 'values',
  'vales': 'values',
  'adn': 'and',
  'eahc': 'each',
  'datset': 'dataset',
};
final _allowed = 'please show tell me give list describe check count find report what is are there how many number of the total and in for each per by this dataset data file sheet table with rows columns missing values cells null blank empty fields records also do we have it has does my can you a breakdown'
    .split(' ')
    .toSet();

bool isProfileQuestion(String text) {
  if (text.length > 350 || RegExp(r'[^a-zA-Z\s?.,!]').hasMatch(text))
    return false;
  final words = text
      .toLowerCase()
      .split(RegExp('[^a-z]+'))
      .where((w) => w.isNotEmpty)
      .map((w) => _aliases[w] ?? w)
      .toSet();
  if (!words.every(_allowed.contains)) return false;
  return words.contains('missing') ||
      words.contains('rows') && words.contains('columns');
}

String profileAnswer(List<List<dynamic>> matrix) {
  final headers = matrix.first;
  final missing = List.filled(headers.length, 0);
  var count = 0;
  for (final row in matrix.skip(1)) {
    if (row.every((v) => v == null || v.toString().trim().isEmpty)) continue;
    count++;
    for (var i = 0; i < headers.length; i++) {
      if (i >= row.length ||
          row[i] == null ||
          row[i].toString().trim().isEmpty) {
        missing[i]++;
      }
    }
  }
  final details = [
    for (var i = 0; i < headers.length; i++) '${headers[i]}: ${missing[i]}',
  ];
  return '$count rows \u00b7 ${headers.length} columns\nMissing values\n${details.join('\n')}';
}
