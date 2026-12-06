/// Spec-aligned A2UI 1.0 declarative UI protocol types & JSON Pointer utilities.
///
/// Only strictly allowlisted `createSurface`, `updateComponents`,
/// `updateDataModel`, and `deleteSurface` messages with `version == "1.0"` are
/// accepted; no arbitrary code or HTML execution exists anywhere.
library;

const String kA2uiVersion = '1.0';
const String kAlmorabbiA2uiCatalogId =
    'https://tg-api.alsaba.cloud/a2ui/almorabbi/v1';

const Set<String> kAllowedA2uiComponents = {
  'ActionablePlanCard',
  'SurahPracticeCard',
  'ComparisonActivityCard',
};

const Set<String> kAllowedA2uiActions = {
  'plan_progress_submit',
  'open_tasmee',
  'activity_completed',
  'ask_variant',
};

/// Resolves an RFC 6901 JSON Pointer (`"/plan/checked/0"`) against [root].
/// Empty string `""` denotes the whole document; `"/"` denotes the `""` key.
Object? resolveJsonPointer(Object? root, String pointer) {
  if (pointer.isEmpty) return root;
  if (!pointer.startsWith('/')) return null;
  final parts = pointer.substring(1).split('/');
  Object? current = root;
  for (final rawSeg in parts) {
    final seg = rawSeg.replaceAll('~1', '/').replaceAll('~0', '~');
    if (current is Map) {
      current = current[seg];
    } else if (current is List) {
      final idx = int.tryParse(seg);
      if (idx == null || idx < 0 || idx >= current.length) return null;
      current = current[idx];
    } else {
      return null;
    }
  }
  return current;
}

/// Returns a deep-copied data model with [pointer] set to [value].
/// Empty string `""` replaces the root map; `"/"` writes to key `""`.
Map<String, dynamic> setJsonPointer(
  Map<String, dynamic> root,
  String pointer,
  Object? value,
) {
  final copy = _deepCopyMap(root);
  if (pointer.isEmpty) {
    return value is Map ? _deepCopyMap(value) : copy;
  }
  if (!pointer.startsWith('/')) return copy;
  final parts = pointer
      .substring(1)
      .split('/')
      .map((s) => s.replaceAll('~1', '/').replaceAll('~0', '~'))
      .toList(growable: false);

  Object? cursor = copy;
  for (var i = 0; i < parts.length - 1; i++) {
    final seg = parts[i];
    if (cursor is Map<String, dynamic>) {
      final next = cursor[seg];
      if (next is! Map && next is! List) {
        cursor[seg] = <String, dynamic>{};
      }
      cursor = cursor[seg];
    } else if (cursor is List) {
      final idx = int.tryParse(seg);
      if (idx == null || idx < 0 || idx >= cursor.length) return copy;
      cursor = cursor[idx];
    } else {
      return copy;
    }
  }
  final leaf = parts.last;
  if (cursor is Map<String, dynamic>) {
    cursor[leaf] = value;
  } else if (cursor is List) {
    final idx = int.tryParse(leaf);
    if (idx != null && idx >= 0 && idx < cursor.length) {
      cursor[idx] = value;
    }
  }
  return copy;
}

/// Resolves `@path` bindings (`{"@path": "/plan/title"}`) recursively.
Object? resolveA2uiBinding(Object? raw, Map<String, dynamic> dataModel) {
  if (raw is Map) {
    final path = raw['@path'];
    if (raw.length == 1 && path is String) {
      return resolveJsonPointer(dataModel, path);
    }
    return {
      for (final entry in raw.entries)
        '${entry.key}': resolveA2uiBinding(entry.value, dataModel),
    };
  }
  if (raw is List) {
    return [for (final item in raw) resolveA2uiBinding(item, dataModel)];
  }
  return raw;
}

class A2uiComponentDef {
  final String id;
  final String component;
  final Map<String, dynamic> props;

  const A2uiComponentDef({
    required this.id,
    required this.component,
    this.props = const {},
  });

  static A2uiComponentDef? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final component = raw['component'];
    if (id is! String || id.isEmpty || component is! String) return null;
    if (!kAllowedA2uiComponents.contains(component)) return null;
    final rawProps = raw['props'];
    return A2uiComponentDef(
      id: id,
      component: component,
      props: rawProps is Map ? _deepCopyMap(rawProps) : const {},
    );
  }
}

sealed class A2uiMessage {
  const A2uiMessage();

