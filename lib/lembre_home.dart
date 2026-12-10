import 'package:flutter/material.dart';

const lembreCreatorCredit = 'Criado por TH, Tauane e Hayslan.';

/// A read-only projection. Opening Home never changes a reminder or re-arms it.
class LembreHomeReminder {
  const LembreHomeReminder({
    required this.title,
    required this.when,
    this.done = false,
    this.dailyUntil,
    this.dateOnly = false,
  });

  final String title;
  final DateTime when;
  final bool done;
  final DateTime? dailyUntil;
  final bool dateOnly;
}

class LembreHomeOccurrence {
  const LembreHomeOccurrence(this.reminder, this.when);

  final LembreHomeReminder reminder;
  final DateTime when;
}

class LembreHomeSummary {
  const LembreHomeSummary({
    required this.next,
    required this.today,
    required this.tomorrow,
    required this.weekCount,
    required this.completedCount,
    required this.overdueCount,
  });

  final LembreHomeOccurrence? next;
  final List<LembreHomeOccurrence> today;
  final List<LembreHomeOccurrence> tomorrow;
  int get tomorrowCount => tomorrow.length;
  final int weekCount;
  final int completedCount;
  final int overdueCount;
}

DateTime _day(DateTime d, [int offset = 0]) =>
    DateTime(d.year, d.month, d.day + offset);

DateTime _atTime(DateTime date, DateTime time) => DateTime(
    date.year, date.month, date.day, time.hour, time.minute, time.second,
    time.millisecond, time.microsecond);

/// Local calendar days, not 24 h durations (important around clock changes).
/// A daily series ends at its dailyUntil date, exclusive, like the scheduler.
/// As completion data is per reminder, not per occurrence, overdue only counts
/// individual reminders, and completed counts saved entries marked by the user.
LembreHomeSummary summarizeLembreHome(
    List<LembreHomeReminder> reminders, DateTime reference) {
  final now = reference.toLocal();
  final today = _day(now);
  final tomorrow = _day(now, 1);
  final endOfWeek = _day(now, 7);
  final todaysItems = <LembreHomeOccurrence>[];
  LembreHomeOccurrence? next;
  var completed = 0;
  var overdue = 0;
  final tomorrowItems = <LembreHomeOccurrence>[];
  var week = 0;

  void consider(LembreHomeReminder item, DateTime occurrence) {
    if (occurrence.isBefore(today)) return;
    if (DateUtils.isSameDay(occurrence, today)) {
      todaysItems.add(LembreHomeOccurrence(item, occurrence));
    }
    if (DateUtils.isSameDay(occurrence, tomorrow)) {
      tomorrowItems.add(LembreHomeOccurrence(item, occurrence));
    }
    if (occurrence.isBefore(endOfWeek)) week++;
  }

  void considerNext(LembreHomeReminder item, DateTime candidate) {
    if (!candidate.isBefore(item.dateOnly ? today : now) &&
        (next == null || candidate.isBefore(next!.when))) {
      next = LembreHomeOccurrence(item, candidate);
    }
  }

  for (final item in reminders) {
    if (item.done) {
      completed++;
      continue;
    }
    final start = item.when.toLocal();
    final until = item.dailyUntil?.toLocal();
    if (until == null) {
      final occurrence = item.dateOnly ? _day(start) : start;
      if (occurrence.isBefore(item.dateOnly ? today : now)) overdue++;
      consider(item, occurrence);
      considerNext(item, occurrence);
      continue;
    }

    // Do not expand year-long series or treat a past day's occurrence as a
    // missed task: the app does not yet track each daily item independently.
    for (var offset = 0; offset < 7; offset++) {
      final date = _day(today, offset);
      final occurrence = _atTime(date, start);
      if (!date.isBefore(_day(start)) && occurrence.isBefore(until)) {
        consider(item, occurrence);
      }
    }
    var nextDay = today.isBefore(_day(start)) ? _day(start) : today;
    var candidate = _atTime(nextDay, start);
    if (candidate.isBefore(now)) {
      nextDay = _day(nextDay, 1);
      candidate = _atTime(nextDay, start);
    }
    if (candidate.isBefore(until)) considerNext(item, candidate);
  }
  int byTime(LembreHomeOccurrence a, LembreHomeOccurrence b) =>
      a.when.compareTo(b.when);
  todaysItems.sort(byTime);
  tomorrowItems.sort(byTime);

  return LembreHomeSummary(
    next: next,
    today: List.unmodifiable(todaysItems),
    tomorrow: List.unmodifiable(tomorrowItems),
    weekCount: week,
    completedCount: completed,
    overdueCount: overdue,
  );
}

enum LembreMascotMood { idle, thinking, done }

/// Original vector lightweight mascot. No image decode, looping or timers.
class LembreMascot extends StatefulWidget {
  const LembreMascot({
    super.key,
    this.size = 84,
    this.animated = true,
    this.mood = LembreMascotMood.idle,
  });

  final double size;
  final bool animated;
  final LembreMascotMood mood;

