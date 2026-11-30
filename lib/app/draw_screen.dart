import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../data/persistence.dart';
import '../domain/feature.dart';
import '../input/draw_session.dart';
import '../input/map_input_layer.dart';
import '../map/basemap.dart';
import '../render/drawing_overlay.dart';
import '../render/measure_labels.dart';
import '../spike/input_test_screen.dart' show InputTestScreen;
import '../state/state.dart';
import 'map_screen.dart' show MapScreen;
import 'projects_screen.dart';

const _start = LatLng(52.3731, 4.8922);

class DrawScreen extends ConsumerStatefulWidget {
  const DrawScreen({super.key, this.dbRecovered = false});
  final bool dbRecovered;

  @override
  ConsumerState<DrawScreen> createState() => _DrawScreenState();
}

class _DrawScreenState extends ConsumerState<DrawScreen> {
  final _controller = MapController();
  final _session = DrawSession();
  BaseMap _base = baseMaps.first;
  double _rotation = 0;
  bool _panelOpen = false;

  @override
  void initState() {
    super.initState();
    final saved = ref.read(persistenceProvider).savedBasemap;
    for (final b in baseMaps) {
      if (b.id.name == saved && b.available) _base = b;
    }
    if (widget.dbRecovered) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _toast('Database was damaged and has been reset. The old file was kept aside.');
        }
      });
    }
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  void _toast(String msg, {SnackBarAction? action}) {
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      content: Text(msg),
      action: action,
      duration: const Duration(seconds: 2),
      behavior: SnackBarBehavior.floating,
      width: 340,
    ));
  }

  Future<void> _pickBase() async {
    final picked = await showModalBottomSheet<BaseMap>(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final b in baseMaps)
            ListTile(
              enabled: b.available,
              selected: b.id == _base.id,
              title: Text(b.name),
              subtitle: Text(!b.available ? 'Needs MAPTILER_KEY' : (b.regionNote ?? b.attribution)),
              onTap: () => Navigator.pop(c, b),
            ),
        ]),
      ),
    );
    if (picked != null) {
      ref.read(persistenceProvider).setBasemap(picked.id.name);
      setState(() => _base = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(projectProvider);
    final ts = ref.watch(toolProvider);
    ref.watch(persistenceProvider); // keep autosave alive
    ref.listen(projectProvider.select((s) => s.loadSerial), (prev, _) {
      _session.cancel();
      final c = ref.read(projectProvider).startCamera;
      if (prev != null && c != null) {
        _controller.moveAndRotate(LatLng(c.lat, c.lon), c.zoom, c.rotation);
      }
    });
    ref.listen(toolProvider.select((s) => s.tool), (_, t) {
      _session.cancel();
      if (t != ToolKind.select) ref.read(projectProvider.notifier).select(null);
    });

    return Scaffold(
      body: Stack(children: [
        FlutterMap(
          mapController: _controller,
          options: MapOptions(
            initialCenter: project.startCamera == null
                ? _start
                : LatLng(project.startCamera!.lat, project.startCamera!.lon),
            initialZoom: project.startCamera?.zoom ?? 18,
            initialRotation: project.startCamera?.rotation ?? 0,
            minZoom: 2,
            maxZoom: 22,
            interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
            onPositionChanged: (cam, _) {
              ref.read(persistenceProvider).cameraChanged(
                  cam.center.latitude, cam.center.longitude, cam.zoom, cam.rotation);
              if (cam.rotation != _rotation) setState(() => _rotation = cam.rotation);
            },
          ),
          children: [
            TileLayer(
              key: ValueKey(_base.id),
              urlTemplate: _base.urlTemplate,
              userAgentPackageName: 'com.m34ty.mapscetch',
              maxNativeZoom: _base.maxNativeZoom,
              maxZoom: 22,
              tileDimension: _base.tileSize.toInt(),
            ),
            DrawingOverlay(
              features: project.renderFeatures,
              hidden: _session.hidden,
              selectedId: project.selectedId,
            ),
            DraftOverlay(draft: _session.draft),
            RichAttributionWidget(
              alignment: AttributionAlignment.bottomRight,
              attributions: [TextSourceAttribution(_base.attribution)],
            ),
            const Scalebar(alignment: Alignment.bottomCenter),
          ],
        ),
        Positioned.fill(
          child: MapInputLayer(
            controller: _controller,
            session: _session,
            onMessage: _toast,
          ),
        ),
        MeasureLabels(
          controller: _controller,
          features: project.renderFeatures.whereType<MeasureFeature>().toList(),
          draft: _session.draft,
          onTap: (f) => showMeasureDetail(context, f),
        ),
        SafeArea(
          child: Stack(children: [
            Positioned(top: 6, left: 6, right: 6, child: Row(children: [
              Flexible(child: Align(alignment: Alignment.centerLeft, child: _Toolbar(ts: ts, project: project))),
              const SizedBox(width: 8),
              _TopRight(
                ts: ts,
                base: _base,
                rotation: _rotation,
                onBase: _pickBase,
                onNorth: () => _controller.rotate(0),
                onDev: () => _devMenu(context),
                layer: project.activeLayer,
                onPanel: () => setState(() => _panelOpen = !_panelOpen),
                projectName: project.projectName,
                status: ref.read(persistenceProvider).status,
                onProjects: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const ProjectsScreen()),
                ),
              ),
            ])),
            if (_panelOpen)
              Positioned(
                top: 54,
                right: 6,
                bottom: 70,
                child: Align(
                  alignment: Alignment.topRight,
                  child: _LayerPanel(
                    project: project,
                    onClose: () => setState(() => _panelOpen = false),
                    toast: _toast,
                  ),
                ),
              ),
            Positioned(
              bottom: 8,
              left: 0,
              right: 0,
              child: Center(child: _DraftChips(session: _session, tool: ts.tool)),
            ),
          ]),
        ),
      ]),
    );
  }

  void _devMenu(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.speed),
            title: const Text('Perf spike'),
            onTap: () {
              Navigator.pop(c);
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MapScreen()));
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit),
            title: const Text('S Pen input test'),
            onTap: () {
              Navigator.pop(c);
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const InputTestScreen()));
            },
          ),
        ]),
      ),
    );
  }
}

