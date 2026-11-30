import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../map/basemap.dart';
import '../spike/frame_stats.dart';
import '../spike/input_test_screen.dart';
import '../spike/spike_data.dart';
import '../spike/spike_overlay.dart';

const _start = LatLng(52.3731, 4.8922); // Amsterdam

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _controller = MapController();
  final _stats = FrameStats();
  BaseMap _base = baseMaps.first;
  int _vertices = 5000;
  bool _cull = true;
  bool _showSpike = true;
  double _rotation = 0;
  late List<SpikeFeature> _features = _gen();

  List<SpikeFeature> _gen() =>
      generateSpikeFeatures(center: _start, vertexTotal: _vertices);

  @override
  void dispose() {
    _stats.dispose();
    super.dispose();
  }

  Future<void> _pickBase() async {
    final picked = await showModalBottomSheet<BaseMap>(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final b in baseMaps)
              ListTile(
                enabled: b.available,
                selected: b.id == _base.id,
                title: Text(b.name),
                subtitle: Text(!b.available
                    ? 'Needs MAPTILER_KEY'
                    : (b.regionNote ?? b.attribution)),
                onTap: () => Navigator.pop(c, b),
              ),
          ],
        ),
      ),
    );
    if (picked != null) setState(() => _base = picked);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _controller,
            options: MapOptions(
              initialCenter: _start,
              initialZoom: 14,
              minZoom: 2,
              maxZoom: 22,
              onPositionChanged: (cam, _) {
                if (cam.rotation != _rotation) {
                  setState(() => _rotation = cam.rotation);
                }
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
              if (_showSpike)
                SpikeOverlay(
                  features: _features,
                  widthRefPx: 2,
                  cull: _cull,
                ),
              RichAttributionWidget(
                alignment: AttributionAlignment.bottomLeft,
                attributions: [TextSourceAttribution(_base.attribution)],
              ),
              const Scalebar(alignment: Alignment.bottomCenter),
            ],
          ),
          SafeArea(child: _hud()),
        ],
      ),
    );
  }

  Widget _hud() {
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Card(
          color: Colors.black87,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListenableBuilder(
                  listenable: _stats,
                  builder: (context, child) => Text(
                    'build p50/p90 ${_stats.buildP50.toStringAsFixed(1)}/${_stats.buildP90.toStringAsFixed(1)} ms\n'
                    'raster p50/p90 ${_stats.rasterP50.toStringAsFixed(1)}/${_stats.rasterP90.toStringAsFixed(1)} ms\n'
                    'jank ${_stats.jankPercent.toStringAsFixed(1)}%  verts $_vertices',
                    style: const TextStyle(
                        color: Colors.white, fontFamily: 'monospace', fontSize: 12),
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(spacing: 4, children: [
                  for (final n in [1000, 5000, 20000, 50000])
                    ChoiceChip(
                      label: Text('${n ~/ 1000}k'),
                      selected: _vertices == n,
                      onSelected: (_) => setState(() {
                        _vertices = n;
                        _features = _gen();
                        _stats.reset();
                      }),
                    ),
                  FilterChip(
                    label: const Text('cull'),
                    selected: _cull,
                    onSelected: (v) => setState(() => _cull = v),
                  ),
                  FilterChip(
                    label: const Text('draw'),
                    selected: _showSpike,
                    onSelected: (v) => setState(() => _showSpike = v),
                  ),
                  ActionChip(label: const Text('reset'), onPressed: _stats.reset),
                  ActionChip(
                    avatar: const Icon(Icons.edit, size: 16),
                    label: const Text('S Pen test'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const InputTestScreen()),
                    ),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.layers, size: 16),
                    label: Text(_base.name),
                    onPressed: _pickBase,
                  ),
                  if (_rotation != 0)
                    ActionChip(
                      avatar: const Icon(Icons.explore, size: 16),
                      label: const Text('north'),
                      onPressed: () => _controller.rotate(0),
                    ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