  static A2uiMessage? tryParse(Object? raw) {
    if (raw is! Map) return null;
    if (raw['version'] != kA2uiVersion) return null;

    if (raw['createSurface'] is Map) {
      final p = raw['createSurface'] as Map;
      final sid = p['surfaceId'];
      if (sid is! String || sid.isEmpty) return null;
      final rawCatalog = p['catalogId'];
      if (rawCatalog != null &&
          (rawCatalog is! String || rawCatalog != kAlmorabbiA2uiCatalogId)) {
        return null;
      }
      final rawComps = p['components'];
      final comps = <A2uiComponentDef>[
        if (rawComps is List)
          for (final item in rawComps) ?A2uiComponentDef.tryParse(item),
      ];
      final dm = p['dataModel'];
      final sendDm = p['sendDataModel'];
      return A2uiCreateSurface(
        surfaceId: sid,
        catalogId: (rawCatalog is String) ? rawCatalog : kAlmorabbiA2uiCatalogId,
        components: comps,
        dataModel: dm is Map ? _deepCopyMap(dm) : const {},
        sendDataModel: sendDm is bool ? sendDm : true,
      );
    }

    if (raw['updateComponents'] is Map) {
      final p = raw['updateComponents'] as Map;
      final sid = p['surfaceId'];
      final rawComps = p['components'];
      if (sid is! String || sid.isEmpty || rawComps is! List) return null;
      return A2uiUpdateComponents(
        surfaceId: sid,
        components: [
          for (final item in rawComps) ?A2uiComponentDef.tryParse(item),
        ],
      );
    }

    if (raw['updateDataModel'] is Map) {
      final p = raw['updateDataModel'] as Map;
      final sid = p['surfaceId'];
      final path = p['path'];
      if (sid is! String || sid.isEmpty || path is! String) return null;
      if (!path.startsWith('/')) return null;
      return A2uiUpdateDataModel(
        surfaceId: sid,
        path: path,
        value: p['value'],
      );
    }

    if (raw['deleteSurface'] is Map) {
      final p = raw['deleteSurface'] as Map;
      final sid = p['surfaceId'];
      if (sid is! String || sid.isEmpty) return null;
      return A2uiDeleteSurface(surfaceId: sid);
    }

    return null;
  }
}

class A2uiCreateSurface extends A2uiMessage {
  final String surfaceId;
  final String catalogId;
  final List<A2uiComponentDef> components;
  final Map<String, dynamic> dataModel;
  final bool sendDataModel;

  const A2uiCreateSurface({
    required this.surfaceId,
    required this.catalogId,
    required this.components,
    required this.dataModel,
    this.sendDataModel = true,
  });
}

class A2uiUpdateComponents extends A2uiMessage {
  final String surfaceId;
  final List<A2uiComponentDef> components;

  const A2uiUpdateComponents({
    required this.surfaceId,
    required this.components,
  });
}

class A2uiUpdateDataModel extends A2uiMessage {
  final String surfaceId;
  final String path;
  final Object? value;

  const A2uiUpdateDataModel({
    required this.surfaceId,
    required this.path,
    required this.value,
  });
}

class A2uiDeleteSurface extends A2uiMessage {
  final String surfaceId;

  const A2uiDeleteSurface({required this.surfaceId});
}

/// Validated `renderer_to_agent` action envelope dispatched back to backend.
class A2uiActionEnvelope {
  final String name;
  final String surfaceId;
  final String sourceComponentId;
  final DateTime timestamp;
  final Map<String, dynamic> context;
  final String? userMessage;

  const A2uiActionEnvelope({
    required this.name,
    required this.surfaceId,
    required this.sourceComponentId,
    required this.timestamp,
    required this.context,
    this.userMessage,
  });

  Map<String, dynamic> toJson() => {
        'version': kA2uiVersion,
        'action': {
          'name': name,
          'surfaceId': surfaceId,
          'sourceComponentId': sourceComponentId,
          'timestamp': timestamp.toUtc().toIso8601String(),
          'context': context,
          if (userMessage != null && userMessage!.trim().isNotEmpty)
            'userMessage': userMessage!.trim(),
        },
      };
}

Map<String, dynamic> _deepCopyMap(Map raw) {
  final out = <String, dynamic>{};
  for (final entry in raw.entries) {
    final v = entry.value;
    if (v is Map) {
      out['${entry.key}'] = _deepCopyMap(v);
    } else if (v is List) {
      out['${entry.key}'] = _deepCopyList(v);
    } else {
      out['${entry.key}'] = v;
    }
  }
  return out;
}

List<dynamic> _deepCopyList(List raw) {
  return [
    for (final v in raw)
      if (v is Map)
        _deepCopyMap(v)
      else if (v is List)
        _deepCopyList(v)
      else
        v,
  ];
}