const _toolIcons = <ToolKind, (IconData, String)>{
  ToolKind.pan: (Icons.pan_tool_alt, 'Pan'),
  ToolKind.select: (Icons.near_me_outlined, 'Select / move'),
  ToolKind.erase: (Icons.delete_sweep_outlined, 'Erase whole drawing'),
  ToolKind.erasePart: (Icons.cleaning_services, 'Erase part (eraser)'),
  ToolKind.freehand: (Icons.gesture, 'Freehand'),
  ToolKind.line: (Icons.show_chart, 'Line'),
  ToolKind.polygon: (Icons.pentagon_outlined, 'Polygon'),
  ToolKind.circle: (Icons.circle_outlined, 'Circle'),
  ToolKind.box: (Icons.crop_square, 'Box'),
  ToolKind.measureLine: (Icons.straighten, 'Measure distance'),
  ToolKind.measureArea: (Icons.square_foot, 'Measure area'),
};

const _kBtn = 40.0;
const _kSwatch = 24.0;

class _Toolbar extends ConsumerWidget {
  const _Toolbar({required this.ts, required this.project});
  final ToolState ts;
  final ProjectState project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.read(toolProvider.notifier);
    final pn = ref.read(projectProvider.notifier);
    const vDiv = SizedBox(height: 28, child: VerticalDivider(width: 12, thickness: 1));
    return Card(
      margin: EdgeInsets.zero,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final e in _toolIcons.entries)
            _ToolButton(
              icon: e.value.$1,
              label: e.value.$2,
              selected: ts.tool == e.key,
              onTap: () => n.setTool(e.key),
            ),
          vDiv,
          for (final c in kPalette)
            GestureDetector(
              onTap: () => n.setColor(c),
              child: Container(
                width: _kSwatch,
                height: _kSwatch,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: Color(c),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: ts.color == c ? Colors.teal : Colors.black26,
                    width: ts.color == c ? 3 : 1,
                  ),
                ),
              ),
            ),
          vDiv,
          _SizeButton(ts: ts),
          vDiv,
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: _kBtn, height: _kBtn),
            padding: EdgeInsets.zero,
            onPressed: project.canUndo ? pn.undo : null,
            icon: const Icon(Icons.undo, size: 22),
            tooltip: 'Undo',
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: _kBtn, height: _kBtn),
            padding: EdgeInsets.zero,
            onPressed: project.canRedo ? pn.redo : null,
            icon: const Icon(Icons.redo, size: 22),
            tooltip: 'Redo',
          ),
          if (project.selected != null) ...[
            vDiv,
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: _kBtn, height: _kBtn),
              padding: EdgeInsets.zero,
              onPressed: () => pn.remove(project.selected!.id),
              icon: const Icon(Icons.delete_outline, size: 22, color: Colors.red),
              tooltip: 'Delete selected',
            ),
          ],
        ]),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.icon, required this.label, required this.selected, required this.onTap});
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: _kBtn,
            height: _kBtn,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: selected ? Theme.of(context).colorScheme.primaryContainer : null,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 22),
          ),
        ),
      );
}

