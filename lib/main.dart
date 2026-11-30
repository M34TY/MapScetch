import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/draw_screen.dart';

void main() {
  runApp(const ProviderScope(child: MapScetchApp()));
}

class MapScetchApp extends StatelessWidget {
  const MapScetchApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MapScetch',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: const DrawScreen(),
    );
  }
}
