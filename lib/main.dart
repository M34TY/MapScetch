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