  @override
  State<LembreMascot> createState() => _LembreMascotState();
}

class _LembreMascotState extends State<LembreMascot> {
  bool _waved = false;

  @override
  Widget build(BuildContext context) {
    final motion = widget.animated &&
        !MediaQuery.disableAnimationsOf(context) &&
        !MediaQuery.accessibleNavigationOf(context);
    final mood = _waved && widget.mood == LembreMascotMood.idle
        ? LembreMascotMood.done
        : widget.mood;
    final description = switch (mood) {
      LembreMascotMood.idle => 'Mascote robô LembreAI',
      LembreMascotMood.thinking => 'Mascote processando',
      LembreMascotMood.done => 'Mascote sorrindo',
    };
    final isInteractive = widget.mood == LembreMascotMood.idle;
    final tap = isInteractive ? () => setState(() => _waved = !_waved) : null;
    return Semantics(
      label: description,
      button: isInteractive,
      child: GestureDetector(
        onTap: tap,
        child: AnimatedScale(
          scale: motion && _waved ? 1.06 : 1,
          duration: motion ? const Duration(milliseconds: 180) : Duration.zero,
          curve: Curves.easeOutCubic,
          child: AnimatedSwitcher(
            duration: motion ? const Duration(milliseconds: 160) : Duration.zero,
            child: CustomPaint(
              key: ValueKey(mood),
              size: Size.square(widget.size),
              painter: _MascotPainter(mood),
            ),
          ),
        ),
      ),
    );
  }
}

class _MascotPainter extends CustomPainter {
  const _MascotPainter(this.mood);
  final LembreMascotMood mood;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 96, size.height / 96);
    final fill = Paint()..isAntiAlias = true;
    final line = Paint()
      ..isAntiAlias = true
      ..color = const Color(0xff673ab7)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(const Offset(49, 48), 44,
        fill..color = const Color(0xffe9ddfb));
    canvas.drawOval(const Rect.fromLTWH(25, 77, 49, 7),
        fill..color = const Color(0xffcebcf4));
    canvas.drawLine(const Offset(47, 26), const Offset(41, 15), line);
    canvas.drawCircle(const Offset(40, 13), 4,
        fill..color = const Color(0xff7850d2));
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(17, 40, 13, 22), const Radius.circular(6)),
        fill..color = const Color(0xff8a5ee7));
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(68, 40, 12, 22), const Radius.circular(6)),
        fill..color = const Color(0xff8a5ee7));
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(24, 25, 51, 51), const Radius.circular(16)),
        fill
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xfff9efff), Color(0xffab78fb)],
          ).createShader(const Rect.fromLTWH(24, 25, 51, 51)));
    fill.shader = null;
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(29, 34, 41, 32), const Radius.circular(11)),
        fill..color = const Color(0xff2d1d50));
    for (final x in [41.0, 58.0]) {
      switch (mood) {
        case LembreMascotMood.thinking:
          canvas.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromLTWH(x - 3, 47, 6, 3), const Radius.circular(2)),
              fill..color = const Color(0xffe4cfff));
          break;
        case LembreMascotMood.done:
          canvas.drawArc(
              Rect.fromLTWH(x - 4, 44, 8, 7), 3.14, 3.14, false,
              line
                ..color = const Color(0xffddc7ff)
                ..strokeWidth = 2);
          break;
        case LembreMascotMood.idle:
          canvas.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromLTWH(x - 2, 43, 4, 8), const Radius.circular(3)),
              fill..color = const Color(0xffe4cfff));
          break;
      }
    }
    canvas.drawArc(
        const Rect.fromLTWH(44, 51, 10, 8), 0, 3.14, false,
        line
          ..color = const Color(0xffddc7ff)
          ..strokeWidth = 2);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MascotPainter oldDelegate) =>
      oldDelegate.mood != mood;
}

class LembreHome extends StatelessWidget {
  const LembreHome({
    super.key,
    required this.name,
    required this.reminders,
    required this.onCreate,
    required this.onOpenAgenda,
    this.showMascot = true,
    this.animateMascot = true,
    this.now,
  });

  final String name;
  final List<LembreHomeReminder> reminders;
  final VoidCallback onCreate;
  final VoidCallback onOpenAgenda;
  final bool showMascot;
  final bool animateMascot;
  final DateTime? now;

  static const _weekdays = [
    'segunda-feira', 'terça-feira', 'quarta-feira', 'quinta-feira',
    'sexta-feira', 'sábado', 'domingo',
  ];
  static const _months = [
    'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho',
    'agosto', 'setembro', 'outubro', 'novembro', 'dezembro',
  ];

  String _dateLine(DateTime date) =>
      '${_weekdays[date.weekday - 1]}, ${date.day} de ${_months[date.month - 1]}';

  static String _twoDigits(int n) => n.toString().padLeft(2, '0');

