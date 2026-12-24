import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../map/basemap.dart';
import '../state/settings.dart';
import 'pen_test_screen.dart' show InputTestScreen;

/// Keep in step with `version:` in pubspec.yaml (checked by a test).
const kAppVersion = '1.0.0';
const kPrivacyUrl =
    'https://github.com/M34TY/MapScetch/blob/ccr-3879ce5a-5slpbw/docs/PRIVACY.md';

Future<void> _open(String url) =>
    launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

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
        const _Header('Help'),
        const ListTile(
          leading: Icon(Icons.touch_app_outlined),
          title: Text('Gestures'),
          subtitle: Text(
              'Two fingers: move, zoom and rotate. In "Stylus only" one finger moves the map.\n'
              'S Pen side button: hold while drawing to erase.\n'
              'Line, polygon, measure: tap points, then Done or double-tap.\n'
              'Select: drag to move, use the round handle to rotate, tap a color or size to change it.\n'
              'Size button: long press for presets.'),
        ),
        ListTile(
          leading: const Icon(Icons.edit),
          title: const Text('Pen test'),
          subtitle: const Text('Check what the app sees from your pen, side button and fingers'),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => const InputTestScreen())),
        ),
        const _Header('Map sources'),
        for (final b in baseMaps)
          ListTile(
            dense: true,
            title: Text(b.name),
            subtitle: Text('© ${b.attribution}'),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => _open(b.attributionUrl),
          ),
        ListTile(
          dense: true,
          title: const Text('Report an error in OpenStreetMap'),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => _open('https://www.openstreetmap.org/fixthemap'),
        ),
        const _Header('About'),
        ListTile(
          leading: const Icon(Icons.privacy_tip_outlined),
          title: const Text('Privacy policy'),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => _open(kPrivacyUrl),
        ),
        ListTile(
          leading: const Icon(Icons.description_outlined),
          title: const Text('Open-source licenses'),
          onTap: () => showLicensePage(
              context: context, applicationName: 'MapScetch', applicationVersion: kAppVersion),
        ),
        const ListTile(
          leading: Icon(Icons.info_outline),
          title: Text('MapScetch'),
          subtitle: Text('Version $kAppVersion\n'
              'Measurements are indicative; not for surveying, legal or safety-critical use.'),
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
