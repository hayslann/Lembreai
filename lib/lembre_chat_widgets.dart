import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Local display of a message. The stored text and conversation history stay
/// unchanged, and remain selectable even when a message spans several lines.
class LembreChatBubble extends StatelessWidget {
  const LembreChatBubble({
    super.key,
    required this.text,
    required this.isUser,
  });

  final String text;
  final bool isUser;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : 560.0;
        final maxWidth = math.min(560.0, available * .92);
        return Align(
          alignment: isUser ? AlignmentDirectional.centerEnd
              : AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 5),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: isUser ? colors.primaryContainer : colors.surfaceContainerHigh,
                borderRadius: BorderRadiusDirectional.only(
                  topStart: const Radius.circular(20),
                  topEnd: const Radius.circular(20),
                  bottomStart: Radius.circular(isUser ? 20 : 6),
                  bottomEnd: Radius.circular(isUser ? 6 : 20),
                ),
              ),
              child: Semantics(
                container: true,
                label: isUser ? 'Você' : 'LembreAI',
                child: SelectableText(
                  text,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    height: 1.35,
                    color: isUser ? colors.onPrimaryContainer : colors.onSurface,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class LembreChatSuggestion {
  const LembreChatSuggestion(this.label, this.prompt, this.icon);

  final String label;
  final String prompt;
  final IconData icon;
}

/// A suggestion fills the text composer; it never sends a message or
/// schedules anything by itself.
class LembreChatSuggestions extends StatelessWidget {
  const LembreChatSuggestions({
    super.key,
    required this.onSelected,
    this.enabled = true,
    this.suggestions = _defaults,
  });

  static const _defaults = [
    LembreChatSuggestion('Beber água', 'Me lembra daqui a 1 minuto de beber água',
        Icons.water_drop_outlined),
    LembreChatSuggestion('Ver agenda', 'O que tenho agendado?', Icons.event_note),
    LembreChatSuggestion('Fazer compras', 'Me lembra amanhã às 18h de fazer compras',
        Icons.shopping_bag_outlined),
  ];

  final ValueChanged<String> onSelected;
  final bool enabled;
  final List<LembreChatSuggestion> suggestions;

  @override
  Widget build(BuildContext context) {
    if (suggestions.isEmpty) return const SizedBox.shrink();

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          for (final suggestion in suggestions)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ActionChip(
                avatar: Icon(suggestion.icon, size: 16),
                label: Text(suggestion.label),
                tooltip: 'Preencher: ${suggestion.prompt}',
                onPressed: enabled ? () => onSelected(suggestion.prompt) : null,
              ),
            ),
        ],
      ),
    );
  }
}

/// A bounded motion cue while an answer is being prepared. It respects
/// Android accessibility preferences and never animates indefinitely.
class LembreChatThinking extends StatelessWidget {
  const LembreChatThinking({super.key, this.animated = true});

  final bool animated;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final icon = Icon(Icons.auto_awesome_outlined,
        size: 18, color: Theme.of(context).colorScheme.primary);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Semantics(
        liveRegion: true,
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (animated && !reduceMotion)
              TweenAnimationBuilder<double>(
                duration: const Duration(milliseconds: 350),
                tween: Tween(begin: .72, end: 1),
                builder: (context, value, child) =>
                    Transform.scale(scale: value, child: child),
                child: ExcludeSemantics(child: icon),
              )
            else
              ExcludeSemantics(child: icon),
            Text('Entendendo seu pedido…', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// Only a confirmed result from the Android scheduler should use one of the
/// scheduled states. Saving a local reminder alone is not confirmation.
enum LembreReminderStatus {
  scheduledExact,
  scheduledApproximate,
  notScheduled,
  unknown,
}

/// A compact review of a real reminder. No callback implies no button.
class LembreReminderCard extends StatelessWidget {
  const LembreReminderCard({
    super.key,
    required this.title,
    required this.dateLabel,
    required this.alertLabel,
    this.status = LembreReminderStatus.unknown,
    this.recurrenceDetails,
    this.onEdit,
    this.onDelete,
    this.onAgenda,
  });

  final String title;
  final String dateLabel;
  final String alertLabel;
  final LembreReminderStatus status;
  final String? recurrenceDetails;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onAgenda;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (icon, label, statusColor) = switch (status) {
      LembreReminderStatus.scheduledExact =>
        (Icons.notifications_active_outlined, 'Aviso agendado', colors.primary),
      LembreReminderStatus.scheduledApproximate =>
        (Icons.schedule, 'Aviso agendado · horário aproximado', colors.primary),
      LembreReminderStatus.notScheduled =>
        (Icons.notifications_off_outlined, 'Aviso não agendado', colors.error),
      LembreReminderStatus.unknown =>
        (Icons.info_outline, 'Agendamento não verificado', colors.onSurfaceVariant),
    };
    final recurrence = recurrenceDetails?.trim();
    final hasRecurrence = recurrence != null && recurrence.isNotEmpty;
    final hasActions = onEdit != null || onDelete != null || onAgenda != null;

    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Card.outlined(
          margin: const EdgeInsets.symmetric(vertical: 6),
          color: colors.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(child: Icon(icon, color: statusColor, size: 18)),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(label, style: theme.textTheme.labelMedium?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w700,
                      )),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(title, style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                )),
                const SizedBox(height: 4),
                if (dateLabel.isNotEmpty)
                  Text(dateLabel, style: theme.textTheme.bodyMedium),
                if (alertLabel.isNotEmpty && (!hasRecurrence || alertLabel.trim() != recurrence))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Aviso: $alertLabel',
                        style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
                  ),
                if (recurrence != null && recurrence.isNotEmpty)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    expandedAlignment: AlignmentDirectional.centerStart.resolve(Directionality.of(context)),
                    title: const Text('Ver recorrência'),
                    children: [Text(recurrence)],
                  ),
                if (hasActions) ...[
                  const Divider(height: 18),
                  Wrap(
                    spacing: 3,
                    runSpacing: 2,
                    children: [
                      if (onAgenda != null)
                        TextButton.icon(icon: const Icon(Icons.calendar_today_outlined, size: 17),
                          onPressed: onAgenda, label: const Text('Ver na agenda')),
                      if (onEdit != null)
                        TextButton.icon(icon: const Icon(Icons.edit_outlined, size: 17),
                          onPressed: onEdit, label: const Text('Editar')),
                      if (onDelete != null)
                        TextButton.icon(icon: const Icon(Icons.delete_outline, size: 17),
                          onPressed: onDelete, label: const Text('Excluir')),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
