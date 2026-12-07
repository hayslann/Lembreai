import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum LembrePalette {
  amethyst('Ametista', Color(0xff7844ed)),
  lilac('Lilás', Color(0xff9257bc)),
  indigo('Azul índigo', Color(0xff535dc6));

  const LembrePalette(this.label, this.color);
  final String label;
  final Color color;
}

class LembreAppearance {
  const LembreAppearance({
    this.mode = ThemeMode.system,
    this.palette = LembrePalette.amethyst,
    this.showMascot = true,
    this.animate = true,
    this.enlargeText = false,
  });

  final ThemeMode mode;
  final LembrePalette palette;
  final bool showMascot;
  final bool animate;
  final bool enlargeText;

  static LembreAppearance read(SharedPreferences prefs) => LembreAppearance(
    mode: ThemeMode.values.firstWhere((v) => v.name == prefs.getString('appearance.theme'),
        orElse: () => ThemeMode.system),
    palette: LembrePalette.values.firstWhere((v) => v.name == prefs.getString('appearance.palette'),
        orElse: () => LembrePalette.amethyst),
    showMascot: prefs.getBool('appearance.mascot') ?? true,
    animate: prefs.getBool('appearance.motion') ?? true,
    enlargeText: prefs.getBool('appearance.enlarge') ?? false,
  );

  Future<void> save(SharedPreferences prefs) async {
    await prefs.setString('appearance.theme', mode.name);
    await prefs.setString('appearance.palette', palette.name);
    await prefs.setBool('appearance.mascot', showMascot);
    await prefs.setBool('appearance.motion', animate);
    await prefs.setBool('appearance.enlarge', enlargeText);
  }

  LembreAppearance copyWith({ThemeMode? mode, LembrePalette? palette,
    bool? showMascot, bool? animate, bool? enlargeText}) => LembreAppearance(
      mode: mode ?? this.mode, palette: palette ?? this.palette,
      showMascot: showMascot ?? this.showMascot, animate: animate ?? this.animate,
      enlargeText: enlargeText ?? this.enlargeText,
    );

  ThemeData theme(Brightness brightness) {
    final colors = ColorScheme.fromSeed(seedColor: palette.color, brightness: brightness);
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      scaffoldBackgroundColor: colors.surface,
      appBarTheme: AppBarTheme(backgroundColor: colors.surface,
        foregroundColor: colors.onSurface, centerTitle: false, scrolledUnderElevation: 0),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: colors.surfaceContainerHigh,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18))),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surfaceContainer,
        indicatorColor: colors.secondaryContainer,
        labelTextStyle: const WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
      ),
    );
  }
}
