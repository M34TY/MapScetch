import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show max, pow;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:url_launcher/url_launcher.dart';

import '../data/geojson.dart';
import '../data/persistence.dart';
import '../domain/feature.dart';
import '../input/draw_session.dart';
import '../input/map_input_layer.dart';
import '../map/basemap.dart';
import '../map/offline_tile_client.dart';
import '../render/drawing_overlay.dart';
import '../render/measure_labels.dart';
import '../state/settings.dart';
import '../state/state.dart';
import 'projects_screen.dart';
import 'settings_screen.dart';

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
  final _tileClient = OfflineTileClient(http.Client());
  TileProvider _newTiles() => NetworkTileProvider(
      httpClient: _tileClient, headers: {'User-Agent': kTileUserAgent});
  late TileProvider _tiles = _newTiles(), _underTiles = _newTiles();
  double _rotation = 0;
  bool _panelOpen = false;

  // screenshot
  final _shotKey = GlobalKey();
  bool _capturing = false;

  // offline banner (tile errors)
  final _offline = ValueNotifier<bool>(false);
  final _tileErrors = <DateTime>[];
  Timer? _offlineClear;

  // locate me
  LatLng? _myPos;
  double _myAcc = 0;
  StreamSubscription<Position>? _posSub;

  @override
  void initState() {
    super.initState();
    _base = baseMapByName(ref.read(persistenceProvider).savedBasemap);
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
    _posSub?.cancel();
    _offlineClear?.cancel();
    _offline.dispose();
    _session.dispose();
    _tileClient.close();
    _controller.dispose();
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

  void _onTileError(TileImage tile, Object error, StackTrace? st) {
    final now = DateTime.now();
    _tileErrors
      ..add(now)
      ..removeWhere((t) => now.difference(t) > const Duration(seconds: 8));
    if (_tileErrors.length >= 3 && !_offline.value) _offline.value = true;
    _offlineClear?.cancel();
    _offlineClear = Timer(const Duration(seconds: 12), () {
      _tileErrors.clear();
      if (mounted) _offline.value = false;
    });
  }

  Future<void> _toggleLocate() async {
    if (_posSub != null) {
      await _posSub!.cancel();
      setState(() {
        _posSub = null;
        _myPos = null;
      });
      return;
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (!mounted) return;
      _toast('Turn on location services first');
      return;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (!mounted) return;
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      _toast('Location permission denied (enable it in Android settings)');
      return;
    }
    var first = true;
    final sub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 2),
    ).listen((p) {
      if (!mounted) return;
      final ll = LatLng(p.latitude, p.longitude);
      setState(() {
        _myPos = ll;
        _myAcc = p.accuracy;
      });
      if (first) {
        first = false;
        final cam = _controller.camera;
        _controller.moveAndRotate(ll, max(cam.zoom, 18), cam.rotation);
      }
    }, onError: (Object e) {
      if (!mounted) return;
      _posSub?.cancel();
      setState(() {
        _posSub = null;
        _myPos = null;
      });
      _toast('Location unavailable');
    });
    setState(() => _posSub = sub);
    _toast('Locating… tap again to stop');
  }

  /// Writes [bytes] to a temp file and opens the share sheet.
  Future<void> _shareFile(String ext, String mime, List<int> bytes) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/export');
    if (dir.existsSync()) dir.deleteSync(recursive: true); // previous exports
    dir.createSync(recursive: true);
    final name = ref.read(projectProvider).projectName;
    final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '').trim().replaceAll(' ', '_');
    final f = File('${dir.path}/${safe.isEmpty ? 'mapscetch' : safe}.$ext');
    await f.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: mime)], subject: name));
  }

  Future<void> _shareScreenshot() async {
    setState(() => _capturing = true); // hides the rotate handle
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    try {
      final b = _shotKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: MediaQuery.devicePixelRatioOf(context).clamp(1, 3));
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      await _shareFile('png', 'image/png', bytes!.buffer.asUint8List());
    } catch (e) {
      if (mounted) _toast('Could not create screenshot');
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _shareGeoJson() async {
    final p = ref.read(projectProvider);
    if (p.features.isEmpty) {
      _toast('Nothing drawn yet');
      return;
    }
    try {
      await _shareFile('geojson', 'application/geo+json', utf8.encode(projectToGeoJson(p)));
    } catch (e) {
      if (mounted) _toast('Could not export');
    }
  }

  Future<void> _pickBase() async {
    final here = _controller.camera.center;
    final picked = await showModalBottomSheet<BaseMap>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final b in baseMaps)
            ListTile(
              enabled: b.covers(here),
              selected: b.id == _base.id,
              leading: Icon(_baseIcons[b.id]),
              trailing: b.id == _base.id ? const Icon(Icons.check) : null,
              title: Text(b.name),
              subtitle: Text(b.covers(here) ? b.description : '${b.description} (not available here)'),
              onTap: () => Navigator.pop(c, b),
            ),
        ]),
      ),
    );
    if (picked != null && mounted) {
      ref.read(persistenceProvider).setBasemap(picked.id.name);
      _tileErrors.clear();
      _offline.value = false;
      setState(() {
        _base = picked;
        // a tile layer disposes its provider when it is replaced
        _tiles = _newTiles();
        _underTiles = _newTiles();
      });
    }
  }

  double get _scale => pow(2, _controller.camera.zoom - kRefZoom).toDouble();

  /// Colour/size buttons set the pen and, with a drawing selected, restyle it.
  void _setColor(int c) {
    ref.read(toolProvider.notifier).setColor(c);
    ref.read(projectProvider.notifier).restyleSelected(color: c);
  }

  void _setSize(double px) {
    ref.read(toolProvider.notifier).setSize(px);
    ref.read(projectProvider.notifier).restyleSelected(widthRef: px / _scale);
  }

  void _openProjects() {
    _session.onFinish?.call(); // keep a finished-enough line/polygon
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProjectsScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(projectProvider);
    final ts = ref.watch(toolProvider);
    final st = ref.watch(settingsProvider);
    // sizes are shared with the small widgets below (rebuilt with this build)
    _kBtn = st.largeButtons ? 52 : 40;
    _kSwatch = st.largeButtons ? 34 : 24;
    _kIcon = st.largeButtons ? 28 : 22;
    final left = st.leftHanded;
    ref.watch(persistenceProvider); // keep autosave alive
    ref.listen(projectProvider.select((s) => s.loadSerial), (prev, _) {
      _session.cancel();
      final c = ref.read(projectProvider).startCamera;
      if (prev != null && c != null) {
        _controller.moveAndRotate(LatLng(c.lat, c.lon), c.zoom, c.rotation);
      }
    });
    ref.listen(toolProvider.select((s) => s.tool), (prev, t) {
      if (_session.pending.value.isNotEmpty) _session.onFinish?.call(prev);
      _session.cancel();
      if (t != ToolKind.select) ref.read(projectProvider.notifier).select(null);
    });

    Widget topRight() => _TopRight(
          ts: ts,
          base: _base,
          rotation: _rotation,
          onBase: _pickBase,
          onNorth: () => _controller.rotate(0),
          onLocate: _toggleLocate,
          locating: _posSub != null,
          onShare: _shareScreenshot,
          onExport: _shareGeoJson,
          onSettings: () => Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
          layer: project.activeLayer,
          onPanel: () => setState(() => _panelOpen = !_panelOpen),
          projectName: project.projectName,
          status: ref.read(persistenceProvider).status,
          onProjects: _openProjects,
        );
    final toolbar = _Toolbar(ts: ts, project: project, onColor: _setColor, onSize: _setSize);
    final wide = MediaQuery.sizeOf(context).width >= (st.largeButtons ? 1500 : 1000);

    return PopScope(
      canPop: !_panelOpen,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(() => _panelOpen = false);
      },
      child: Scaffold(
      body: Stack(children: [
        RepaintBoundary(
          key: _shotKey,
          child: Stack(fit: StackFit.expand, children: [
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
            if (_base.underlayTemplate case final under?)
              TileLayer(
                key: ValueKey('${_base.id}-under'),
                urlTemplate: under,
                tileProvider: _underTiles,
                tileBounds: _base.bounds,
                maxNativeZoom: 19,
                maxZoom: 22,
              ),
            Opacity(
              opacity: _base.underlayTemplate == null ? 1 : 0.6,
              child: TileLayer(
                key: ValueKey(_base.id),
                urlTemplate: _base.urlTemplate,
                wmsOptions: _base.wms,
                tileProvider: _tiles,
                tileBounds: _base.bounds,
                maxNativeZoom: _base.maxNativeZoom,
                maxZoom: 22,
                errorTileCallback: _onTileError,
              ),
            ),
            if (_myPos != null) ...[
              CircleLayer(circles: [
                CircleMarker(
                  point: _myPos!,
                  radius: _myAcc,
                  useRadiusInMeter: true,
                  color: const Color(0x222979FF),
                  borderColor: const Color(0x882979FF),
                  borderStrokeWidth: 1,
                ),
              ]),
              MarkerLayer(markers: [
                Marker(
                  point: _myPos!,
                  width: 22,
                  height: 22,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF2979FF),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                    ),
                  ),
                ),
              ]),
            ],
            DrawingOverlay(
              features: project.renderFeatures,
              hidden: _session.hidden,
              selectedId: project.selectedId,
            ),
            DraftOverlay(draft: _session.draft),
            Scalebar(
              alignment: Alignment.bottomLeft,
              padding: const EdgeInsets.all(14),
              lineColor: _base.isPhoto ? Colors.white : Colors.black,
              textStyle: TextStyle(
                  fontSize: 14, color: _base.isPhoto ? Colors.white : Colors.black),
            ),
          ],
        ),
        Positioned.fill(
          child: MapInputLayer(
            controller: _controller,
            session: _session,
            onMessage: _toast,
          ),
        ),
        if (ts.tool == ToolKind.select && project.selected != null && !_capturing)
          Positioned.fill(
            child: IgnorePointer(
              child: _RotateHandle(
                  controller: _controller, session: _session, feature: project.selected!),
            ),
          ),
        // Always readable, never behind a toggle (OSM attribution rules).
        // Above the input layer, otherwise the link could not be tapped.
        Align(
          alignment: Alignment.bottomRight,
          child: SafeArea(
            child: GestureDetector(
              onTap: () => launchUrl(Uri.parse(_base.attributionUrl),
                  mode: LaunchMode.externalApplication),
              child: Container(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.6),
                color: Colors.white70,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                child: Text('© ${_base.attribution}',
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontSize: 12, color: Colors.black)),
              ),
            ),
          ),
        ),
        MeasureLabels(
          controller: _controller,
          features: project.renderFeatures.whereType<MeasureFeature>().toList(),
          draft: _session.draft,
          units: st.units,
          onTap: (f) => showMeasureDetail(context, f, units: st.units),
        ),
          ]),
        ),
        SafeArea(
          child: Stack(children: [
            Positioned(
              top: 6,
              left: 6,
              right: 6,
              child: wide
                  ? Row(children: [
                      if (left) ...[topRight(), const SizedBox(width: 8)],
                      Expanded(
                        child: Align(
                          alignment: left ? Alignment.centerRight : Alignment.centerLeft,
                          child: toolbar,
                        ),
                      ),
                      if (!left) ...[const SizedBox(width: 8), topRight()],
                    ])
                  : Column(
                      crossAxisAlignment: left ? CrossAxisAlignment.start : CrossAxisAlignment.end,
                      children: [
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          reverse: !left,
                          child: topRight(),
                        ),
                        const SizedBox(height: 6),
                        Align(
                          alignment: left ? Alignment.centerRight : Alignment.centerLeft,
                          child: toolbar,
                        ),
                      ],
                    ),
            ),
            Positioned(
              top: (_kBtn + 14) * (wide ? 1 : 2) + 8,
              left: 0,
              right: 0,
              child: Center(
                child: ValueListenableBuilder<bool>(
                  valueListenable: _offline,
                  builder: (context, off, child) => off
                      ? Material(
                          color: Colors.orange.shade800,
                          borderRadius: BorderRadius.circular(16),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                            child: Text('Map tiles not loading (offline?) — drawing still works',
                                style: TextStyle(color: Colors.white)),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
            if (_panelOpen)
              Positioned(
                top: (_kBtn + 14) * (wide ? 1 : 2) + (wide ? 0 : 6),
                right: left ? null : 6,
                left: left ? 6 : null,
                bottom: 70,
                child: Align(
                  alignment: left ? Alignment.topLeft : Alignment.topRight,
                  child: _LayerPanel(
                    project: project,
                    onClose: () => setState(() => _panelOpen = false),
                    toast: _toast,
                  ),
                ),
              ),
            Positioned(
              bottom: wide ? 8 : 48,
              left: 0,
              right: 0,
              child: Center(child: _DraftChips(session: _session, tool: ts.tool)),
            ),
          ]),
        ),
      ]),
      ),
    );
  }
}