class _SizeButton extends ConsumerWidget {
  const _SizeButton({required this.ts});
  final ToolState ts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.read(toolProvider.notifier);
    return GestureDetector(
      onTap: () => showModalBottomSheet<void>(
        context: context,
        builder: (_) => _SizeSheet(),
      ),
      onLongPress: () async {
        final box = context.findRenderObject() as RenderBox;
        final pos = box.localToGlobal(Offset.zero);
        final v = await showMenu<double>(
          context: context,
          position: RelativeRect.fromLTRB(pos.dx, pos.dy + 44, pos.dx + 140, pos.dy + 200),
          items: [
            for (final p in kSizePresets)
              PopupMenuItem(value: p.$2, child: Text('${p.$1}  (${p.$2.toInt()} px)')),
          ],
        );
        if (v != null) n.setSize(v);
      },
      child: Container(
        width: _kBtn + 8,
        height: _kBtn,
        alignment: Alignment.center,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: ts.sizePx.clamp(3, 26),
            height: ts.sizePx.clamp(3, 26),
            decoration: BoxDecoration(
                color: Color(ts.color), shape: BoxShape.circle, border: Border.all(color: Colors.black26)),
          ),
          const SizedBox(width: 3),
          Text('${ts.sizePx.toInt()}', style: const TextStyle(fontSize: 11)),
        ]),
      ),
    );
  }
}

class _SizeSheet extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ts = ref.watch(toolProvider);
    final n = ref.read(toolProvider.notifier);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Size at current zoom: ${ts.sizePx.toStringAsFixed(0)} px',
              style: Theme.of(context).textTheme.titleMedium),
          Slider(value: ts.sizePx.clamp(1, 64), min: 1, max: 64, onChanged: n.setSize),
          Wrap(spacing: 8, children: [
            for (final p in kSizePresets)
              ChoiceChip(
                label: Text('${p.$1} ${p.$2.toInt()}'),
                selected: ts.sizePx == p.$2,
                onSelected: (_) => n.setSize(p.$2),
              ),
          ]),
          const SizedBox(height: 8),
          const Text('Lines scale with the map when you zoom (min 1 px, max 64 px on screen).',
              style: TextStyle(fontSize: 12)),
        ]),
      ),
    );
  }
}

class _TopRight extends ConsumerWidget {
  const _TopRight({
    required this.ts, required this.base, required this.rotation,
    required this.onBase, required this.onNorth, required this.onDev,
    required this.layer, required this.onPanel,
    required this.projectName, required this.onProjects, required this.status,
  });
  final ToolState ts;
  final BaseMap base;
  final double rotation;
  final VoidCallback onBase, onNorth, onDev, onPanel;
  final Layer layer;
  final String projectName;
  final VoidCallback onProjects;
  final ValueListenable<SaveStatus> status;

  static const _inputInfo = {
    DrawInput.stylusOnly: ('Stylus only', Icons.edit),
    DrawInput.stylusAndFinger: ('Stylus + finger', Icons.touch_app),
    DrawInput.fingerOnly: ('Finger only', Icons.fingerprint),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.read(toolProvider.notifier);
    final next = DrawInput.values[(ts.input.index + 1) % DrawInput.values.length];
    final (label, icon) = _inputInfo[ts.input]!;
    Widget btn(IconData i, String tip, VoidCallback f) => IconButton.filledTonal(
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: _kBtn, height: _kBtn),
          padding: EdgeInsets.zero,
          onPressed: f,
          icon: Icon(i, size: 22),
          tooltip: tip,
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (rotation != 0) ...[btn(Icons.explore, 'North', onNorth), const SizedBox(width: 4)],
      btn(icon, '$label (tap to change)', () => n.setInput(next)),
      const SizedBox(width: 4),
      btn(Icons.layers, 'Basemap: ${base.name}', onBase),
      const SizedBox(width: 4),
      ValueListenableBuilder<SaveStatus>(
        valueListenable: status,
        builder: (context, st, child) => Tooltip(
          message: switch (st) {
            SaveStatus.saved => 'Saved',
            SaveStatus.pending => 'Saving…',
            SaveStatus.error => 'SAVE FAILED',
          },
          child: Icon(
            switch (st) {
              SaveStatus.saved => Icons.cloud_done_outlined,
              SaveStatus.pending => Icons.sync,
              SaveStatus.error => Icons.error,
            },
            size: 20,
            color: st == SaveStatus.error ? Colors.red : Colors.black54,
          ),
        ),
      ),
      const SizedBox(width: 4),
      btn(Icons.folder_open, 'Projects: $projectName', onProjects),
      const SizedBox(width: 4),
      btn(Icons.bug_report_outlined, 'Dev tools', onDev),
      const SizedBox(width: 4),
      ActionChip(
        visualDensity: VisualDensity.compact,
        avatar: Icon(
          layer.locked ? Icons.lock : (layer.visible ? Icons.layers_outlined : Icons.visibility_off),
          size: 16,
        ),
        label: Text(layer.name),
        onPressed: onPanel,
      ),
      const SizedBox(width: 4),
      btn(Icons.menu, 'Layers', onPanel),
    ]);
  }
}

