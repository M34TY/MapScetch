import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapscetch/app/draw_screen.dart';
import 'package:mapscetch/data/persistence.dart';
import 'package:mapscetch/data/repository.dart';
import 'package:mapscetch/domain/feature.dart';
import 'package:mapscetch/state/settings.dart';
import 'package:mapscetch/state/state.dart';
import 'package:sqlite3/sqlite3.dart';

/// End-to-end checks on the real screen with scripted pen/finger input.
/// Set SHOTS=<dir> (and FONTS=<material_fonts dir>) to also write PNGs.
final shots = Platform.environment['SHOTS'];

Future<void> loadFonts() async {
  final dir = Platform.environment['FONTS'];
  if (dir == null) return;
  Future<ByteData> f(String n) async =>
      ByteData.sublistView(await File('$dir/$n').readAsBytes());
  await (FontLoader('MaterialIcons')..addFont(f('MaterialIcons-Regular.otf'))).load();
  await (FontLoader('Roboto')
        ..addFont(f('Roboto-Regular.ttf'))
        ..addFont(f('Roboto-Medium.ttf'))
        ..addFont(f('Roboto-Bold.ttf')))
      .load();
}

void main() {
  setUpAll(loadFonts);

  Future<ProviderContainer> open(WidgetTester t, Size size, {void Function(ProviderContainer)? setup}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = SqliteRepository(sqlite3.openInMemory());
    final c = ProviderContainer(overrides: [repositoryProvider.overrideWithValue(repo)]);
    addTearDown(c.dispose);
    c.read(persistenceProvider).bootstrap();
    setup?.call(c);
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: Colors.teal),
        home: const RepaintBoundary(key: Key('shot'), child: DrawScreen()),
      ),
    ));
    await t.pump(const Duration(milliseconds: 200));
    return c;
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (shots == null) return;
    final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
    await t.runAsync(() async {
      final img = await b.toImage();
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      await File('$shots/$name.png').writeAsBytes(d!.buffer.asUint8List());
    });
  }

  Future<void> drag(WidgetTester t, List<Offset> pts,
      {PointerDeviceKind kind = PointerDeviceKind.stylus, int buttons = kPrimaryButton}) async {
    final g = await t.createGesture(kind: kind, buttons: buttons);
    await g.down(pts.first);
    for (final p in pts.skip(1)) {
      await g.moveTo(p);
      await t.pump(const Duration(milliseconds: 8));
    }
    await g.up();
    await t.pump(const Duration(milliseconds: 500));
  }

  for (final (name, size) in const [
    ('landscape', Size(1280, 800)),
    ('portrait', Size(800, 1280)),
    ('phone', Size(400, 850)),
    ('phone_landscape', Size(850, 400)),
  ]) {
    for (final large in [false, true]) {
      testWidgets('layout $name large=$large: no overflow, undo and layers reachable', (t) async {
        await open(t, size, setup: (c) => c.read(settingsProvider.notifier).setLargeButtons(large));
        expect(t.takeException(), isNull);
        expect(t.getRect(find.bySemanticsLabel(RegExp('^Size'))).right, lessThanOrEqualTo(size.width));
        for (final tip in ['Undo', 'Layers']) {
          final r = t.getRect(find.byTooltip(tip).first);
          expect(r.left >= 0 && r.right <= size.width, isTrue, reason: '$tip at $r');
        }
        await t.tap(find.byTooltip('Layers').first);
        await t.pump(const Duration(milliseconds: 300));
        expect(find.text('Layer 1'), findsWidgets);
        expect(t.takeException(), isNull);
        await shot(t, '$name${large ? '_large' : ''}');
      });
    }
  }

  testWidgets('box: draw, rotate by handle, recolour; undo each', (t) async {
    final c = await open(t, const Size(1280, 800));
    final tool = c.read(toolProvider.notifier);
    tool.setTool(ToolKind.box);
    await t.pump();
    await drag(t, const [Offset(500, 350), Offset(600, 450), Offset(800, 500)]);
    final before = c.read(projectProvider).features.single;
    expect(before, isA<BoxFeature>());

    tool.setTool(ToolKind.select);
    await t.pump();
    await drag(t, const [Offset(650, 425)]); // tap inside
    expect(c.read(projectProvider).selectedId, before.id);
    expect(find.byIcon(Icons.rotate_right), findsOneWidget);
    await shot(t, 'selected');

    // handle is 40 px above the box; drag it a quarter turn clockwise
    final h = t.getCenter(find.byIcon(Icons.rotate_right));
    expect((h - const Offset(650, 310)).distance, lessThan(2));
    await drag(t, [h, const Offset(730, 350), const Offset(765, 425)]);
    final turned = c.read(projectProvider).features.single;
    expect(turned.refBounds.width, closeTo(before.refBounds.height, 1e-3));
    expect((turned.refBounds.center - before.refBounds.center).distance, lessThan(1e-3));

    await t.ensureVisible(find.bySemanticsLabel('Color Blue'));
    await t.pump();
    await t.tap(find.bySemanticsLabel('Color Blue'));
    await t.pump();
    expect(c.read(projectProvider).features.single.style.color, kPalette[4]);

    c.read(projectProvider.notifier)
      ..undo()
      ..undo();
    expect(c.read(projectProvider).features.single, same(before));
  });

  testWidgets('pen side button erases part of a line; finger never draws in stylus-only', (t) async {
    final c = await open(t, const Size(1280, 800));
    c.read(toolProvider.notifier).setTool(ToolKind.freehand);
    await t.pump();
    await drag(t, [for (var x = 400.0; x <= 900; x += 20) Offset(x, 400)]);
    expect(c.read(projectProvider).features.length, 1);

    await drag(t, const [Offset(650, 340), Offset(650, 400), Offset(650, 460)],
        buttons: kPrimaryButton | kPrimaryStylusButton);
    expect(c.read(projectProvider).features.length, 2);
    expect(c.read(toolProvider).tool, ToolKind.freehand);
    c.read(projectProvider.notifier).undo();
    expect(c.read(projectProvider).features.length, 1);

    // outlast the palm window (wall clock)
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 350)));
    await drag(t, const [Offset(400, 600), Offset(500, 600), Offset(600, 650)],
        kind: PointerDeviceKind.touch);
    expect(c.read(projectProvider).features.length, 1);
  });

  testWidgets('switching tool keeps a started line', (t) async {
    final c = await open(t, const Size(1280, 800));
    c.read(toolProvider.notifier).setTool(ToolKind.line);
    await t.pump();
    await drag(t, const [Offset(400, 400)]);
    await drag(t, const [Offset(600, 500)]);
    c.read(toolProvider.notifier).setTool(ToolKind.freehand);
    await t.pump();
    expect(c.read(projectProvider).features.single, isA<LineFeature>());
  });

  testWidgets('basemap sheet lists maps without a key', (t) async {
    await open(t, const Size(1280, 800));
    await t.tap(find.byTooltip('Basemap: OpenStreetMap'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Terrain without trees'), findsOneWidget);
    expect(find.text('Satellite'), findsNothing);
    await shot(t, 'basemaps');
    await t.tap(find.text('Topographic'));
    await t.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Basemap: Topographic'), findsOneWidget);
    // attribution is visible and on top (its link can be tapped)
    expect(find.textContaining('OpenTopoMap').hitTestable(), findsOneWidget);
  });
}