const _baseIcons = <BaseMapId, IconData>{
  BaseMapId.osm: Icons.map_outlined,
  BaseMapId.aerialNl: Icons.photo_camera_outlined,
  BaseMapId.satellite: Icons.satellite_alt,
  BaseMapId.terrain: Icons.terrain,
  BaseMapId.infrared: Icons.forest_outlined,
  BaseMapId.topo: Icons.landscape_outlined,
  BaseMapId.topoNl: Icons.landscape_outlined,
};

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

// Set at the top of DrawScreen.build (large-buttons setting).
double _kBtn = 40;
double _kSwatch = 24;
double _kIcon = 22;

const _paletteNames = ['Red', 'Orange', 'Yellow', 'Green', 'Blue', 'Purple', 'Black', 'White'];

class _Toolbar extends ConsumerWidget {
  const _Toolbar({
    required this.ts,
    required this.project,
    required this.onColor,
    required this.onSize,
  });
  final void Function(int) onColor;
  final void Function(double) onSize;
  final ToolState ts;
  final ProjectState project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.read(toolProvider.notifier);
    final pn = ref.read(projectProvider.notifier);
    const vDiv = SizedBox(height: 28, child: VerticalDivider(width: 12, thickness: 1));
    return Card(
      margin: EdgeInsets.zero,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
       Flexible(child: SingleChildScrollView(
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
          for (var i = 0; i < kPalette.length; i++)
            Semantics(
              button: true,
              selected: ts.color == kPalette[i],
              label: 'Color ${_paletteNames[i]}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onColor(kPalette[i]),
                child: Container(
                  width: _kSwatch,
                  height: _kSwatch,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: Color(kPalette[i]),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: ts.color == kPalette[i] ? Colors.teal : Colors.black26,
                      width: ts.color == kPalette[i] ? 3 : 1,
                    ),
                  ),
                  // selected state also shown by shape (not only colour)
                  child: ts.color == kPalette[i]
                      ? Icon(Icons.check,
                          size: _kSwatch * 0.6,
                          color: ThemeData.estimateBrightnessForColor(Color(kPalette[i])) ==
                                  Brightness.dark
                              ? Colors.white
                              : Colors.black)
                      : null,
                ),
              ),
            ),
        ]),
       )),
       // always visible, also when the tools scroll
       vDiv,
       _SizeButton(ts: ts, onSize: onSize),
       vDiv,
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: BoxConstraints.tightFor(width: _kBtn, height: _kBtn),
            padding: EdgeInsets.zero,
            onPressed: project.canUndo ? pn.undo : null,
            icon: Icon(Icons.undo, size: _kIcon),
            tooltip: 'Undo',
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: BoxConstraints.tightFor(width: _kBtn, height: _kBtn),
            padding: EdgeInsets.zero,
            onPressed: project.canRedo ? pn.redo : null,
            icon: Icon(Icons.redo, size: _kIcon),
            tooltip: 'Redo',
          ),
          if (project.selected != null) ...[
            vDiv,
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: BoxConstraints.tightFor(width: _kBtn, height: _kBtn),
              padding: EdgeInsets.zero,
              onPressed: () => pn.remove(project.selected!.id),
              icon: Icon(Icons.delete_outline, size: _kIcon, color: Colors.red),
              tooltip: 'Delete selected',
            ),
          ],
       const SizedBox(width: 4),
      ]),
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
            child: Icon(icon, size: _kIcon),
          ),
        ),
      );
}

