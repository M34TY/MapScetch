import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AppTheme { system, light, dark, sun }

enum Units { metric, imperial }

class AppSettings {
  const AppSettings({
    this.theme = AppTheme.system,
    this.units = Units.metric,
    this.leftHanded = false,
    this.largeButtons = false,
  });
  final AppTheme theme;
  final Units units;
  final bool leftHanded;
  final bool largeButtons;

  AppSettings copyWith({AppTheme? theme, Units? units, bool? leftHanded, bool? largeButtons}) =>
      AppSettings(
        theme: theme ?? this.theme,
        units: units ?? this.units,
        leftHanded: leftHanded ?? this.leftHanded,
        largeButtons: largeButtons ?? this.largeButtons,
      );

  String toJson() => jsonEncode({
        'theme': theme.index,
        'units': units.index,
        'left': leftHanded,
        'large': largeButtons,
      });

  static AppSettings fromJson(String raw) {
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      int idx(String k, int max) => ((m[k] as num?)?.toInt() ?? 0).clamp(0, max);
      return AppSettings(
        theme: AppTheme.values[idx('theme', AppTheme.values.length - 1)],
        units: Units.values[idx('units', Units.values.length - 1)],
        leftHanded: m['left'] == true,
        largeButtons: m['large'] == true,
      );
    } catch (_) {
      return const AppSettings();
    }
  }
}

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => const AppSettings();
  void set(AppSettings s) => state = s;
  void setTheme(AppTheme t) => state = state.copyWith(theme: t);
  void setUnits(Units u) => state = state.copyWith(units: u);
  void setLeftHanded(bool v) => state = state.copyWith(leftHanded: v);
  void setLargeButtons(bool v) => state = state.copyWith(largeButtons: v);
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
