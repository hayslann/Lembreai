import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lembreai/lembre_chat_widgets.dart';

Widget _screen(Widget body, {Brightness brightness = Brightness.light, double scale = 1,
    bool disableAnimations = false}) {
  return MaterialApp(
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple, brightness: brightness),
      useMaterial3: true,
    ),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(scale),
        disableAnimations: disableAnimations,
      ),
      child: child!,
    ),
    home: Scaffold(body: ListView(
      padding: const EdgeInsets.all(12),
      children: [body],
    )),
  );
}

void main() {
  testWidgets('um lembrete salvo não presume que o aviso foi agendado', (tester) async {
    await tester.pumpWidget(_screen(const LembreReminderCard(
      title: 'Beber água',
      dateLabel: 'Hoje às 12h04',
      alertLabel: 'No horário',
    )));
    expect(find.text('Agendamento não verificado'), findsOneWidget);
    expect(find.text('Aviso agendado'), findsNothing);
    expect(find.text('Hoje às 12h04'), findsOneWidget);
    expect(find.text('Aviso: No horário'), findsOneWidget);
    expect(find.text('Editar'), findsNothing);
  });

  testWidgets('diferencia alerta agendado aproximado de não agendado', (tester) async {
    for (final (status, label) in [
      (LembreReminderStatus.scheduledExact, 'Aviso agendado'),
      (LembreReminderStatus.scheduledApproximate, 'Aviso agendado · horário aproximado'),
      (LembreReminderStatus.notScheduled, 'Aviso não agendado'),
    ]) {
      await tester.pumpWidget(_screen(LembreReminderCard(
        title: 'Consulta',
        dateLabel: 'Quinta-feira às 15h',
        alertLabel: 'No horário',
        status: status,
      )));
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('série diária usa um resumo expansível e ações fazem só o callback',
      (tester) async {
    const summary = 'Todos os dias às 09:00 até 20/12/2026';
    final actions = <String>[];
    await tester.pumpWidget(_screen(LembreReminderCard(
      title: 'Agenda da semana',
      dateLabel: 'Hoje às 09h',
      alertLabel: summary,
      recurrenceDetails: summary,
      onEdit: () => actions.add('edit'),
      onDelete: () => actions.add('delete'),
      onAgenda: () => actions.add('agenda'),
    )));
    expect(find.text(summary), findsNothing);
    await tester.tap(find.text('Ver recorrência'));
    await tester.pumpAndSettle();
    expect(find.text(summary), findsOneWidget);
    expect(actions, isEmpty);

    await tester.tap(find.text('Editar'));
    await tester.tap(find.text('Excluir'));
    await tester.tap(find.text('Ver na agenda'));
    expect(actions, ['edit', 'delete', 'agenda']);
  });

  testWidgets('sugestões preenchem texto e respeitam estado desabilitado', (tester) async {
    final values = <String>[];
    await tester.pumpWidget(_screen(LembreChatSuggestions(onSelected: values.add)));
    await tester.tap(find.widgetWithText(ActionChip, 'Beber água'));
    expect(values, ['Me lembra daqui a 1 minuto de beber água']);

    await tester.pumpWidget(_screen(LembreChatSuggestions(
      onSelected: values.add,
      enabled: false,
    )));
    final chip = tester.widget<ActionChip>(find.widgetWithText(ActionChip, 'Beber água'));
    expect(chip.onPressed, isNull);
    expect(values, hasLength(1));
  });

  testWidgets('chat e cartão não estouram em tela pequena e letra maior', (tester) async {
    tester.view.physicalSize = const Size(280, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final brightness in Brightness.values) {
      await tester.pumpWidget(_screen(Column(children: [
        const LembreChatBubble(
          text: 'Quero lembrar de um compromisso importante amanhã de manhã.',
          isUser: true,
        ),
        LembreReminderCard(
          title: 'Consulta importante agendada para amanhã',
          dateLabel: 'Amanhã às 12h04',
          alertLabel: '30 minutos antes e no horário',
          status: LembreReminderStatus.scheduledApproximate,
          onEdit: () {},
          onDelete: () {},
          onAgenda: () {},
        ),
      ]), brightness: brightness, scale: 1.6));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(SelectableText), findsOneWidget);
    }
  });

  testWidgets('sinal de processamento respeita movimento reduzido', (tester) async {
    await tester.pumpWidget(_screen(const LembreChatThinking(), disableAnimations: true));
    await tester.pumpAndSettle();
    expect(find.text('Entendendo seu pedido…'), findsOneWidget);
    expect(find.descendant(of: find.byType(LembreChatThinking),
      matching: find.byType(TweenAnimationBuilder<double>)), findsNothing);
  });
}
