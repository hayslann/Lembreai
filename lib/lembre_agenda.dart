import 'package:flutter/material.dart';

/// A read-only adapter for the app's existing reminder record. Occurrences
/// emitted by the agenda are visual only; the callbacks use the record's ID.
@immutable
class AgendaEntry {
  const AgendaEntry({
    required this.id,
    required this.title,
    required this.when,
    required this.done,
    this.dailyUntil,
    this.location = '',
    this.alertLabel = '',
    this.dateOnly = false,
    this.category,
  });

  final int id;
  final String title;
  final DateTime when;
  final bool done;
  /// Exclusive date/time, matching the existing daily alarm engine.
  final DateTime? dailyUntil;
  final String location;
  final String alertLabel;
  final bool dateOnly;
  final String? category;
}

@immutable
class AgendaOccurrence {
  const AgendaOccurrence(this.entry, this.when);
  final AgendaEntry entry;
  final DateTime when;
}

enum AgendaPeriod { day, week, month }
enum AgendaStatus { all, pending, completed }

const _months = [
  'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho',
  'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro',
];
const _weekdays = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
const _fullWeekdays = [
  'Segunda-feira', 'Terça-feira', 'Quarta-feira', 'Quinta-feira',
  'Sexta-feira', 'Sábado', 'Domingo',
];

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime _plusDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);
DateTime _weekStart(DateTime date) => _plusDays(date, 1 - date.weekday);
String _shortDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
String _clock(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
String _nameOfCategory(AgendaEntry item) =>
    (item.category ?? '').trim().isEmpty ? 'Sem categoria' : item.category!.trim();
String _searchKey(String value) {
  var normalized = value.trim().toLowerCase();
  const replacements = {
    '[àáâãä]': 'a', '[èéêë]': 'e', '[ìíîï]': 'i',
    '[òóôõö]': 'o', '[ùúûü]': 'u', '[ç]': 'c',
    '[\\u0300-\\u036f]': '',
  };
  for (final entry in replacements.entries) {
    normalized = normalized.replaceAll(RegExp(entry.key), entry.value);
  }
  return normalized;
}

/// Bounded by the visible period (a day, seven days, or one calendar month).
/// Uses local calendar dates rather than +24h, so recurring times do not drift
/// where the local time zone observes summer-time changes.
List<AgendaOccurrence> projectAgenda(
  Iterable<AgendaEntry> entries, {
  required DateTime anchor,
  required AgendaPeriod period,
  String query = '',
  String? category,
  AgendaStatus status = AgendaStatus.all,
}) {
  final DateTime first;
  final DateTime end;
  switch (period) {
    case AgendaPeriod.day:
      first = _day(anchor);
      end = _plusDays(first, 1);
    case AgendaPeriod.week:
      first = _weekStart(anchor);
      end = _plusDays(first, 7);
    case AgendaPeriod.month:
      first = DateTime(anchor.year, anchor.month);
      end = DateTime(anchor.year, anchor.month + 1);
  }
  final search = _searchKey(query);
  final rows = <AgendaOccurrence>[];
  final selectedCategory = category == null ? null : _searchKey(category);
  for (final entry in entries) {
    if (status == AgendaStatus.pending && entry.done ||
        status == AgendaStatus.completed && !entry.done) {
      continue;
    }
    final itemCategory = _nameOfCategory(entry);
    if (selectedCategory != null && _searchKey(itemCategory) != selectedCategory) {
      continue;
    }
    if (search.isNotEmpty &&
        !_searchKey('${entry.title} ${entry.location} $itemCategory').contains(search)) {
      continue;
    }
    final start = entry.when.toLocal();
    final until = entry.dailyUntil?.toLocal();
    if (until == null || entry.done) {
      if (!start.isBefore(first) && start.isBefore(end)) {
        rows.add(AgendaOccurrence(entry, start));
      }
      continue;
    }
    var date = _day(start.isAfter(first) ? start : first);
    while (date.isBefore(end) && date.isBefore(until)) {
      final candidate = DateTime(
        date.year, date.month, date.day, start.hour, start.minute,
        start.second, start.millisecond, start.microsecond,
      );
      if (!candidate.isBefore(start) && candidate.isBefore(until)) {
        rows.add(AgendaOccurrence(entry, candidate));
      }
      date = _plusDays(date, 1);
    }
  }
  rows.sort((a, b) {
    final cmp = a.when.compareTo(b.when);
    return cmp != 0 ? cmp : a.entry.id.compareTo(b.entry.id);
  });
  return rows;
}

/// A calendar that uses the app's real reminder records as its only data source.
class LembreAgenda extends StatefulWidget {
  const LembreAgenda({
    super.key,
    required this.entries,
    this.initialDate,
    required this.onEdit,
    required this.onDelete,
    required this.onToggleDone,
    required this.onCreate,
    this.onTestAlert,
  });

  final List<AgendaEntry> entries;
  final DateTime? initialDate;
  final ValueChanged<int> onEdit;
  final ValueChanged<int> onDelete;
  final void Function(int id, bool done) onToggleDone;
  final VoidCallback onCreate;
  final VoidCallback? onTestAlert;

  @override
  State<LembreAgenda> createState() => _LembreAgendaState();
}

class _LembreAgendaState extends State<LembreAgenda> {
  late DateTime _selected;
  AgendaPeriod _period = AgendaPeriod.day;
  AgendaStatus _status = AgendaStatus.all;
  String _query = '';
  String? _category;

  @override
  void initState() {
    super.initState();
    _selected = _day(widget.initialDate?.toLocal() ?? DateTime.now());
  }

  @override
  void didUpdateWidget(LembreAgenda oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDate != null &&
        widget.initialDate != oldWidget.initialDate) {
      _selected = _day(widget.initialDate!.toLocal());
      _period = AgendaPeriod.day;
    }
  }

  void _move(int delta) {
    setState(() {
      switch (_period) {
        case AgendaPeriod.day:
          _selected = _plusDays(_selected, delta);
        case AgendaPeriod.week:
          _selected = _plusDays(_selected, 7 * delta);
        case AgendaPeriod.month:
          _selected = DateTime(_selected.year, _selected.month + delta);
      }
    });
  }

  String _periodTitle() {
    switch (_period) {
      case AgendaPeriod.day:
        return '${_fullWeekdays[_selected.weekday - 1]}, '
            '${_selected.day} de ${_months[_selected.month - 1]} de ${_selected.year}';
      case AgendaPeriod.week:
        final start = _weekStart(_selected);
        final end = _plusDays(start, 6);
        return 'Semana de ${_shortDate(start)} a ${_shortDate(end)}/${end.year}';
      case AgendaPeriod.month:
        final month = _months[_selected.month - 1];
        return '${month[0].toUpperCase()}${month.substring(1)} de ${_selected.year}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final availableCategories = <String, String>{
      for (final entry in widget.entries) _searchKey(_nameOfCategory(entry)): _nameOfCategory(entry),
    }.values.toList()..sort((a, b) => _searchKey(a).compareTo(_searchKey(b)));
    final selectedCategory = availableCategories.contains(_category) ? _category : null;
    final entries = projectAgenda(
      widget.entries,
      anchor: _selected,
      period: _period,
      query: _query,
      status: _status,
      category: selectedCategory,
    );
    final daysWithEntries = entries.map((e) => _day(e.when)).toSet();
    final selected = _selected;
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text('Meus lembretes', style: theme.textTheme.headlineSmall),
                    Wrap(
                      spacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton(onPressed: () => setState(() {
                          _selected = _day(DateTime.now());
                        }), child: const Text('Hoje')),
                        IconButton(
                          tooltip: 'Criar lembrete',
                          onPressed: widget.onCreate,
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                        if (widget.onTestAlert != null)
                          IconButton(
                            tooltip: 'Testar alerta na tela',
                            onPressed: widget.onTestAlert,
                            icon: const Icon(Icons.volume_up_outlined),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 0,
                  children: [
                    for (final option in [
                      (AgendaPeriod.day, 'Dia'),
                      (AgendaPeriod.week, 'Semana'),
                      (AgendaPeriod.month, 'Mês'),
                    ])
                      ChoiceChip(
                        label: Text(option.$2),
                        selected: _period == option.$1,
                        onSelected: (checked) {
                          if (checked) setState(() => _period = option.$1);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(children: [
                  IconButton(
                    onPressed: () => _move(-1),
                    tooltip: 'Período anterior',
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(child: Text(
                    _periodTitle(),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  )),
                  IconButton(
                    onPressed: () => _move(1),
                    tooltip: 'Próximo período',
                    icon: const Icon(Icons.chevron_right),
                  ),
                ]),
                if (_period == AgendaPeriod.month || _period == AgendaPeriod.week)
                  _DayGrid(
                    monthMode: _period == AgendaPeriod.month,
                    selected: selected,
                    daysWithEntries: daysWithEntries,
                    onSelect: (day) => setState(() {
                      _selected = day;
                      _period = AgendaPeriod.day;
                    }),
                  ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('agenda-search'),
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    labelText: 'Buscar neste período',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (text) => setState(() => _query = text),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    PopupMenuButton<AgendaStatus>(
                      initialValue: _status,
                      tooltip: 'Filtrar por situação',
                      onSelected: (s) => setState(() => _status = s),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: AgendaStatus.all, child: Text('Todos')),
                        PopupMenuItem(value: AgendaStatus.pending, child: Text('Pendentes')),
                        PopupMenuItem(value: AgendaStatus.completed, child: Text('Concluídos')),
                      ],
                      child: _FilterLabel(switch (_status) {
                        AgendaStatus.all => 'Todos',
                        AgendaStatus.pending => 'Pendentes',
                        AgendaStatus.completed => 'Concluídos',
                      }),
                    ),
                    if (availableCategories.length > 1 ||
                        availableCategories.any((c) => c != 'Sem categoria'))
                      PopupMenuButton<String>(
                        initialValue: selectedCategory ?? '',
                        tooltip: 'Filtrar por categoria',
                        onSelected: (c) => setState(() => _category = c.isEmpty ? null : c),
                        itemBuilder: (_) => [
                          const PopupMenuItem(value: '', child: Text('Todas as categorias')),
                          for (final c in availableCategories)
                            PopupMenuItem(value: c, child: Text(c)),
                        ],
                        child: _FilterLabel(selectedCategory ?? 'Categorias'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (entries.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            sliver: SliverToBoxAdapter(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Nada por aqui', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 6),
                    Text(_query.trim().isNotEmpty || _status != AgendaStatus.all ||
                        selectedCategory != null
                        ? 'Nenhum lembrete corresponde a esses filtros.'
                        : 'Não há lembretes neste período.'),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: widget.onCreate,
                      icon: const Icon(Icons.add),
                      label: const Text('Criar um lembrete'),
                    ),
                  ]),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate((context, index) {
                final slot = entries[index];
                final item = slot.entry;
                return _AgendaCard(
                  key: ValueKey((item.id, slot.when)),
                  slot: slot,
                  showDate: _period != AgendaPeriod.day,
                  onEdit: () => widget.onEdit(item.id),
                  onDelete: () => widget.onDelete(item.id),
                  onToggleDone: () => widget.onToggleDone(item.id, !item.done),
                );
              }, childCount: entries.length),
            ),
          ),
      ],
    );
  }
}

class _FilterLabel extends StatelessWidget {
  const _FilterLabel(this.label);
  final String label;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
          const Icon(Icons.arrow_drop_down, size: 18),
        ]),
      ),
    );
  }
}