class _SizeButton extends ConsumerWidget {
  const _SizeButton({required this.ts, required this.onSize});
  final void Function(double) onSize;
  final ToolState ts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Semantics(
      button: true,
      label: 'Size ${ts.sizePx.toInt()}. Long press for presets',
      excludeSemantics: true,
      child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showModalBottomSheet<void>(
        context: context,
        builder: (_) => _SizeSheet(onSize: onSize),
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
        if (v != null) onSize(v);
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
      ),
    );
  }
}

class _SizeSheet extends ConsumerWidget {
  const _SizeSheet({required this.onSize});
  final void Function(double) onSize;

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
          Slider(value: ts.sizePx.clamp(1, 64), min: 1, max: 64, onChanged: n.setSize, onChangeEnd: onSize),
          Wrap(spacing: 8, children: [
            for (final p in kSizePresets)
              ChoiceChip(
                label: Text('${p.$1} ${p.$2.toInt()}'),
                selected: ts.sizePx == p.$2,
                onSelected: (_) => onSize(p.$2),
              ),
          ]),
          const SizedBox(height: 8),
          const Text('Drawings stick to the map: they grow and shrink when you zoom.',
              style: TextStyle(fontSize: 12)),
        ]),
      ),
    );
  }
}

class _TopRight extends ConsumerWidget {
  const _TopRight({
    required this.ts, required this.base, required this.rotation,
    required this.onBase, required this.onNorth,
    required this.onLocate, required this.locating,
    required this.onShare, required this.onExport, required this.onSettings,
    required this.layer, required this.onPanel,
    required this.projectName, required this.onProjects, required this.status,
  });
  final ToolState ts;
  final BaseMap base;
  final double rotation;
  final VoidCallback onBase, onNorth, onLocate, onShare, onExport, onSettings, onPanel, onProjects;
  final bool locating;
  final Layer layer;
  final String projectName;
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
    Widget btn(IconData i, String tip, VoidCallback f, {bool on = false}) {
      final style = IconButton.styleFrom(visualDensity: VisualDensity.compact);
      final ic = Icon(i, size: _kIcon);
      final c = BoxConstraints.tightFor(width: _kBtn, height: _kBtn);
      return on
          ? IconButton.filled(
              style: style, constraints: c, padding: EdgeInsets.zero, onPressed: f, icon: ic, tooltip: tip)
          : IconButton.filledTonal(
              style: style, constraints: c, padding: EdgeInsets.zero, onPressed: f, icon: ic, tooltip: tip);
    }