  String _occurrenceLabel(LembreHomeOccurrence value, DateTime reference) {
    final date = value.when;
    final day = DateUtils.isSameDay(date, reference)
        ? 'Hoje'
        : DateUtils.isSameDay(date, _day(reference, 1))
            ? 'Amanhã'
            : '${_twoDigits(date.day)}/${_twoDigits(date.month)}';
    return value.reminder.dateOnly
        ? '$day · Sem horário'
        : '$day · ${_twoDigits(date.hour)}:${_twoDigits(date.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final current = (now ?? DateTime.now()).toLocal();
    final summary = summarizeLembreHome(reminders, current);
    final next = summary.next;
    final firstName = name.trim().split(RegExp(r'\s+')).first;
    final greeting = current.hour < 12
        ? 'Bom dia'
        : current.hour < 18 ? 'Boa tarde' : 'Boa noite';
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(
          key: const ValueKey('lembre-home-scroll'),
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [colors.primaryContainer, Color.alphaBlend(
                    colors.primary.withValues(alpha: 0.08),
                    colors.primaryContainer,
                  )],
                ),
                borderRadius: BorderRadius.circular(24),
              ),
              child: LayoutBuilder(builder: (context, space) {
                final mascot = LembreMascot(size: 80, animated: animateMascot);
                final content = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_dateLine(current), style: text.labelLarge?.copyWith(
                      color: colors.onPrimaryContainer,
                    )),
                    const SizedBox(height: 8),
                    Text(
                      firstName.isEmpty ? '$greeting!' : '$greeting, $firstName!',
                      style: text.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      summary.today.isEmpty
                          ? 'Hoje não há lembretes pendentes.'
                          : summary.today.length == 1
                              ? 'Você tem 1 compromisso pendente hoje.'
                              : 'Você tem ${summary.today.length} compromissos pendentes hoje.',
                      style: text.bodyMedium?.copyWith(
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ],
                );
                return !showMascot
                    ? content
                    : space.maxWidth < 252
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [mascot, const SizedBox(height: 12), content],
                          )
                        : Row(children: [
                            Expanded(child: content),
                            const SizedBox(width: 10),
                            mascot,
                          ]);
              }),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onCreate,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 54),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
              icon: const Icon(Icons.add),
              label: const Text('Criar lembrete'),
            ),
            const SizedBox(height: 22),
            _Heading('Próximo compromisso', style: text.titleLarge),
            const SizedBox(height: 6),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: Icon(
                    next == null ? Icons.event_available_outlined : Icons.event_outlined,
                    color: colors.primary),
                title: Text(next?.reminder.title ?? 'Nenhum próximo compromisso'),
                subtitle: Text(next == null
                    ? 'Toque em Criar lembrete para planejar algo.'
                    : _occurrenceLabel(next, current)),
                onTap: next == null ? null : onOpenAgenda,
              ),
            ),
            const SizedBox(height: 22),
            _Heading('Compromissos de hoje', style: text.titleLarge),
            const SizedBox(height: 6),
            if (summary.today.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Nenhum compromisso pendente para hoje.'),
              )
            else
              for (final item in summary.today.take(3))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.schedule_outlined, color: colors.primary),
                  title: Text(item.reminder.title),
                  subtitle: Text(_occurrenceLabel(item, current)),
                  onTap: onOpenAgenda,
                ),
            const SizedBox(height: 16),
            _Heading('Compromissos de amanhã', style: text.titleLarge),
            const SizedBox(height: 6),
            if (summary.tomorrow.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Nenhum compromisso registrado para amanhã.'),
              )
            else
              for (final item in summary.tomorrow.take(3))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.schedule_outlined, color: colors.primary),
                  title: Text(item.reminder.title),
                  subtitle: Text(_occurrenceLabel(item, current)),
                  onTap: onOpenAgenda,
                ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: onOpenAgenda,
                icon: const Icon(Icons.calendar_month_outlined),
                label: const Text('Abrir agenda'),
              ),
            ),
            const SizedBox(height: 12),
            _Heading('Seu panorama', style: text.titleLarge),
            const SizedBox(height: 4),
            const Text('Resumo dos seus lembretes registrados neste aparelho.'),
            const SizedBox(height: 8),
            _SummaryRow(
              label: 'Amanhã',
              count: summary.tomorrowCount,
              icon: Icons.calendar_today_outlined,
            ),
            _SummaryRow(
              label: 'Próximos 7 dias',
              count: summary.weekCount,
              icon: Icons.date_range_outlined,
            ),
            _SummaryRow(
              label: 'Concluídos',
              count: summary.completedCount,
              icon: Icons.task_alt_outlined,
            ),
            _SummaryRow(
              label: 'Atrasados',
              count: summary.overdueCount,
              icon: Icons.history_outlined,
            ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {this.style});
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Text(text, style: style?.copyWith(fontWeight: FontWeight.w700)),
      );
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.count, required this.icon});

  final String label;
  final int count;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Semantics(
        label: '$label: $count',
        child: ExcludeSemantics(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(children: [
                Icon(icon, size: 20, color: colors.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(child: Text(label)),
                const SizedBox(width: 12),
                Text('$count', style: Theme.of(context).textTheme.titleMedium),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
