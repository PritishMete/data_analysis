import 'package:liquid_glass_widgets/widgets/overlays/app_toast.dart';
import 'package:flutter/material.dart';
import '../../core/navigation/refresh_navigation.dart';
import '../dashboard/data_screen.dart';
import 'management_shell.dart';

void clearInsightFlowAnalysisNavigation() {
  for (final key in ['analysis_route', 'analysis_dataset', 'analysis_version', 'analysis_working_copy', 'analysis_view', 'account_page']) {
    RefreshNavigation.write(key, null);
  }
}

void openInsightFlowAnalysis(
  BuildContext context, {
  String? managedDatasetId,
  String? managedVersionId,
  String? managedWorkingCopyId,
  String initialView = "ALL_SYSTEMS",
  required bool authorized,
  bool restoreAccount = false,
}) {
  if (!authorized) {
    showAppToast(context, 'AI Analytics is not available for this account.', GlassToastType.warning);
    return;
  }
  final scope = RefreshNavigation.scope;
  RefreshNavigation.write('analysis_route', 'analysis');
  RefreshNavigation.write('analysis_dataset', managedDatasetId);
  RefreshNavigation.write('analysis_version', managedVersionId);
  RefreshNavigation.write('analysis_working_copy', managedWorkingCopyId);
  RefreshNavigation.write('analysis_view', initialView);
  if (!restoreAccount) RefreshNavigation.write('account_page', null);
  final navigator = Navigator.of(context);
  navigator.push(
    MaterialPageRoute(
      builder: (_) => DataScreen(
        managedDatasetId: managedDatasetId,
        managedVersionId: managedVersionId,
        managedWorkingCopyId: managedWorkingCopyId,
        initialView: initialView,
        analysisAuthorized: authorized,
        restoreAccountPage: restoreAccount,
        onBackToManagement: () => navigator.maybePop(),
      ),
    ),
  ).whenComplete(() {
    if (scope != null && scope == RefreshNavigation.scope) {
      clearInsightFlowAnalysisNavigation();
    }
  });
}

void openInsightFlowManagement(BuildContext context) {
  // Analysis is normally pushed from the verified root Management Cell.
  // Return to that root rather than stacking a duplicate management shell.
  if (RefreshNavigation.read('analysis_route') == 'analysis' &&
      ModalRoute.of(context)?.isFirst == false) {
    clearInsightFlowAnalysisNavigation();
    Navigator.of(context).popUntil((route) => route.isFirst);
    return;
  }
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ManagementShell()));
}
