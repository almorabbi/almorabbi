/// In-memory store managing active A2UI 1.0 surfaces and data models.
library;

import 'a2ui_protocol.dart';

class A2uiSurface {
  final String surfaceId;
  final String catalogId;
  final List<A2uiComponentDef> components;
  final Map<String, dynamic> dataModel;
  final bool sendDataModel;

  const A2uiSurface({
    required this.surfaceId,
    required this.catalogId,
    required this.components,
    required this.dataModel,
    this.sendDataModel = true,
  });

  A2uiSurface copyWith({
    List<A2uiComponentDef>? components,
    Map<String, dynamic>? dataModel,
  }) {
    return A2uiSurface(
      surfaceId: surfaceId,
      catalogId: catalogId,
      components: components ?? this.components,
      dataModel: dataModel ?? this.dataModel,
      sendDataModel: sendDataModel,
    );
  }
}

class A2uiSurfaceStore {
  final Map<String, A2uiSurface> _surfaces = {};

  List<A2uiSurface> get surfaces => List.unmodifiable(_surfaces.values);

  A2uiSurface? surface(String surfaceId) => _surfaces[surfaceId];

  void applyRawMessages(List<Map<String, dynamic>> rawMessages) {
    for (final raw in rawMessages) {
      final parsed = A2uiMessage.tryParse(raw);
      if (parsed != null) apply(parsed);
    }
  }

  void apply(A2uiMessage message) {
    switch (message) {
      case A2uiCreateSurface():
        _surfaces[message.surfaceId] = A2uiSurface(
          surfaceId: message.surfaceId,
          catalogId: message.catalogId,
          components: message.components,
          dataModel: message.dataModel,
          sendDataModel: message.sendDataModel,
        );
      case A2uiUpdateComponents():
        final current = _surfaces[message.surfaceId];
        if (current == null) return;
        final byId = {for (final c in current.components) c.id: c};
        final order = [for (final c in current.components) c.id];
        for (final c in message.components) {
          if (!byId.containsKey(c.id)) order.add(c.id);
          byId[c.id] = c;
        }
        _surfaces[message.surfaceId] = current.copyWith(
          components: [for (final id in order) byId[id]!],
        );
      case A2uiUpdateDataModel():
        final current = _surfaces[message.surfaceId];
        if (current == null) return;
        _surfaces[message.surfaceId] = current.copyWith(
          dataModel: setJsonPointer(current.dataModel, message.path, message.value),
        );
      case A2uiDeleteSurface():
        _surfaces.remove(message.surfaceId);
    }
  }
}
