/// Stateful A2UI 1.0 surface host for chat assistant bubbles.
library;

import 'dart:convert';

import 'package:flutter/material.dart';

import 'a2ui_protocol.dart';
import 'a2ui_surface_store.dart';
import 'noor_a2ui_catalog.dart';

class A2uiSurfaceView extends StatefulWidget {
  final List<Map<String, dynamic>> rawMessages;
  final A2uiActionCallback? onAction;
  final A2uiOpenTasmeeCallback? onOpenTasmee;

  const A2uiSurfaceView({
    super.key,
    required this.rawMessages,
    this.onAction,
    this.onOpenTasmee,
  });

  @override
  State<A2uiSurfaceView> createState() => _A2uiSurfaceViewState();
}

class _A2uiSurfaceViewState extends State<A2uiSurfaceView> {
  final A2uiSurfaceStore _store = A2uiSurfaceStore();
  late String _signature;

  @override
  void initState() {
    super.initState();
    _signature = _computeSig(widget.rawMessages);
    _store.applyRawMessages(widget.rawMessages);
  }

  @override
  void didUpdateWidget(covariant A2uiSurfaceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextSig = _computeSig(widget.rawMessages);
    if (nextSig != _signature) {
      // Preserve local interactive checkbox progress for surfaces that still exist.
      final previousChecked = <String, Object?>{
        for (final s in _store.surfaces)
          s.surfaceId: ?resolveJsonPointer(s.dataModel, '/plan/checked'),
      };
      _signature = nextSig;
      _store.applyRawMessages(widget.rawMessages);
      for (final entry in previousChecked.entries) {
        final s = _store.surface(entry.key);
        if (s != null) {
          _store.apply(
            A2uiUpdateDataModel(
              surfaceId: entry.key,
              path: '/plan/checked',
              value: entry.value,
            ),
          );
        }
      }
    }
  }

  String _computeSig(List<Map<String, dynamic>> msgs) {
    try {
      return jsonEncode(msgs);
    } catch (_) {
      return '${msgs.length}';
    }
  }

  void _handleDataUpdate(String surfaceId, String path, Object? value) {
    setState(() {
      _store.apply(
        A2uiUpdateDataModel(surfaceId: surfaceId, path: path, value: value),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final surfaces = _store.surfaces;
    if (surfaces.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final surface in surfaces)
          for (final comp in surface.components)
            Padding(
              key: ValueKey('a2ui-surface-${surface.surfaceId}-${comp.id}'),
              padding: const EdgeInsets.only(top: 10),
              child: NoorA2uiComponentWidget(
                surfaceId: surface.surfaceId,
                def: comp,
                dataModel: surface.dataModel,
                onUpdatePath: _handleDataUpdate,
                onAction: widget.onAction,
                onOpenTasmee: widget.onOpenTasmee,
              ),
            ),
      ],
    );
  }
}
