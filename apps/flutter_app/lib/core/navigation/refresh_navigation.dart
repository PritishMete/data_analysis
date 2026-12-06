import 'dart:convert';

import 'refresh_navigation_storage_stub.dart'
    if (dart.library.js_interop) 'refresh_navigation_storage_web.dart' as storage;

/// Browser-tab navigation hints, never an authorization or data cache.
/// Call bind only after the server confirms the current membership and role.
abstract final class RefreshNavigation {
  static String? _scope;
  static Map<String, String> _values = {};

  static String? get scope => _scope;

  static void bind(String uid, String workspace, String role) {
    if (uid.isEmpty || workspace.isEmpty || role.isEmpty) {
      unbind();
      return;
    }
    final scope = jsonEncode([uid, workspace, role]);
    if (_scope == scope) return;
    _scope = scope;
    _values = decodeSnapshot(storage.readNavigationSnapshot(), scope);
    _save();
  }

  // Suspend access to the stored hints without destroying them during auth
  // initialization or temporary backend failures.
  static void unbind() {
    _scope = null;
    _values = {};
  }

  static void clear() {
    unbind();
    storage.writeNavigationSnapshot(null);
  }

  static const _keys = {
    'management_section',
    'management_profile',
    'dataset_selection',
    'analysis_route',
    'analysis_dataset',
    'analysis_version',
    'analysis_working_copy',
    'analysis_view',
    'account_page',
  };

  static const managementSections = {
    'overview', 'organization', 'people', 'invitations', 'dataAccess', 'audit',
  };
  static const analysisViews = {
    'ALL_SYSTEMS', 'PIPELINES', 'NEURAL_CHAT', 'AI_ANALYTICS',
    'ANALYTICS_REFERENCE', 'OVERVIEW', 'PREVIEW', 'STATS', 'QUALITY',
    'LOGS', 'PIVOT_EDITOR',
  };
  static final _opaqueId = RegExp(r'^[A-Za-z0-9_-]{1,128}
    if (raw == null || raw.length > 8192) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['scope'] != scope ||
          decoded['values'] is! Map) return {};
      final values = decoded['values'] as Map;
      return {
        for (final entry in values.entries)
          if (entry.key is String && _keys.contains(entry.key) &&
              isValidValue(entry.key as String, entry.value))
            entry.key as String: entry.value as String,
      };
    } catch (_) {
      return {};
    }
  }

  static String? read(String key) => _scope == null ? null : _values[key];

  static void write(String key, String? value) {
    if (_scope == null || !_keys.contains(key)) return;
    if (value == null || !isValidValue(key, value)) {
      if (!_values.containsKey(key)) return;
      _values.remove(key);
    } else {
      if (_values[key] == value) return;
      _values[key] = value;
    }
    _save();
  }

  static void _save() {
    if (_scope == null) return;
    storage.writeNavigationSnapshot(jsonEncode({
      'scope': _scope,
      'values': _values,
    }));
  }
}
);

  static bool isValidValue(String key, Object? value) {
    if (value is! String || value.isEmpty || value.length > 128) return false;
    return switch (key) {
      'management_section' => managementSections.contains(value),
      'analysis_view' => analysisViews.contains(value),
      'analysis_route' => value == 'analysis',
      'account_page' => value == 'account',
      'management_profile' || 'dataset_selection' ||
      'analysis_dataset' || 'analysis_version' || 'analysis_working_copy' =>
        _opaqueId.hasMatch(value),
      _ => false,
    };
  }

  static Map<String, String> decodeSnapshot(String? raw, String scope) {
    if (raw == null || raw.length > 8192) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['scope'] != scope ||
          decoded['values'] is! Map) return {};
      final values = decoded['values'] as Map;
      return {
        for (final entry in values.entries)
          if (entry.key is String && _keys.contains(entry.key) &&
              entry.value is String && (entry.value as String).length <= 256)
            entry.key as String: entry.value as String,
      };
    } catch (_) {
      return {};
    }
  }

  static String? read(String key) => _scope == null ? null : _values[key];

  static void write(String key, String? value) {
    if (_scope == null || !_keys.contains(key)) return;
    if (value == null || value.isEmpty || value.length > 256) {
      if (!_values.containsKey(key)) return;
      _values.remove(key);
    } else {
      if (_values[key] == value) return;
      _values[key] = value;
    }
    _save();
  }

  static void _save() {
    if (_scope == null) return;
    storage.writeNavigationSnapshot(jsonEncode({
      'scope': _scope,
      'values': _values,
    }));
  }
}
