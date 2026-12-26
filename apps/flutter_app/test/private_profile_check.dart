import '../lib/core/services/private_profile.dart';

void main() {
  for (final input in [
    'How many rows and columns are there, and how many missing values are in each column?',
    'hw mny rws adn colums and mising valus per col?',
    'shw missng vaues',
    'hwo mnay rows and cloumns?',
  ]) {
    if (!isProfileQuestion(input)) throw StateError(input);
  }
  for (final input in [
    'fill mising values',
    'sales by region',
    'missing values for Bob',
  ]) {
    if (isProfileQuestion(input)) throw StateError(input);
  }
  final answer = profileAnswer(const [
    ['Item', 'Price'],
    ['A', 5],
    ['A', 5],
    ['B', ' '],
    ['C', 7],
  ]);
  if (answer != '4 rows \u00b7 2 columns\nMissing values\nItem: 0\nPrice: 1') {
    throw StateError(answer);
  }
}
