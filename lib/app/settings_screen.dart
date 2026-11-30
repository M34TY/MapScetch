import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../spike/input_test_screen.dart' show InputTestScreen;
import '../state/settings.dart';
import 'map_screen.dart' show MapScreen;

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(children: [
        const _Header('Appearance'),
        ListTile(
          title: const Text('Theme'),
          subtitle: const Text('Sun = maximum contrast for bright daylight'),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<AppTheme>(
            segments: const [
              ButtonSegment(value: AppTheme.system, label: Text('System')),
              ButtonSegment(value: AppTheme.light, label: Text('Light')),
              ButtonSegment(value: AppTheme.dark, label: Text('Dark')),
              ButtonSegment(value: AppTheme.sun, label: Text('Sun')),
            ],
            selected: {s.theme},
            onSelectionChanged: (v) => n.setTheme(v.first),
          ),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          title: const Text('Left-handed layout'),
          subtitle: const Text('Toolbar on the right, controls and layers on the left'),
          value: s.leftHanded,
          onChanged: n.setLeftHanded,
        ),
        SwitchListTile(
          title: const Text('Large buttons'),
          subtitle: const Text('48 dp+ touch targets (accessibility)'),
          value: s.largeButtons,
          onChanged: n.setLargeButtons,
        ),
        const _Header('Measuring'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<Units>(
            segments: const [
              ButtonSegment(value: Units.metric, label: Text('Metric (m, km, ha)')),
              ButtonSegment(value: Units.imperial, label: Text('Imperial (ft, mi, ac)')),
            ],
            selected: {s.units},
            onSelectionChanged: (v) => n.setUnits(v.first),
          ),
        ),
        const _Header('Developer'),
        ListTile(
          leading: const Icon(Icons.speed),
          title: const Text('Perf spike'),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => const MapScreen())),
        ),
        ListTile(
          leading: const Icon(Icons.edit),
          title: const Text('S Pen input test'),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => const InputTestScreen())),
        ),
        const _Header('About'),
        const ListTile(
          title: Text('MapScetch'),
          subtitle: Text(
              'Map data © OpenStreetMap contributors. Imagery © their respective providers. '
              'Stylus-first drawing on maps.'),
        ),
      ]),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(text,
            style: Theme.of(context)
                .textTheme
                .labelLarge
                ?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );
}
