import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../domain/feature.dart';
import '../input/draw_session.dart';
import '../input/map_input_layer.dart';
import '../map/basemap.dart';
import '../render/drawing_overlay.dart';
import '../spike/input_test_screen.dart' show InputTestScreen;
import '../state/state.dart';
import 'map_screen.dart' show MapScreen;

const _start = LatLng(52.3731, 4.8922);

class DrawScreen extends ConsumerStatefulWidget {
  const DrawScreen({super.key});

  @override
  ConsumerState<DrawScreen> createState() => _DrawScreenState();
}

class _DrawScreenState extends ConsumerState<DrawScreen> {
  final _controller = MapController();
  final _session = DrawSession();
  BaseMap _base = baseMaps.first;
  double _rotation = 0;

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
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
    if (picked != null) setState(() => _base = picked);
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(projectProvider);
    final ts = ref.watch(toolProvider);
    ref.listen(toolProvider.select((s) => s.tool), (_, __) => _session.cancel());

    return Scaffold(
      body: Stack(children: [
        FlutterMap(
          mapController: _controller,
          options: MapOptions(
            initialCenter: _start,
            initialZoom: 15,
            minZoom: 2,
            maxZoom: 22,
            interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
            onPositionChanged: (cam, _) {
              if (cam.rotation != _rotation) setState(() => _rotation = cam.rotation);
            },
          ),
          children: [
            TileLayer(
              key: ValueKey(_base.id),
              urlTemplate: _base.urlTemplate,
              userAgentPackageName: 'com.m34ty.mapscetch',
              maxNativeZoom: _base.maxNativeZoom,
              tileDimension: _base.tileSize.toInt(),
            ),
            DrawingOverlay(features: project.features),
            DraftOverlay(draft: _session.draft),
            RichAttributionWidget(
              alignment: AttributionAlignment.bottomRight,
              attributions: [TextSourceAttribution(_base.attribution)],
            ),
            const Scalebar(alignment: Alignment.bottomCenter),
          ],
        ),
        Positioned.fill(child: MapInputLayer(controller: _controller, session: _session)),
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
              ),
            ])),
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
  ToolKind.freehand: (Icons.gesture, 'Freehand'),
  ToolKind.line: (Icons.show_chart, 'Line'),
  ToolKind.polygon: (Icons.pentagon_outlined, 'Polygon'),
  ToolKind.circle: (Icons.circle_outlined, 'Circle'),
  ToolKind.box: (Icons.crop_square, 'Box'),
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
  });
  final ToolState ts;
  final BaseMap base;
  final double rotation;
  final VoidCallback onBase, onNorth, onDev;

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
      btn(Icons.bug_report_outlined, 'Dev tools', onDev),
    ]);
  }
}

class _DraftChips extends StatelessWidget {
  const _DraftChips({required this.session, required this.tool});
  final DrawSession session;
  final ToolKind tool;

  @override
  Widget build(BuildContext context) {
    if (tool != ToolKind.line && tool != ToolKind.polygon) return const SizedBox.shrink();
    return ValueListenableBuilder<List<LatLng>>(
      valueListenable: session.pending,
      builder: (context, pts, child) {
        if (pts.isEmpty) return const SizedBox.shrink();
        final need = tool == ToolKind.polygon ? 3 : 2;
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
