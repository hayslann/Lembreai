import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lembreai/lembre_agenda.dart';

void main() {
  test('série de um ano projeta somente o período e respeita o fim exclusivo', () {
    final item = AgendaEntry(
      id: 2,
      title: 'Remédio',
      when: DateTime(2027, 3, 1, 22, 15),
      done: false,
      dailyUntil: DateTime(2028, 3, 1),
    );
    final feb = projectAgenda([item], anchor: DateTime(2028, 2, 16),
        period: AgendaPeriod.month);
    expect(feb.length, 29);
    expect(feb.first.when, DateTime(2028, 2, 1, 22, 15));
    expect(feb.last.when, DateTime(2028, 2, 29, 22, 15));
    final week = projectAgenda([item], anchor: DateTime(2028, 2, 29),
        period: AgendaPeriod.week);
    expect(week.map((r) => r.when.day), [28, 29]);
    expect(projectAgenda([item], anchor: DateTime(2028, 3, 1),
        period: AgendaPeriod.day), isEmpty);
  });

  test('filtra estado, categoria e busca acentuada sem alterar os registros', () {
    final day = DateTime(2028, 2, 12);
    final source = [
      AgendaEntry(id: 1, title: 'Reunião', when: day, done: true, category: 'Trabalho'),
      AgendaEntry(id: 2, title: 'Consulta', when: day, done: false,
        location: 'São Paulo', category: 'Saúde'),
    ];
    final rows = projectAgenda(source, anchor: day, period: AgendaPeriod.day,
      query: 'sao paulo', category: 'SAUDE', status: AgendaStatus.pending);
    expect(rows.single.entry.id, 2);
    expect(projectAgenda(source, anchor: day, period: AgendaPeriod.day,
      query: 'reuniao', status: AgendaStatus.completed).single.entry.id, 1);
    expect(projectAgenda(source, anchor: day, period: AgendaPeriod.day,
      query: 'REUNIA\u0303O', status: AgendaStatus.completed).single.entry.id, 1);
    expect(source.length, 2);
    expect(source.first.done, isTrue);
  });

  test('uma série concluída é exibida como registro, sem duplicar dias', () {
    final start = DateTime(2028, 2, 3, 9);
    final done = AgendaEntry(id: 1, title: 'Série antiga', when: start,
      done: true, dailyUntil: DateTime(2028, 3, 1));
    final projections = projectAgenda([done], anchor: start,
        period: AgendaPeriod.month, status: AgendaStatus.completed);
    expect(projections.map((r) => r.when), [start]);
  });

  testWidgets('pesquisa, filtros e ações operam somente com os lembretes reais', (t) async {
    t.view.physicalSize = const Size(320, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final start = DateTime(2028, 2, 1, 10);
    final actions = <String>[];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LembreAgenda(
          initialDate: start,
          entries: [AgendaEntry(id: 9, title: 'Dentista', when: start,
            done: false, category: 'Saúde')],
          onCreate: () => actions.add('criar'),
          onEdit: (id) => actions.add('editar $id'),
          onDelete: (id) => actions.add('excluir $id'),
          onToggleDone: (id, done) => actions.add('concluir $id $done'),
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Dentista'), findsOneWidget);
    await t.tap(find.byType(Checkbox));
    await t.pumpAndSettle();
    expect(actions, contains('concluir 9 true'));
    await t.tap(find.byTooltip('Opções do lembrete'));
    await t.pumpAndSettle();
    await t.tap(find.text('Editar lembrete'));
    await t.pumpAndSettle();
    expect(actions, contains('editar 9'));
    await t.tap(find.byTooltip('Opções do lembrete'));
    await t.pumpAndSettle();
    await t.tap(find.text('Excluir lembrete'));
    await t.pumpAndSettle();
    expect(actions, contains('excluir 9'));
    await t.enterText(find.byKey(const ValueKey('agenda-search')), 'viagem');
    await t.pumpAndSettle();
    expect(find.text('Dentista'), findsNothing);
    expect(find.text('Nenhum lembrete corresponde a esses filtros.'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('agenda-search')), 'dentista');
    await t.tap(find.byTooltip('Filtrar por situação'));
    await t.pumpAndSettle();
    await t.tap(find.text('Concluídos').last);
    await t.pumpAndSettle();
    expect(find.text('Dentista'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('cancelar a confirmação preserva toda a série', (t) async {
    final start = DateTime(2028, 2, 1, 10);
    final completions = <(int, bool)>[];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LembreAgenda(
          initialDate: start,
          entries: [AgendaEntry(id: 8, title: 'Tomar água', when: start,
            done: false, dailyUntil: DateTime(2028, 3, 1))],
          onCreate: () {},
          onEdit: (_) {},
          onDelete: (_) {},
          onToggleDone: (id, done) => completions.add((id, done)),
        ),
      ),
    ));
    await t.tap(find.byType(Checkbox));
    await t.pumpAndSettle();
    expect(find.text('Concluir a série diária?'), findsOneWidget);
    await t.tap(find.text('Voltar'));
    await t.pumpAndSettle();
    expect(completions, isEmpty);
    await t.tap(find.byType(Checkbox));
    await t.pumpAndSettle();
    await t.tap(find.text('Concluir série'));
    await t.pumpAndSettle();
    expect(completions, [(8, true)]);
  });

  testWidgets('navegação mensal e semanal não estoura em tela estreita', (t) async {
    t.view.physicalSize = const Size(320, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: const MediaQueryData(size: Size(320, 720),
            textScaler: TextScaler.linear(1.5)),
          child: LembreAgenda(
            initialDate: DateTime(2028, 2, 1),
            entries: const [],
            onCreate: () {}, onEdit: (_) {}, onDelete: (_) {},
            onToggleDone: (reminderId, completed) {},
          ),
        ),
      ),
    ));
    await t.tap(find.text('Mês'));
    await t.pumpAndSettle();
    expect(find.text('Fevereiro de 2028'), findsOneWidget);
    expect(find.byTooltip('29 de fevereiro de 2028'), findsOneWidget);
    await t.tap(find.byTooltip('29 de fevereiro de 2028'));
    await t.pumpAndSettle();
    expect(find.text('Terça-feira, 29 de fevereiro de 2028'), findsOneWidget);
    await t.tap(find.text('Semana'));
    await t.pumpAndSettle();
    expect(find.text('Semana de 28/02 a 05/03/2028'), findsOneWidget);
    await t.tap(find.byTooltip('Próximo período'));
    await t.pumpAndSettle();
    expect(find.text('Semana de 06/03 a 12/03/2028'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
