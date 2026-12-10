import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'proactive_notifications.dart';

class ProactiveSettings extends StatefulWidget {
  const ProactiveSettings({super.key});

  @override
  State<ProactiveSettings> createState() => _ProactiveSettingsState();
}

class _ProactiveSettingsState extends State<ProactiveSettings> {
  var preferences = const ProactivePreferences();
  var loading = true;
  var saving = false;
  String? status;
  static const labels = {
    ProactiveMode.off: 'Desativadas',
    ProactiveMode.daily: 'Uma vez por dia',
    ProactiveMode.twice: 'Até duas vezes por dia',
    ProactiveMode.sixHours: 'A cada 6 horas (até duas por dia)',
    ProactiveMode.custom: 'Frequência personalizada',
  };

  @override
  void initState() {
    super.initState();
    read();
  }

  Future<void> read() async {
    try {
      final result = await ProactiveNotifications.load();
      if (mounted) setState(() => preferences = result);
    } on MissingPluginException {
      if (mounted) setState(() => status = 'Sugestões indisponíveis neste aparelho.');
    } on PlatformException {
      if (mounted) setState(() => status = 'Não consegui ler as sugestões agora.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> save() async {
    if (saving || loading) return;
    final value = preferences;
    setState(() { saving = true; status = null; });
    String? result;
    try {
      if (value.enabled) {
        final android = FlutterLocalNotificationsPlugin().resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        // Ask only on explicit save with suggestions enabled. No exact alarm permission.
        final allowed = await android?.requestNotificationsPermission();
        if (allowed == false) {
          result = 'As sugestões não foram ativadas: o Android não liberou notificações.';
          return;
        }
      }
      if (!await ProactiveNotifications.configure(value)) {
        result = 'Não consegui salvar. Confira o horário de descanso e as permissões.';
      } else {
        result = value.enabled ? 'Sugestões salvas.' : 'Sugestões desativadas.';
      }
    } on MissingPluginException {
      result = 'Sugestões indisponíveis neste aparelho.';
    } on PlatformException {
      result = 'Não consegui salvar as sugestões agora.';
    } finally {
      if (mounted) setState(() { saving = false; status = result; });
    }
  }

  String hour(int minute) {
    final hours = (minute ~/ 60).toString().padLeft(2, '0');
    final minutes = (minute % 60).toString().padLeft(2, '0');
    return '$hours:$minutes';
  }

  Widget hourField(String label, List<int> options, int selected, ValueChanged<int> onChange) =>
      DropdownButtonFormField<int>(
        value: selected,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: options.map((v) => DropdownMenuItem(value: v, child: Text(hour(v)))).toList(),
        onChanged: saving ? null : (v) { if (v != null) onChange(v); },
      );

  @override
  Widget build(BuildContext context) {
    final value = preferences;
    final starts = [for (var m = 540; m <= 1140; m += 30) if (m + 60 <= value.end) m];
    final ends = [for (var m = 600; m <= 1200; m += 30) if (m >= value.start + 60) m];
    if (!starts.contains(value.start)) starts.add(value.start);
    if (!ends.contains(value.end)) ends.add(value.end);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Sugestões para lembrar', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            const Text('Avisos silenciosos e opcionais. Seus alarmes e lembretes continuam como estão.'),
            const SizedBox(height: 14),
            if (loading) const LinearProgressIndicator() else ...[
              DropdownButtonFormField<ProactiveMode>(
                value: value.mode,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Frequência'),
                items: labels.entries.map((item) => DropdownMenuItem(
                  value: item.key,
                  child: Text(item.value, overflow: TextOverflow.ellipsis),
                )).toList(),
                onChanged: saving ? null : (mode) {
                  if (mode != null) setState(() => preferences = value.copyWith(mode: mode));
                },
              ),
              if (value.enabled) ...[
                const SizedBox(height: 10),
                const Text('Fora deste intervalo, o LembreAI não envia sugestões.'),
                const SizedBox(height: 8),
                hourField('Permitir a partir de', starts, value.start,
                  (start) => setState(() => preferences = value.copyWith(start: start))),
                const SizedBox(height: 8),
                hourField('Silenciar a partir de', ends, value.end,
                  (end) => setState(() => preferences = value.copyWith(end: end))),
                if (value.mode == ProactiveMode.custom) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    value: value.interval,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Intervalo mínimo'),
                    items: [for (var n = 6; n <= 12; n++)
                      DropdownMenuItem(value: n, child: Text('$n horas'))],
                    onChanged: saving ? null : (interval) {
                      if (interval != null) {
                        setState(() => preferences = value.copyWith(interval: interval));
                      }
                    },
                  ),
                ],
              ],
              const SizedBox(height: 12),
              OutlinedButton(onPressed: saving ? null : save,
                child: Text(saving ? 'Salvando…' : 'Salvar sugestões')),
            ],
            if (status != null) Text(status!, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
