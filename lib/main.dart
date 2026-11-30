import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app/draw_screen.dart';
import 'data/persistence.dart';
import 'data/repository.dart';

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

class MapScetchApp extends StatelessWidget {
  const MapScetchApp({super.key, this.recovered = false});
  final bool recovered;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MapScetch',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: DrawScreen(dbRecovered: recovered),
    );
  }
}