class _DraftChips extends StatelessWidget {
  const _DraftChips({required this.session, required this.tool});
  final DrawSession session;
  final ToolKind tool;

  @override
  Widget build(BuildContext context) {
    if (!isVertexTool(tool)) return const SizedBox.shrink();
    return ValueListenableBuilder<List<LatLng>>(
      valueListenable: session.pending,
      builder: (context, pts, child) {
        if (pts.isEmpty) return const SizedBox.shrink();
        final need = minVertices(tool);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              OutlinedButton.icon(
                onPressed: () => session.onBackVertex?.call(),
                icon: const Icon(Icons.backspace_outlined),
                label: const Text('Back'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: pts.length >= need ? () => session.onFinish?.call() : null,
                icon: const Icon(Icons.check),
                label: const Text('Done'),
              ),
              const SizedBox(width: 8),
              TextButton(onPressed: session.cancel, child: const Text('Cancel')),
            ]),
          ),
        );
      },
    );
  }
}


class _LayerPanel extends ConsumerWidget {
  const _LayerPanel({required this.project, required this.onClose, required this.toast});
  final ProjectState project;
  final VoidCallback onClose;
  final void Function(String, {SnackBarAction? action}) toast;

  Future<void> _rename(BuildContext context, WidgetRef ref, Layer l) async {
    final c = TextEditingController(text: l.name);
    final name = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Rename layer'),
        content: TextField(controller: c, autofocus: true, onSubmitted: (v) => Navigator.pop(d, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('OK')),
        ],
      ),
    );
    if (name != null) ref.read(projectProvider.notifier).rename(l.id, name);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Layer l) async {
    final n = ref.read(projectProvider.notifier);
    if (project.layers.length <= 1) {
      toast('Cannot delete the last layer');
      return;
    }
    final count = project.countIn(l.id);
    if (count > 0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text("Delete '${l.name}'?"),
          content: Text('$count drawing(s) on this layer will be removed. You can undo.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
          ],
        ),
      );
      if (ok != true) return;
    }
    n.removeLayer(l.id);
    toast("Deleted '${l.name}'", action: SnackBarAction(label: 'Undo', onPressed: n.undo));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.read(projectProvider.notifier);
    final layers = project.layers.reversed.toList(); // top layer first
    return Card(
      margin: EdgeInsets.zero,
      child: SizedBox(
        width: 280,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
            child: Row(children: [
              const Text('Layers', style: TextStyle(fontWeight: FontWeight.w600)),
              const Spacer(),
              IconButton(onPressed: n.addLayer, icon: const Icon(Icons.add), tooltip: 'Add layer'),
              IconButton(onPressed: onClose, icon: const Icon(Icons.close), tooltip: 'Close'),
            ]),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final l in layers)
                  Container(
                    color: l.id == project.activeLayerId
                        ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.6)
                        : null,
                    child: ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.only(left: 4, right: 0),
                      onTap: () => n.setActive(l.id),
                      leading: IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(l.visible ? Icons.visibility : Icons.visibility_off),
                        tooltip: l.visible ? 'Hide' : 'Show',
                        onPressed: () => n.toggleVisible(l.id),
                      ),
                      title: Text(l.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontWeight:
                                  l.id == project.activeLayerId ? FontWeight.bold : FontWeight.normal)),
                      subtitle: Text('${project.countIn(l.id)} items'
                          '${l.id == project.activeLayerId ? ' · active' : ''}'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: Icon(l.locked ? Icons.lock : Icons.lock_open),
                          tooltip: l.locked ? 'Unlock' : 'Lock',
                          onPressed: () => n.toggleLocked(l.id),
                        ),
                        PopupMenuButton<String>(
                          onSelected: (v) {
                            if (v == 'rename') _rename(context, ref, l);
                            if (v == 'delete') _delete(context, ref, l);
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'rename', child: Text('Rename')),
                            PopupMenuItem(value: 'delete', child: Text('Delete')),
                          ],
                        ),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
