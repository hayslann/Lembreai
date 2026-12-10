import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:lembreai/main.dart' show Reminder;
void main() {
  final date = DateTime(2027, 3, 8, 9, 15);
  Map<String, dynamic> persisted(Reminder r) =>
    jsonDecode(jsonEncode(r.toJson())) as Map<String, dynamic>;
  test('categoria personalizada e restante do lembrete sobrevivem ao armazenamento', () {
    final r = Reminder(7, 'Consulta', date, category: 'Saúde da família',
      location: 'Diadema', done: true, advanceMinutes: 30, dailyUntil: DateTime(2027, 4, 1));
    final loaded = Reminder.fromJson(persisted(r));
    expect(loaded.category, 'Saúde da família');
    expect(loaded.toJson(), r.toJson());
  });
  test('lembrete legado sem categoria ainda abre', () {
    final old = <String, dynamic>{
      'id': 8, 'title': 'Revisar', 'when': date.toIso8601String(), 'previousDay': true,
    };
    final loaded = Reminder.fromJson(old);
    expect(loaded.category, isNull);
    expect(loaded.when, date);
    expect(loaded.previousDay, isTrue);
    expect(persisted(loaded).containsKey('category'), isFalse);
    expect(Reminder.fromJson({...old, 'category': 42}).category, isNull);
  });
}