class _DayGrid extends StatelessWidget {
  const _DayGrid({
    required this.monthMode,
    required this.selected,
    required this.daysWithEntries,
    required this.onSelect,
  });

  final bool monthMode;
  final DateTime selected;
  final Set<DateTime> daysWithEntries;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final start = monthMode
        ? _weekStart(DateTime(selected.year, selected.month))
        : _weekStart(selected);
    final count = monthMode
        ? ((DateTime(selected.year, selected.month + 1, 0).day +
            DateTime(selected.year, selected.month).weekday - 1 + 6) ~/ 7) * 7
        : 7;
    return Card(
      color: colors.surfaceContainerLow,
      elevation: 0,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: LayoutBuilder(builder: (context, sizes) {
          final width = sizes.maxWidth / 7 - .05;
          return Wrap(
            children: [
              for (final day in _weekdays)
                SizedBox(
                  width: width,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      day,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ),
              for (int i = 0; i < count; i++)
                _CalendarDay(
                  width: width,
                  date: _plusDays(start, i),
                  selected: selected,
                  inactiveMonth: monthMode,
                  hasEntry: daysWithEntries.contains(_plusDays(start, i)),
                  onSelect: onSelect,
                ),
            ],
          );
        }),
      ),
    );
  }
}

class _CalendarDay extends StatelessWidget {
  const _CalendarDay({
    required this.width,
    required this.date,
    required this.selected,
    required this.inactiveMonth,
    required this.hasEntry,
    required this.onSelect,
  });
  final double width;
  final DateTime date;
  final DateTime selected;
  final bool inactiveMonth;
  final bool hasEntry;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isSelected = DateUtils.isSameDay(date, selected);
    final outOfMonth = inactiveMonth && date.month != selected.month;
    final today = DateUtils.isSameDay(date, DateTime.now());
    return SizedBox(
      width: width,
      child: Semantics(
        selected: isSelected,
        child: Tooltip(
          message: '${date.day} de ${_months[date.month - 1]} de ${date.year}'
              '${hasEntry ? ' · Com lembretes' : ''}',
          child: TextButton(
            onPressed: () => onSelect(date),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 5),
              minimumSize: const Size(0, 42),
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: isSelected
                  ? colors.onPrimaryContainer
                  : outOfMonth ? colors.onSurfaceVariant : colors.onSurface,
              backgroundColor: isSelected ? colors.primaryContainer : null,
              side: today && !isSelected ? BorderSide(color: colors.primary) : null,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              FittedBox(child: Text('${date.day}', style: TextStyle(
                fontWeight: today || isSelected ? FontWeight.w800 : FontWeight.w500,
              ))),
              const SizedBox(height: 2),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: hasEntry ? colors.primary : Colors.transparent,
                  shape: BoxShape.circle,
                ),
                child: const SizedBox(width: 5, height: 5),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _AgendaCard extends StatelessWidget {
  const _AgendaCard({
    super.key,
    required this.slot,
    required this.showDate,
    required this.onEdit,
    required this.onDelete,
    required this.onToggleDone,
  });
  final AgendaOccurrence slot;
  final bool showDate;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onToggleDone;

  (IconData, Color) _categoryIcon(AgendaEntry item, ColorScheme colors) {
    final category = _searchKey(_nameOfCategory(item));
    return switch (category) {
      'trabalho' => (Icons.work_outline, colors.secondary),
      'familia' => (Icons.favorite_border, colors.tertiary),
      'saude' => (Icons.medication_outlined, colors.primary),
      'financeiro' => (Icons.account_balance_wallet_outlined, colors.secondary),
      'estudos' => (Icons.school_outlined, colors.primary),
      'aniversarios' => (Icons.cake_outlined, colors.tertiary),
      'pessoal' => (Icons.home_outlined, colors.secondary),
      'compras' => (Icons.shopping_basket_outlined, colors.tertiary),
      _ => (Icons.bookmark_border, colors.onSurfaceVariant),
    };
  }

  Future<void> _toggleDone(BuildContext context) async {
    final entry = slot.entry;
    if (entry.dailyUntil == null || entry.done) {
      onToggleDone();
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Concluir a série diária?'),
        content: const Text('Isso cancela os avisos futuros de toda a série.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Concluir série'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) onToggleDone();
  }

  @override
  Widget build(BuildContext context) {
    final item = slot.entry;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (icon, accent) = _categoryIcon(item, colors);
    final series = item.dailyUntil != null;
    final datePrefix = showDate ? '${_shortDate(slot.when)} · ' : '';
    final details = [
      '$datePrefix${item.dateOnly ? 'Dia inteiro' : _clock(slot.when)}',
      if (series) 'Série diária',
      if (_nameOfCategory(item) != 'Sem categoria') _nameOfCategory(item),
    ].join(' · ');
    return Card(
      color: colors.surfaceContainerLow,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 9, right: 10),
              child: Icon(icon, color: accent, size: 20),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, style: theme.textTheme.titleMedium),
                    Text(details, style: theme.textTheme.bodySmall),
                    if (item.location.trim().isNotEmpty) Text(item.location),
                    if (item.alertLabel.trim().isNotEmpty)
                      Text(item.alertLabel, style: theme.textTheme.bodySmall),
                    if (item.done)
                      Text('Concluído', style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.primary,
                      )),
                  ],
                ),
              ),
            ),
            Checkbox(
              value: item.done,
              semanticLabel: item.done
                  ? (series ? 'Reativar série diária' : 'Reabrir lembrete')
                  : (series ? 'Concluir série diária' : 'Concluir lembrete'),
              onChanged: (_) => _toggleDone(context),
            ),
            PopupMenuButton<int>(
              tooltip: 'Opções do lembrete',
              onSelected: (action) {
                if (action == 0) onEdit();
                if (action == 1) onDelete();
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 0, child: Text(series ? 'Editar série' : 'Editar lembrete')),
                PopupMenuItem(value: 1, child: Text(series ? 'Excluir série' : 'Excluir lembrete')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
