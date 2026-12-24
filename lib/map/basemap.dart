import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

/// Optional key for worldwide satellite imagery. Comes from --dart-define,
/// never committed. Without it that map is simply not offered.
const _mapTilerKey = String.fromEnvironment('MAPTILER_KEY');

enum BaseMapId { osm, topo, topoNl, aerialNl, satellite, infrared, terrain }

class BaseMap {
  const BaseMap({
    required this.id,
    required this.name,
    required this.description,
    required this.attribution,
    required this.attributionUrl,
    this.urlTemplate,
    this.wmsUrl,
    this.wmsLayer = '',
    this.underlayTemplate,
    this.maxNativeZoom = 19,
    this.requiresKey = false,
    this.nlOnly = false,
  }) : assert((urlTemplate == null) != (wmsUrl == null));

  final BaseMapId id;
  final String name, description, attribution, attributionUrl;

  /// XYZ / WMTS-REST source, or a WMS source ([wmsUrl]).
  final String? urlTemplate;
  final String? wmsUrl;
  final String wmsLayer;

  /// Quiet map under a source that has gaps; the source is then translucent.
  final String? underlayTemplate;
  final int maxNativeZoom;
  final bool requiresKey;
  final bool nlOnly;

  bool get available => !requiresKey || _mapTilerKey.isNotEmpty;

  /// Dark photo background: overlays on the map need light text.
  bool get isPhoto =>
      id == BaseMapId.aerialNl || id == BaseMapId.satellite || id == BaseMapId.infrared;

  /// Tiles outside these bounds are never requested.
  LatLngBounds? get bounds => nlOnly ? _nl : null;

  bool covers(LatLng p) => bounds?.contains(p) ?? true;

  WMSTileLayerOptions? get wms => wmsUrl == null
      ? null
      : WMSTileLayerOptions(
          baseUrl: wmsUrl!,
          layers: [wmsLayer],
          format: 'image/png',
          version: '1.3.0',
        );
}

final _nl = LatLngBounds(const LatLng(50.6, 3.1), const LatLng(53.7, 7.4));

const _pdok = 'https://service.pdok.nl';

/// Identifies the app to the tile servers (required by the OSM tile policy).
const kTileUserAgent = 'MapScetch/1.0 (+https://github.com/M34TY/MapScetch)';

/// All sources are usable without a key or payment, except [satellite].
/// PDOK layers, zoom limits and formats checked against the live services on
/// 2026-12-24.
const _all = <BaseMap>[
  BaseMap(
    id: BaseMapId.osm,
    name: 'OpenStreetMap',
    description: 'Streets, worldwide',
    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    attribution: 'OpenStreetMap contributors',
    attributionUrl: 'https://www.openstreetmap.org/copyright',
  ),
  BaseMap(
    id: BaseMapId.aerialNl,
    name: 'Aerial photo',
    description: 'Netherlands, high resolution, taken in winter: bare trees',
    urlTemplate: '$_pdok/hwh/luchtfotorgb/wmts/v1_0/Actueel_orthoHR/EPSG:3857/{z}/{x}/{y}.jpeg',
    attribution: 'Beeldmateriaal Nederland / PDOK (CC BY 4.0)',
    attributionUrl: 'https://www.pdok.nl',
    maxNativeZoom: 21,
    nlOnly: true,
  ),
  BaseMap(
    id: BaseMapId.satellite,
    name: 'Satellite',
    description: 'Worldwide',
    urlTemplate: 'https://api.maptiler.com/tiles/satellite-v2/{z}/{x}/{y}.jpg?key=$_mapTilerKey',
    attribution: 'MapTiler, OpenStreetMap contributors',
    attributionUrl: 'https://www.maptiler.com/copyright/',
    maxNativeZoom: 20,
    requiresKey: true,
  ),
  BaseMap(
    id: BaseMapId.terrain,
    name: 'Terrain without trees',
    description: 'Netherlands, LiDAR ground height; buildings show the plain map',
    underlayTemplate: '$_pdok/kadaster/brt-achtergrondkaart/wmts/v2_0/grijs/EPSG:3857/{z}/{x}/{y}.png',
    wmsUrl: '$_pdok/rws/ahn/wms/v1_0?',
    wmsLayer: 'dtm_05m',
    attribution: 'AHN, Kadaster / PDOK (CC0, CC BY 4.0)',
    attributionUrl: 'https://www.ahn.nl',
    nlOnly: true,
  ),
  BaseMap(
    id: BaseMapId.infrared,
    name: 'Infrared aerial',
    description: 'Netherlands, vegetation shows red',
    urlTemplate: '$_pdok/hwh/luchtfotocir/wmts/v1_0/Actueel_orthoHRIR/EPSG:3857/{z}/{x}/{y}.jpeg',
    attribution: 'Beeldmateriaal Nederland / PDOK (CC BY 4.0)',
    attributionUrl: 'https://www.pdok.nl',
    maxNativeZoom: 21,
    nlOnly: true,
  ),
  BaseMap(
    id: BaseMapId.topo,
    name: 'Topographic',
    description: 'Worldwide, contour lines',
    urlTemplate: 'https://tile.opentopomap.org/{z}/{x}/{y}.png',
    attribution: 'OpenStreetMap contributors, SRTM | OpenTopoMap (CC BY-SA)',
    attributionUrl: 'https://opentopomap.org/about',
    maxNativeZoom: 17,
  ),
  BaseMap(
    id: BaseMapId.topoNl,
    name: 'Topographic (NL)',
    description: 'Netherlands, Kadaster map',
    urlTemplate: '$_pdok/kadaster/brt-achtergrondkaart/wmts/v2_0/standaard/EPSG:3857/{z}/{x}/{y}.png',
    attribution: 'Kadaster / PDOK (CC BY 4.0)',
    attributionUrl: 'https://www.pdok.nl',
    nlOnly: true,
  ),
];

/// Maps this build can show; the first one is the default.
final baseMaps = [for (final b in _all) if (b.available) b];

BaseMap baseMapByName(String? name) =>
    baseMaps.firstWhere((b) => b.id.name == name, orElse: () => baseMaps.first);
