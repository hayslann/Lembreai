import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lembreai/legal_text.dart';
import 'package:lembreai/main.dart';

void main() {
  testWidgets('agenda e exclusão pelo chat em tela estreita', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'name':'Pessoa com um nome muito comprido',
      'terms_accepted_version':termsVersion,
      'reminders':jsonEncode([{'id':7,'title':'Dentista','when':'2028-02-02T10:00:00'}]),
    });
    await tester.pumpWidget(const MaterialApp(home:MainScreen()));
    await tester.pumpAndSettle();
    expect(find.text('LembreAI'),findsOneWidget);
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Excluir lembrete'));
    await tester.pumpAndSettle();
    expect(find.text('Excluir lembrete?'),findsOneWidget);
    await tester.tap(find.text('Voltar'));
    await tester.pumpAndSettle();
    expect(find.text('Dentista'),findsOneWidget);
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'apagar dentista');
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pumpAndSettle();
    expect(find.text('Excluir lembrete?'),findsOneWidget);
    await tester.tap(find.text('Voltar'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
}
