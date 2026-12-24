import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app/draw_screen.dart';
import 'data/persistence.dart';
import 'data/repository.dart';
import 'state/settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await _start();
  } catch (e) {
    // e.g. disk full: say so instead of a blank screen
    runApp(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              'MapScetch could not open its storage.\n'
              'Free some space on the device and start the app again.\n\n$e',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    ));
  }
}

Future<void> _start() async {
  final dir = await getApplicationSupportDirectory();
  final opened = openDatabaseSafe(p.join(dir.path, 'mapscetch.db'));
  final repo = SqliteRepository(opened.db);
  final container = ProviderContainer(overrides: [
    repositoryProvider.overrideWithValue(repo),
  ]);
  container.read(persistenceProvider).bootstrap();
  runApp(UncontrolledProviderScope(
    container: container,
    child: MapScetchApp(recovered: opened.recovered),
  ));
}

class MapScetchApp extends ConsumerWidget {
  const MapScetchApp({super.key, this.recovered = false});
  final bool recovered;

  static const _seed = Colors.teal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(settingsProvider.select((s) => s.theme));
    final light = ThemeData(colorSchemeSeed: _seed, useMaterial3: true);
    final dark = ThemeData(colorSchemeSeed: _seed, brightness: Brightness.dark, useMaterial3: true);
    // "Sun": maximum-contrast light theme for outdoor use.
    final sun = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: _seed, contrastLevel: 1.0),
    );
    return MaterialApp(
      title: 'MapScetch',
      debugShowCheckedModeBanner: false,
      theme: t == AppTheme.sun ? sun : light,
      darkTheme: dark,
      themeMode: switch (t) {
        AppTheme.system => ThemeMode.system,
        AppTheme.dark => ThemeMode.dark,
        _ => ThemeMode.light,
      },
      home: DrawScreen(dbRecovered: recovered),
    );
  }
}
