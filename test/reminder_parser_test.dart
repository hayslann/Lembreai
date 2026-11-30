import 'package:flutter_test/flutter_test.dart';
import 'package:lembreai/reminder_parser.dart';

void main() {
  test('frase sem título e 24 como horário salva série à meia-noite', () {
    final now = DateTime(2026,11,29,22);
    for (final hour in ['24','às 24h','24:00']) {
      final series = parseDailySeries('me lembrar todo os dias $hour durante 1 ano',now)!;
      expect(series.first,DateTime(2026,11,30));
      expect(series.until,DateTime(2027,11,30));
      expect(series.title,'Lembrete diário');
    }
    expect(parseDailySeries('todo os dias 24:30 durante 1 ano',now),isNull);
    expect(parseDailySeries('todo os dias por 24 dias',now),isNull);
  });
  final now = DateTime(2026, 11, 17, 12);
  test('uma série diária dura um ano civil', () {
    final s = parseDailySeries('tomar anticoncepcional todos os dias às 10 horas da noite durante um ano', now)!;
    expect(s.title, 'tomar anticoncepcional');
    expect(s.first, DateTime(2026,11,17,22));
    expect(s.until, DateTime(2027,11,17));
    expect(parseDailySeries('caminhar todo dia às 8h por 2 dias',now)!.first, DateTime(2026,11,18,8));
  });
  test('prova amanhã sem exigir horário', () {
    final e=parseDateOnlyEvent('prova da escola amanhã, dia 30',DateTime(2026,11,29,22))!;
    expect(e.when,DateTime(2026,11,30));
    expect(e.title,'prova da escola');
  });
  test('1 - amanhã 14:30', () {
    final r = parseReminder('Me lembra amanhã às 14:30 de pagar boleto', now)!;
    expect(r.when, DateTime(2026,11,18,14,30));
    expect(r.title.toLowerCase(), contains('pagar boleto'));
  });
  test('2 - hoje 18h', () {
    expect(parseReminder('Hoje 18h comprar pão', now)!.when, DateTime(2026,11,17,18));
  });
  test('3 - data sem ano', () {
    expect(parseReminder('25/12 às 09:00 consulta', now)!.when, DateTime(2026,12,25,9));
  });
  test('4 - hora inválida', () {
    expect(parseReminder('amanhã às 29:30 pagar', now), isNull);
  });
  test('5 - mensagem sem data explícita', () {
    expect(parseReminder('me lembra de pagar amanhã', now), isNull);
  });
  test('usa o instante da mensagem nos pedidos relativos', () {
    final start = DateTime(2026, 11, 23, 23, 59, 42);
    for (final entry in {
      'me lembra de tomar água daqui um segundo': 1,
      'me lembra de tomar água daqui a um minuto': 60,
      'me avisa em meia hora de tomar água': 1800,
      'me lembre de tomar água em 2 horas': 7200,
    }.entries) {
      final reminder = parseRelativeRequest(entry.key, start)!;
      expect(reminder.when, start.add(Duration(seconds: entry.value)));
      expect(reminder.title, 'tomar água');
    }
    expect(parseRelativeRequest('cancela o alarme em dois minutos', start), isNull);
    expect(parseRelativeRequest('me lembra em dois dias e em três dias', start), isNull);
  });
}
