import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:mapscetch/spike/spike_data.dart';

void main() {
  test('projectMercator origin and equator', () {
    final p = projectMercator(0, 0, 0);
    expect(p.dx, closeTo(128, 1e-6));
    expect(p.dy, closeTo(128, 1e-6));
  });

  test('generateSpikeFeatures makes expected vertex budget', () {
    final f = generateSpikeFeatures(
        center: const LatLng(52.37, 4.89), vertexTotal: 5000);
    expect(f.length, 50);
  });
}
