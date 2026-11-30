import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapscetch/app/draw_screen.dart';
import 'package:mapscetch/data/persistence.dart';
import 'package:mapscetch/data/repository.dart';
import 'package:mapscetch/domain/feature.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:mapscetch/state/state.dart';

void main() {
  testWidgets('draw screen builds; measure line draws and gets a label', (tester) async {
    tester.view.physicalSize = const Size(2000, 1250);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final repo = SqliteRepository(sqlite3.openInMemory());
    final container = ProviderContainer(overrides: [repositoryProvider.overrideWithValue(repo)]);
    addTearDown(container.dispose);
    container.read(persistenceProvider).bootstrap();
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: DrawScreen()),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);

    container.read(toolProvider.notifier).setTool(ToolKind.measureLine);
    await tester.pump();

    Future<void> tap(Offset p) async {
      final g = await tester.startGesture(p, kind: PointerDeviceKind.stylus);
      await g.up();
      await tester.pump(const Duration(milliseconds: 500));
    }

    await tap(const Offset(900, 600));
    await tap(const Offset(1300, 600));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Done'));
    await tester.pump(const Duration(milliseconds: 300));
    final feats = container.read(projectProvider).features;
    expect(feats.length, 1);
    expect(feats.single, isA<MeasureFeature>());
    // a label like "xx m" is on screen
    expect(find.textContaining(RegExp(r'\d m$')), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
