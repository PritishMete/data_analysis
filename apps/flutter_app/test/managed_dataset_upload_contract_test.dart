import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('managed dataset upload contract accepts CSV and XLSX and exposes upload states', () {
    final source = File(
      'lib/features/auth/authorization_management_screen.dart',
    ).readAsStringSync();

    expect(source, contains("FileType.custom"));
    expect(source, contains("allowedExtensions: managedFileTypes"));
    expect(source, contains("_datasetUploading"));
    expect(source, contains("_datasetUploadFileName"));
    expect(source, contains("_datasetUploadFileSize"));
    expect(source, contains("Preparing"));
    expect(source, contains("Uploading"));
    expect(source, contains("Validating"));
    expect(source, contains("Importing"));
    expect(source, contains("Profiling"));
    expect(source, contains("Failed"));
    expect(source, contains("/v1/managed-datasets"));
    expect(source, contains("Upload New Version"));
    expect(source, contains("Start Working"));
    expect(source, contains("_managedDatasetRows(isOwner)"));
    expect(source, isNot(contains("_managedDatasetRows(isOwner || isManager)")));
    expect(source, contains("row_count"));
    expect(source, contains("column_count"));
  });

  test('manager proposal and Branch Head review UI use authenticated proposal routes', () {
    final source = File(
      'lib/features/auth/managed_dataset_access_workspace.dart',
    ).readAsStringSync();

    expect(source, contains("SUBMIT PROPOSAL"));
    expect(source, contains("/v1/managed-datasets/proposals"));
    expect(source, contains("/decision"));
    expect(source, contains("APPROVE"));
    expect(source, contains("REJECT"));
    expect(source, contains("decision_note"));
  });

  test('Team Lead delegation sends only the supported copy capability', () {
    final source = File(
      'lib/features/auth/authorization_management_screen.dart',
    ).readAsStringSync();
    final start = source.indexOf("await _post('delegations'");
    expect(start, greaterThanOrEqualTo(0));
    final end = source.indexOf('});', start);
    expect(end, greaterThan(start));
    final payload = source.substring(start, end);

    expect(payload, contains("'dataset.create_working_copy'"));
    expect(payload, isNot(contains("'dataset.view_original'")));
    expect(payload, isNot(contains("'dataset.share'")));
  });


  test('Branch Data & Access isolates optional catalog and request failures', () {
    final source = File(
      'lib/features/auth/managed_dataset_access_workspace.dart',
    ).readAsStringSync();

    final loadStart = source.indexOf('Future<void> _load() async {');
    final loadEnd = source.indexOf('Future<void> _loadManagerUploadGrants([int? generation])', loadStart);
    expect(loadStart, greaterThanOrEqualTo(0));
    expect(loadEnd, greaterThan(loadStart));
    final coreLoad = source.substring(loadStart, loadEnd);

    expect(coreLoad, contains('_loadAllAuthorizedDatasets()'));
    expect(coreLoad, isNot(contains("_get('/v1/managed-datasets')")));
    // Only an authorized catalogue gates the main list. The people directory
    // must not hold it up or enable actions before membership is checked.
    final ready = coreLoad.indexOf('loading = false;');
    final directory = coreLoad.indexOf('unawaited(_loadDirectory(generation))');
    expect(ready, greaterThan(coreLoad.indexOf('datasets = ds;')));
    expect(directory, greaterThan(ready));
    expect(coreLoad, isNot(contains("_get('/v1/authz/management')")));
    final people = source.substring(source.indexOf('Future<void> _loadDirectory('), loadStart);
    expect(people, contains("_get('/v1/authz/management')"));
    expect(people, contains('generation == _loadGeneration'));
    expect(people, contains('scope == RefreshNavigation.scope'));
    expect(people, contains('_directoryReady = false;'));
    expect(source, contains('if (canManage && _directoryReady)'));
    expect(source, contains('if (_canShareCopy && _directoryReady'));
    expect(source, contains("d['original_download'] == 'approval_required'"));
    expect(source, contains("decision(row, 'Request approval', 'download_request')"));
    expect(source, contains("decision(row, 'Revoke', 'download_revoke')"));
    expect(coreLoad, isNot(contains("data-access/catalog")));
    expect(coreLoad, isNot(contains("data-access/requests")));
    expect(coreLoad, contains('_loadCatalog(generation)'));
    expect(coreLoad, contains('_loadCopyRequests(generation)'));

    expect(source, contains('Future<void> _loadCatalog([int? generation]) async'));
    expect(source, contains('Future<void> _loadCopyRequests([int? generation]) async'));
    expect(source, contains('_hasLoadedCoreSnapshot && _isTransientRefreshFailure(e)'));
    expect(source, contains('retryableStatuses = {429, 500, 502, 503, 504}'));
    expect(source, contains('catalogError != null'));
    expect(source, contains('requestsError != null'));
    expect(source, contains('selectedStillAuthorized'));
    expect(source, contains('if (!selectedStillAuthorized)'));
    expect(source, contains('catalog = [];'));
    expect(source, contains('requests = [];'));
  });

  test('new managed dataset uploads persist the name entered by the user', () {
    final source = File(
      'lib/features/auth/managed_dataset_access_workspace.dart',
    ).readAsStringSync();

    expect(source, contains('Future<String?> _promptDatasetName'));
    expect(source, contains("'dataset_name': datasetName"));
    expect(source, contains('String _name(Map<String,dynamic> d)'));
    expect(source, contains("const ['display_name', 'dataset_name', 'original_filename']"));
    final uploadStart = source.indexOf('Future<void> _upload({String? datasetId})');
    final uploadEnd = source.indexOf('Future<void> _deleteDataset()', uploadStart);
    expect(uploadStart, greaterThanOrEqualTo(0));
    expect(uploadEnd, greaterThan(uploadStart));
    final upload = source.substring(uploadStart, uploadEnd);
    expect(upload, contains('if (datasetId == null)'));
    expect(upload, contains('datasetName = await _promptDatasetName(suggestedName, _previewCsvRows(file.bytes!))'));
    final digestStart = upload.indexOf('datasetFingerprint(file.bytes!)');
    expect(digestStart, greaterThan(upload.indexOf('file.size >')));
    expect(digestStart, lessThan(upload.indexOf('await _promptDatasetName(suggestedName, _previewCsvRows')));
    expect(upload.indexOf('await _promptDatasetName(suggested, rows)'), inInclusiveRange(0, digestStart));
    expect(upload, contains('if (datasetId == null && datasetName == null)'));
    expect(upload.indexOf('await fingerprint'), greaterThan(digestStart));
    expect(upload.indexOf('await fingerprint'), lessThan(upload.indexOf("'/v1/managed-datasets/duplicate-check'")));
    expect(upload, isNot(contains('sentBytes / totalBytes')));
    expect(upload, contains('uploadClient.send(request)'));
    expect(upload, contains('Verifying the saved dataset in the library'));
    expect(upload, contains("item['current_version'] == datasetResult['current_version']"));
    expect(source, contains("Duration(minutes: 5)"));
    expect(source, contains("Duration(seconds: 45)"));
    expect(source, contains('file.size > 100 * 1024 * 1024'));
    expect(source, contains("'/v1/managed-datasets/duplicate-check'"));
    final preflightIndex = source.indexOf("'/v1/managed-datasets/duplicate-check'");
    final uploadIndex = source.indexOf('var response = await sendUpload(', preflightIndex);
    expect(preflightIndex, greaterThanOrEqualTo(0));
    expect(uploadIndex, greaterThan(preflightIndex));
    expect(source, contains('Future<String?> _confirmDatasetReplacement(List conflicts)'));
    expect(source, contains("'replace_dataset_id': replaceId"));
    expect(source, contains("'confirm_duplicate': confirmDuplicate"));
    expect(source, contains('if (response.statusCode == 409)'));
    expect(source, contains('sendUpload(confirmDuplicate: true)'));
    expect(source, contains('Identical CSV content found'));
    expect(source, contains('Dataset name already exists'));
    expect(source, contains("response.statusCode == 409"));
    expect(source, contains("child: const Text('CANCEL')"));
    expect(source, contains("child: const Text('REPLACE DATASET')"));
    expect(source, contains('groupValue: selectedId'));
    expect(source, contains("datasetResult['content_unchanged'] == true"));
    expect(source, contains('no duplicate data was uploaded'));
    // Dataset naming must not regress the existing authorized dataset actions.
    expect(source, contains("page['dataset_id'] != id"));
    expect(source, contains("page['version_id'].toString() != versionId"));
    expect(source, contains('/profile?preview_limit=1&version_id='));
    final directGrant = source.substring(source.indexOf('Future<void> _grant('),
        source.indexOf('Future<void> _download('));
    expect(directGrant, contains("result['success'] != true"));
    expect(directGrant, isNot(contains('await _load();')));
    expect(source, contains('Future<void> _select(Map<String,dynamic> d, {DatasetPreviewRead? preview})'));
    expect(source, contains('Future<void> _requestCopy(String datasetId)'));
    expect(source, contains('Future<void> _decideRequest(String requestId, bool approve)'));
    expect(source, contains('/decision'));
  });

}
