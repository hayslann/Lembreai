import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lembreai/lembre_home.dart';

void main() {
  final now = DateTime(2026, 12, 7, 11, 15);

  test('counts saved items, not fake history and not completed future items', () {
    final summary = summarizeLembreHome([
      LembreHomeReminder(title: 'Ligação', when: DateTime(2026, 12, 7, 10)),
      LembreHomeReminder(title: 'Prazo', when: DateTime(2026, 12, 6),
          dateOnly: true),
      LembreHomeReminder(title: 'Consulta', when: DateTime(2026, 12, 7, 16)),
      LembreHomeReminder(title: 'Entrega', when: DateTime(2026, 12, 8, 10)),
      LembreHomeReminder(title: 'Receber', when: DateTime(2026, 12, 13, 12)),
      LembreHomeReminder(title: 'Corte', when: DateTime(2026, 12, 14, 15)),
      LembreHomeReminder(title: 'Feito', when: DateTime(2026, 12, 7, 12),
          done: true),
    ], now);

    expect(summary.next?.reminder.title, 'Consulta');
    expect(summary.today.map((entry) => entry.reminder.title), ['Ligação', 'Consulta']);
    expect(summary.weekCount, 4);
    expect(summary.overdueCount, 2);
    expect(summary.completedCount, 1);
    expect(summary.tomorrowCount, 1);
  });

  test('an all-day reminder is not overdue until local midnight', () {
    final date = LembreHomeReminder(title: 'Prova', when: DateTime(2026, 12, 7),
      dateOnly: true);
    expect(summarizeLembreHome([date], now).overdueCount, 0);
    expect(summarizeLembreHome([date], now).next?.reminder, date);
    final nextDay = summarizeLembreHome([date], DateTime(2026, 12, 8));
    expect(nextDay.next, isNull);
    expect(nextDay.overdueCount, 1);
  });

  test('daily occurrence rolls over, respecting exclusive last day', () {
    final reminder = LembreHomeReminder(
      title: 'Água',
      when: DateTime(2026, 12, 1, 8),
      dailyUntil: DateTime(2026, 12, 9),
    );
    final beforeEnd = summarizeLembreHome([reminder], now);
    expect(beforeEnd.next?.when, DateTime(2026, 12, 8, 8));
    expect(beforeEnd.today.single.when, DateTime(2026, 12, 7, 8));
    expect(beforeEnd.tomorrowCount, 1);
    expect(beforeEnd.weekCount, 2);
    expect(beforeEnd.overdueCount, 0);
    final lastDay = summarizeLembreHome([reminder], DateTime(2026, 12, 8, 15));
    expect(lastDay.next, isNull);
    expect(lastDay.tomorrowCount, 0);
    expect(lastDay.overdueCount, 0);
  });

  test('long series is bounded but a future series remains next', () {
    final long = LembreHomeReminder(title: 'Água',
        when: DateTime(2026, 12, 7, 18), dailyUntil: DateTime(2027, 12, 8));
    final startsLater = LembreHomeReminder(title: 'Alongamento',
        when: DateTime(2027, 1, 1, 8), dailyUntil: DateTime(2027, 2, 2));
    expect(summarizeLembreHome([long], now).weekCount, 7);
    expect(summarizeLembreHome([startsLater], now).weekCount, 0);
    expect(summarizeLembreHome([startsLater], now).next?.when,
        DateTime(2027, 1, 1, 8));
  });

  testWidgets('empty home at small width with larger text and no mascot',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var created = 0;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(colorSchemeSeed: Colors.deepPurple),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: Scaffold(body: LembreHome(
        name: ' Hayslan Dias ',
        reminders: const [],
        now: now,
        onCreate: () => created++,
        onOpenAgenda: () {},
        showMascot: false,
      )),
    ));
    expect(find.text('Bom dia, Hayslan!'), findsOneWidget);
    expect(find.text('segunda-feira, 7 de dezembro'), findsOneWidget);
    expect(find.byType(LembreMascot), findsNothing);
    await tester.tap(find.text('Criar lembrete'));
    expect(created, 1);
    await tester.scrollUntilVisible(find.text('Próximos 7 dias'), 200);
    expect(find.text('Próximos 7 dias'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('real next item opens agenda and mascot respects reduced motion',
      (tester) async {
    var open = 0;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(colorSchemeSeed: Colors.deepPurple, brightness: Brightness.dark),
      home: Scaffold(body: LembreHome(
        name: '',
        reminders: [
          LembreHomeReminder(title: 'Retirada do pedido', when: DateTime(2026, 12, 7, 13)),
        ],
        now: now,
        onCreate: () {},
        onOpenAgenda: () => open++,
        animateMascot: false,
      )),
    ));
    expect(find.text('Bom dia!'), findsOneWidget);
    expect(find.text('Você tem 1 compromisso pendente hoje.'), findsOneWidget);
    expect(find.byType(LembreMascot), findsOneWidget);
    expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).duration,
        Duration.zero);
    await tester.tap(find.text('Retirada do pedido').first);
    expect(open, 1);
    expect(tester.takeException(), isNull);
  });
}