    const gap = SizedBox(width: 4);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (rotation != 0) ...[btn(Icons.explore, 'North (reset rotation)', onNorth), gap],
      btn(icon, '$label (tap to change)', () => n.setInput(next)),
      gap,
      btn(Icons.map_outlined, 'Basemap: ${base.name}', onBase),
      gap,
      btn(Icons.my_location, locating ? 'Stop locating' : 'Show my location', onLocate, on: locating),
      gap,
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
              SaveStatus.saved => Icons.check_circle_outline,
              SaveStatus.pending => Icons.sync,
              SaveStatus.error => Icons.error,
            },
            size: 20,
            color: st == SaveStatus.error ? Colors.red : null,
          ),
        ),
      ),
      gap,
      btn(Icons.folder_open, 'Projects: $projectName', onProjects),
      gap,
      PopupMenuButton<String>(
        tooltip: 'More',
        icon: Icon(Icons.more_vert, size: _kIcon),
        onSelected: (v) => switch (v) {
          'share' => onShare(),
          'export' => onExport(),
          _ => onSettings(),
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'share', child: ListTile(leading: Icon(Icons.ios_share), title: Text('Share screenshot'))),
          PopupMenuItem(value: 'export', child: ListTile(leading: Icon(Icons.data_object), title: Text('Export GeoJSON'))),
          PopupMenuItem(value: 'settings', child: ListTile(leading: Icon(Icons.settings), title: Text('Settings'))),
        ],
      ),
      gap,
      ActionChip(
        visualDensity: VisualDensity.compact,
        avatar: Icon(
          layer.locked ? Icons.lock : (layer.visible ? Icons.layers_outlined : Icons.visibility_off),
          size: 16,
        ),
        label: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 110),
          child: Text(layer.name, overflow: TextOverflow.ellipsis),
        ),
        onPressed: onPanel,
      ),
      gap,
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
        width: 320,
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
            child: ReorderableListView(
              shrinkWrap: true,
              buildDefaultDragHandles: false,
              // list shows the top layer first; state stores bottom first
              onReorderItem: (from, to) =>
                  n.reorderLayer(layers.length - 1 - from, layers.length - 1 - to),
              children: [
                for (final (i, l) in layers.indexed)
                  Material(
                    key: ValueKey(l.id),
                    color: l.id == project.activeLayerId
                        ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.6)
                        : Colors.transparent,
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
                        if (layers.length > 1)
                          ReorderableDragStartListener(
                            index: i,
                            child: Tooltip(
                              message: 'Drag to reorder',
                              child: SizedBox(
                                  width: 32, height: 40, child: const Icon(Icons.drag_handle)),
                            ),
                          ),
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

/// Round handle above the selected drawing; dragging it is handled by
/// MapInputLayer (same geometry via [rotateHandle]).
class _RotateHandle extends StatelessWidget {
  const _RotateHandle({required this.controller, required this.session, required this.feature});
  final MapController controller;
  final DrawSession session;
  final Feature feature;

  @override
  Widget build(BuildContext context) => StreamBuilder<MapEvent>(
        stream: controller.mapEventStream,
        builder: (context, _) => ValueListenableBuilder<String?>(
          valueListenable: session.hidden,
          builder: (context, moving, child) {
            final h = moving != null ? null : rotateHandle(controller.camera, feature);
            if (h == null) return const SizedBox.shrink();
            return Stack(children: [
              Positioned(
                left: h.$2.dx - 18,
                top: h.$2.dy - 18,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFF00897B), width: 2),
                  ),
                  child: const Icon(Icons.rotate_right, size: 22, color: Color(0xFF00695C)),
                ),
              ),
            ]);
          },
        ),
      );
}
