import 'package:flutter/material.dart';

/// The title row at the top of a section, with an optional refresh button.
/// Every section that reads from personal-agent shares it (A3 D6).
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.onRefresh,
    this.busy = false,
    this.actions = const [],
    this.line = '',
  });

  final String title;

  /// Beside the title, quieter (Dziś's day).
  final String line;
  final VoidCallback? onRefresh;
  final bool busy;

  /// The section's own buttons, before refresh (A9: Agenda's calendars).
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 16, 16),
      child: Row(
        children: [
          Text(title, style: Theme.of(context).textTheme.headlineSmall),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Text(
                line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          ...actions,
          if (onRefresh != null)
            IconButton(
              tooltip: 'Odśwież (⌘R)',
              onPressed: busy ? null : onRefresh,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
    );
  }
}

/// Shown when a section's fetch fails, with a retry.
class SectionError extends StatelessWidget {
  const SectionError({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_off, size: 40, color: theme.colorScheme.error),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(message, textAlign: TextAlign.center),
          ),
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: onRetry,
            child: const Text('Spróbuj ponownie'),
          ),
        ],
      ),
    );
  }
}

/// Shown in a section before personal-agent is configured.
class NotConnected extends StatelessWidget {
  const NotConnected({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.settings_ethernet,
            size: 48,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            'Najpierw połącz z personal-agent',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Podaj adres serwera w Ustawieniach.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
          if (onOpenSettings != null) ...[
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onOpenSettings,
              child: const Text('Ustawienia'),
            ),
          ],
        ],
      ),
    );
  }
}

/// A row that a click opens (Z3 D2). Not the [ListTile]'s own onTap: that
/// one takes the focus, so Tab on the row would stop at the row itself
/// before its buttons; from the keyboard Enter opens the row.
class RowTap extends StatelessWidget {
  const RowTap({super.key, required this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      InkWell(onTap: onTap, canRequestFocus: false, child: child);
}

/// A card that groups a section's rows under an icon and a title, with an
/// optional one-line summary. Shared by the sections (A3 D6).
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.icon,
    required this.title,
    this.line = '',
    this.count,
    this.trailing,
    this.children = const [],
    this.onOpen,
    this.ink,
    this.fill,
  });

  final IconData icon;
  final String title;
  final String line;

  /// Beside the title, quieter.
  final int? count;

  /// At the end of the title's line (a button).
  final Widget? trailing;
  final List<Widget> children;

  /// What a click on the card opens (Z3 D2); null for a card that only
  /// groups its rows.
  final VoidCallback? onOpen;

  /// The colours of a card that is a signal (Z13): its title and its ground.
  final Color? ink;
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: fill,
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: onOpen == null ? null : Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        // The keys reach the card as a row of the list, not by Tab.
        canRequestFocus: false,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 20, color: ink ?? theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: ink,
                            ),
                          ),
                        ),
                        if (count != null) ...[
                          const SizedBox(width: 8),
                          Text('$count', style: theme.textTheme.bodySmall),
                        ],
                      ],
                    ),
                  ),
                  ?trailing,
                  if (onOpen != null) ...[
                    Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: theme.colorScheme.outline,
                    ),
                  ],
                ],
              ),
              if (line.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 28),
                  child: Text(line, style: theme.textTheme.bodyMedium),
                ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}
