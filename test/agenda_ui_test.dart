import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lembreai/legal_text.dart';
import 'package:lembreai/main.dart';
import 'lembre_agenda_test.dart' as calendar;
import 'lembre_appearance_test.dart' as appearance;
import 'lembre_chat_widgets_test.dart' as chat;
import 'lembre_home_test.dart' as home;
import 'proactive_notifications_test.dart' as proactive;
import 'alarm_instant_test.dart' as utc;
import 'reminder_storage_test.dart' as reminders;

void main() {
  // O workflow Android existente inclui esta suíte. Os grupos exercitam as
  // novas telas mesmo sem alterar gatilhos nem permissões de publicação.
  group('Agenda inteligente', calendar.main);
  group('Aparência', appearance.main);
  group('Chat e cartões', chat.main);
  group('Início e mascote', home.main);
  group('Avisos opcionais', proactive.main);
  group('Horário absoluto do alarme', utc.main);
  group('Dados da agenda', reminders.main);
  testWidgets('agenda e exclusão pelo chat em tela estreita', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final when = DateTime(now.year, now.month, now.day, 18);
    SharedPreferences.setMockInitialValues({
      'name':'Pessoa com um nome muito comprido',
      'terms_accepted_version':termsVersion,
      'reminders':jsonEncode([{'id':7,'title':'Dentista','when':when.toIso8601String()}]),
    });
    await tester.pumpWidget(const MaterialApp(home:MainScreen()));
    await tester.pumpAndSettle();
    expect(find.text('LembreAI'),findsOneWidget);
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Opções do lembrete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir lembrete'));
    await tester.pumpAndSettle();
    expect(find.text('Excluir lembrete?'),findsOneWidget);
    await tester.tap(find.text('Voltar'));
    await tester.pumpAndSettle();
    expect(find.text('Dentista'),findsOneWidget);
    await tester.tap(find.text('Chat IA'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last,'apagar dentista');
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pumpAndSettle();
    expect(find.text('Excluir lembrete?'),findsOneWidget);
    await tester.tap(find.text('Voltar'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
}
