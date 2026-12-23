import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/core/shortcuts/page_keys.dart';
import 'package:pa_core/features/places/domain/place.dart';

import 'package:desk_agent/features/places/place_editor.dart';

/// The side panel's form of a new or a saved place: every field the web has
/// (name, position, radius, tags, store types), Zapisz / Anuluj, and for a
/// saved place "Przesuń" (the next map click moves it) and Usuń.
class PlaceForm extends ConsumerStatefulWidget {
  const PlaceForm({super.key, required this.storeTypes});

  final List<PlaceStoreType> storeTypes;

  @override
  ConsumerState<PlaceForm> createState() => _PlaceFormState();
}

class _PlaceFormState extends ConsumerState<PlaceForm> {
  final _name = TextEditingController();
  final _lat = TextEditingController();
  final _lon = TextEditingController();
  final _radius = TextEditingController();
  final _tags = TextEditingController();
  String? _shownId;
  int _shownRevision = -1;

  @override
  void dispose() {
    for (final c in [_name, _lat, _lon, _radius, _tags]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Fills the fields when another place opens or the map moved this one.
  void _sync(PlaceDraft d) {
    if (d.id == _shownId && d.revision == _shownRevision) return;
    final samePlace = d.id == _shownId;
    _shownId = d.id;
    _shownRevision = d.revision;
    _lat.text = d.latText;
    _lon.text = d.lonText;
    if (samePlace) return;
    _name.text = d.name;
    _radius.text = d.radiusText;
    _tags.text = d.tagsText;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(placeEditorProvider);
    final d = state.draft;
    if (d == null) return const SizedBox.shrink();
    _sync(d);
    final editor = ref.read(placeEditorProvider.notifier);
    final theme = Theme.of(context);

    return SubmitScope(
      // ⌘↩ saves, as "Zapisz" does (A29).
      onSubmit: state.saving ? null : editor.save,
      child: ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      children: [
        Text(d.isNew ? 'Nowe miejsce' : 'Zmień miejsce',
            style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          d.isNew
              ? 'Kliknięcie mapy przesuwa punkt.'
              : 'Pozycję zmienisz polami albo przyciskiem „Przesuń”.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.outline),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('place-name'),
          controller: _name,
          autofocus: d.isNew,
          maxLength: 120,
          decoration: const InputDecoration(labelText: 'Nazwa'),
          onChanged: (v) => editor.update((x) => x.copyWith(name: v)),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('place-lat'),
                controller: _lat,
                decoration: const InputDecoration(labelText: 'Szerokość'),
                onChanged: (v) => editor.update((x) => x.copyWith(latText: v)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                key: const Key('place-lon'),
                controller: _lon,
                decoration: const InputDecoration(labelText: 'Długość'),
                onChanged: (v) => editor.update((x) => x.copyWith(lonText: v)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 160,
            child: TextField(
              key: const Key('place-radius'),
              controller: _radius,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Promień',
                suffixText: 'm',
              ),
              onChanged: (v) =>
                  editor.update((x) => x.copyWith(radiusText: v)),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('place-tags'),
          controller: _tags,
          decoration: const InputDecoration(
            labelText: 'Tagi, po przecinku',
            hintText: 'np. sklep, centrum handlowe',
          ),
          onChanged: (v) => editor.update((x) => x.copyWith(tagsText: v)),
        ),
        if (widget.storeTypes.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Rodzaje sklepu', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final t in widget.storeTypes)
                FilterChip(
                  key: Key('place-type-${t.id}'),
                  label: Text(t.label),
                  selected: d.storeTypes.contains(t.id),
                  onSelected: (on) => editor.update((x) => x.copyWith(
                        storeTypes: on
                            ? {...x.storeTypes, t.id}
                            : ({...x.storeTypes}..remove(t.id)),
                      )),
                ),
            ],
          ),
        ],
        if (state.error != null) ...[
          const SizedBox(height: 12),
          Text(
            state.error!,
            key: const Key('place-problem'),
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ],
        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              key: const Key('place-save'),
              onPressed: state.saving ? null : editor.save,
              child: const Text('Zapisz'),
            ),
            OutlinedButton(
              key: const Key('place-cancel'),
              onPressed: state.saving ? null : editor.cancel,
              child: const Text('Anuluj'),
            ),
            if (!d.isNew) ...[
              OutlinedButton.icon(
                key: const Key('place-move'),
                onPressed: state.saving
                    ? null
                    : () => editor.armMove(!state.moveArmed),
                icon: Icon(state.moveArmed ? Icons.close : Icons.open_with),
                label: Text(state.moveArmed
                    ? 'Kliknij mapę… (anuluj)'
                    : 'Przesuń'),
              ),
              TextButton(
                key: const Key('place-delete'),
                style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.error),
                onPressed: state.saving ? null : () => _confirmDelete(d),
                child: const Text('Usuń'),
              ),
            ],
          ],
        ),
      ],
    ));
  }

  Future<void> _confirmDelete(PlaceDraft d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Usunąć „${d.original?.name ?? d.name}”?'),
        content: const Text('Miejsce zniknie z personal-agent.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            key: const Key('place-delete-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Usuń'),
          ),
        ],
      ),
    );
    if (ok == true) await ref.read(placeEditorProvider.notifier).delete();
  }
}
