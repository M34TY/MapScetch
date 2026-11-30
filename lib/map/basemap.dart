/// Basemap registry. Keys come from --dart-define, never committed.
const _mapTilerKey = String.fromEnvironment('MAPTILER_KEY');

enum BaseMapId { osm, satellite, infrared }

class BaseMap {
  const BaseMap({
    required this.id,
    required this.name,
    required this.urlTemplate,
    required this.attribution,
    this.tileSize = 256,
    this.maxNativeZoom = 19,
    this.requiresKey = false,
    this.regionNote,
    this.devOnly = false,
  });

  final BaseMapId id;
  final String name;
  final String urlTemplate;
  final String attribution;
  final double tileSize;
  final int maxNativeZoom;
  final bool requiresKey;
  final String? regionNote;
  final bool devOnly;

  bool get available => !requiresKey || _mapTilerKey.isNotEmpty;
}

const osmDev = BaseMap(
  id: BaseMapId.osm,
  name: 'OSM (dev only)',
  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  attribution: '© OpenStreetMap contributors',
  devOnly: true,
);

final baseMaps = <BaseMap>[
  osmDev,
  const BaseMap(
    id: BaseMapId.satellite,
    name: 'Satellite',
    urlTemplate:
        'https://api.maptiler.com/tiles/satellite-v2/{z}/{x}/{y}.jpg?key=$_mapTilerKey',
    attribution: '© MapTiler © OpenStreetMap contributors',
    maxNativeZoom: 20,
    requiresKey: true,
  ),
  // NL infrared (PDOK CIR) — WMTS layer id + matrix confirmed in Phase 0.
  const BaseMap(
    id: BaseMapId.infrared,
    name: 'Infrared (NL)',
    urlTemplate:
        'https://service.pdok.nl/hwh/luchtfotocir/wmts/v1_0/Actueel_ortho25IR/EPSG:3857/{z}/{x}/{y}.jpeg',
    attribution: 'Beeldmateriaal Nederland / Kadaster (CC-BY)',
    maxNativeZoom: 19,
    regionNote: 'Netherlands only',
  ),
];
