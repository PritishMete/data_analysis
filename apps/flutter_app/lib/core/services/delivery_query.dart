/// Local order analytics, including questions without a conventional
/// aggregation verb. Explicit worksheet commands keep their existing route.
bool isDeliveryAnalysis(String text) {
  final q = text.trim().toLowerCase();
  if (RegExp(
    r'^(?:please\s+)?(?:filter|sort|extract|create|insert|delete|remove)\b',
  ).hasMatch(q)) {
    return false;
  }
  if (RegExp(
    r'\b(?:late|delay\w*|lateness|on[ -]time|overdue|late_delivery_risk)\b',
  ).hasMatch(q)) {
    return RegExp(
      r'\b(?:deliver\w*|ship\w*|delay\w*|payment|profit|region\w*|department\w*|month\w*|class|orders?|segment\w*|week\w*|rate|percentile|late_delivery_risk)\b',
    ).hasMatch(q);
  }
  return RegExp(r'\borders?\b').hasMatch(q) &&
      RegExp(
        r'\b(?:profit\w*|loss|break[ -]even|unprofitable|lines?|distinct|unique|how many|total)\b',
      ).hasMatch(q);
}
