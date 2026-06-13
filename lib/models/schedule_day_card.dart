// lib/models/schedule_day_card.dart
import 'package:flutter/material.dart';
import 'schedule_model.dart';

/// Reusable per-day editor card for schedule setup.
///
/// Lives in models alongside the schedule types so other screens can reuse it
/// without depending on a specific feature folder.
class DayCard extends StatelessWidget {
  final String day;
  final DayCfg cfg;
  final bool selected;

  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;
  final VoidCallback onPickStart;
  final VoidCallback onPickEnd;
  final ValueChanged<int> onInterval;

  final List<int> preview;
  final String Function(int) fmt;

  const DayCard({
    super.key,
    required this.day,
    required this.cfg,
    required this.selected,
    required this.onTap,
    required this.onToggle,
    required this.onPickStart,
    required this.onPickEnd,
    required this.onInterval,
    required this.preview,
    required this.fmt,
  });

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final muted = th.textTheme.bodySmall?.copyWith(color: th.hintColor);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Card(
        elevation: selected ? 2 : 0,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    day,
                    style: th.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  Switch(value: cfg.open, onChanged: onToggle),
                ],
              ),
              const SizedBox(height: 6),
              if (!cfg.open)
                Text('Closed', style: muted)
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: onPickStart,
                        child: Text('Start: ${fmt(cfg.start)}'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: onPickEnd,
                        child: Text('End: ${fmt(cfg.end)}'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  value: cfg.interval,
                  items: const [
                    DropdownMenuItem(value: 15, child: Text('Every 15 min')),
                    DropdownMenuItem(value: 20, child: Text('Every 20 min')),
                    DropdownMenuItem(value: 25, child: Text('Every 25 min')),
                    DropdownMenuItem(value: 30, child: Text('Every 30 min')),
                    DropdownMenuItem(value: 45, child: Text('Every 45 min')),
                    DropdownMenuItem(value: 50, child: Text('Every 50 min')),
                    DropdownMenuItem(value: 60, child: Text('Every 60 min')),
                  ],
                  onChanged: (v) => onInterval(v ?? cfg.interval),
                  decoration: const InputDecoration(labelText: 'Interval'),
                ),
                const SizedBox(height: 6),
                Text('Preview', style: th.textTheme.labelLarge),
                const SizedBox(height: 6),
                if (preview.isEmpty)
                  Text('No slots in range', style: muted)
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: -6,
                    children: [
                      for (final m in preview.take(10)) Chip(label: Text(fmt(m))),
                      if (preview.length > 10) Chip(label: Text('+${preview.length - 10} more')),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
