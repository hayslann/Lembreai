import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lembreai/proactive_notifications.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final channel = ProactiveNotifications.channel;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('a falta de preferências não autoriza sugestões', () {
    final defaults = ProactivePreferences.fromNative(null);
    expect(defaults.enabled, isFalse);
    expect(defaults.start, 540);
    expect(defaults.end, 1200);
  });

  test('preferências inválidas falham sem ativar as sugestões', () {
    expect(ProactivePreferences.fromNative({
      'mode': 'custom', 'start': 1230, 'end': 1200, 'interval': 2,
    }).mode, ProactiveMode.off);
    expect(ProactivePreferences.fromNative({
      'mode': 'unknown', 'start': 540, 'end': 1200, 'interval': 6,
    }).mode, ProactiveMode.off);
  });

  test('rejeita uma janela de menos de uma hora antes da ponte nativa', () async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      fail('não consultar o serviço nativo com parâmetros inválidos');
    });
    expect(await ProactiveNotifications.configure(const ProactivePreferences(
      mode: ProactiveMode.twice, start: 570, end: 600,
    )), isFalse);
  });

  test('opção personalizada mantém o intervalo e a faixa horária', () async {
    const config = ProactivePreferences(
      mode: ProactiveMode.custom, start: 600, end: 1140, interval: 7,
    );
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'load') return config.toNative();
      if (call.method == 'configure') {
        expect(call.arguments, config.toNative());
        return true;
      }
      fail('método inesperado: ${call.method}');
    });
    expect((await ProactiveNotifications.load()).toNative(), config.toNative());
    expect(await ProactiveNotifications.configure(config), isTrue);
    expect(calls, ['load', 'configure']);
  });

  test('o Android pode recusar a programação de sugestões', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => false);
    expect(await ProactiveNotifications.configure(const ProactivePreferences(
      mode: ProactiveMode.daily,
    )), isFalse);
  });

  test('toque e atividade são opcionais se a ponte nativa falhar', () async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'indisponivel');
    });
    expect(await ProactiveNotifications.takeOpenRequest(), isFalse);
    await ProactiveNotifications.markActivity();
  });

  test('consome o sinal de abrir o Chat encaminhado pelo Android', () async {
    var sent = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'takeOpenRequest');
      if (sent) return false;
      sent = true;
      return true;
    });
    expect(await ProactiveNotifications.takeOpenRequest(), isTrue);
    expect(await ProactiveNotifications.takeOpenRequest(), isFalse);
  });
}
