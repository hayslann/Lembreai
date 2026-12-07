import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lembreai/lembre_appearance.dart';

void main() {
  test('preserva chaves anteriores e guarda escolhas de acessibilidade', () async {
    SharedPreferences.setMockInitialValues({
      'name': 'Pessoa QA',
      'reminders': '[]',
    });
    final prefs = await SharedPreferences.getInstance();
    expect(LembreAppearance.read(prefs).mode, ThemeMode.system);
    await const LembreAppearance(
      mode: ThemeMode.light, palette: LembrePalette.indigo, showMascot: false,
      animate: false, enlargeText: true,
    ).save(prefs);
    final choice = LembreAppearance.read(prefs);
    expect(choice.mode, ThemeMode.light);
    expect(choice.palette, LembrePalette.indigo);
    expect(choice.showMascot, false);
    expect(choice.animate, false);
    expect(choice.enlargeText, true);
    expect(prefs.getString('name'), 'Pessoa QA');
    expect(prefs.getString('reminders'), '[]');
  });

  test('mantém alto contraste para texto padrão nos dois temas', () {
    for (final mode in Brightness.values) {
      for (final palette in LembrePalette.values) {
        final c = LembreAppearance(palette: palette).theme(mode).colorScheme;
        final a = c.onSurface.computeLuminance();
        final b = c.surface.computeLuminance();
        expect((a>b ? a+.05 : b+.05) / (a>b ? b+.05 : a+.05), greaterThan(4.5));
      }
    }
  });
}
