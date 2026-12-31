import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/core/shortcuts/page_keys.dart';
import 'package:desk_agent/features/common/chat_settings_dialog.dart';
import 'package:pa_core/features/chat_settings/domain/chat_settings_repository.dart';

import 'package:desk_agent/config/desk_config.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/login_item/login_item.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';

/// Connection settings: the personal-agent API base URL and the bearer token.
/// The URL lives in preferences, the token in the OS keychain.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  /// The route's name, so ⌘, does not open Settings twice (A24).
  static const routeName = 'settings';

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final TextEditingController _url;
  late final TextEditingController _token;
  bool _obscureToken = true;

  /// The fields keep the cursor when the window turns narrow.
  final _connection = GlobalKey();

  @override
  void initState() {
    super.initState();
    final config = ref.read(deskConfigProvider);
    _url = TextEditingController(text: config.apiBaseUrl ?? '');
    _token = TextEditingController(text: config.apiToken ?? '');
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  /// A save under way: a second ⌘↩ waits for it, so the page is popped
  /// once, never the page under it too.
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    _saving = true;
    final notifier = ref.read(deskConfigProvider.notifier);
    try {
      await notifier.updateApiBaseUrl(_url.text);
      await notifier.updateApiToken(_token.text);
    } finally {
      _saving = false;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Zapisano')));
    Navigator.of(context).maybePop();
  }

  // ⌘↩ saves, as "Zapisz" does (A29).
  @override
  Widget build(BuildContext context) =>
      SubmitScope(onSubmit: _save, child: _page(context));

  Widget _page(BuildContext context) {
    final config = ref.watch(deskConfigProvider);
    final login = ref.watch(loginItemProvider).supported;
    final atLogin = ref.watch(loginItemControllerProvider);
    return Scaffold(
      appBar: AppBar(centerTitle: false, title: const Text('Ustawienia')),
      body: SignalColumns(
        leftFlex: 1,
        rightFlex: 1,
        top: [
          SignalTiles(
            tiles: [
              // What is saved here; whether the server answers, its views say.
              SignalTile(
                icon: config.isConfigured
                    ? Icons.cloud_done_outlined
                    : Icons.cloud_off_outlined,
                label: 'Połączenie',
                value: config.isConfigured ? 'ustawione' : 'brak adresu',
                tone: config.isConfigured
                    ? SignalTone.moved
                    : SignalTone.waiting,
              ),
              SignalTile(
                icon: Icons.notifications_outlined,
                label: 'Dźwięk przypomnień',
                value: config.remindersEnabled ? 'włączony' : 'wyłączony',
              ),
              SignalTile(
                icon: Icons.login,
                label: 'Start z systemem',
                value: login && atLogin ? 'tak' : 'nie',
              ),
            ],
          ),
        ],
        left: [_connectionCard(), const _StartSection()],
        right: const [_RemindersSection(), _ChatsSection()],
      ),
    );
  }

  Widget _connectionCard() => SectionCard(
    key: _connection,
    icon: Icons.link,
    title: 'Połączenie z personal-agent',
    children: [
      const SizedBox(height: 12),
      TextField(
        controller: _url,
        decoration: const InputDecoration(
          labelText: 'Adres API',
          hintText: 'http://host:8898/api/v1',
          border: OutlineInputBorder(),
        ),
        keyboardType: TextInputType.url,
        autocorrect: false,
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _token,
        obscureText: _obscureToken,
        decoration: InputDecoration(
          labelText: 'Token',
          helperText: 'Przechowywany w pęku kluczy systemu.',
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(
            icon: Icon(
              _obscureToken
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
            onPressed: () => setState(() => _obscureToken = !_obscureToken),
          ),
        ),
        autocorrect: false,
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: _save,
        icon: const Icon(Icons.check, size: 18),
        label: const Text('Zapisz'),
      ),
    ],
  );
}

/// A6: toggle the agenda reminders and set how long before a timed event or
/// commitment they sound. Applies at once (the reconciler re-runs on change).
class _RemindersSection extends ConsumerWidget {
  const _RemindersSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(deskConfigProvider);
    final notifier = ref.read(deskConfigProvider.notifier);
    final enabled = config.remindersEnabled;
    final minutes = config.reminderLeadMinutes;

    return SectionCard(
      icon: Icons.notifications_outlined,
      title: 'Przypomnienia',
      children: [
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Dźwięk przed zdarzeniem z godziną'),
          subtitle: const Text(
              'Spotkania i zobowiązania z godziną z dzisiejszej agendy.'),
          value: enabled,
          onChanged: notifier.updateRemindersEnabled,
        ),
        const SizedBox(height: 8),
        Opacity(
          opacity: enabled ? 1 : 0.4,
          child: Row(
            children: [
              const Expanded(child: Text('Wyprzedzenie')),
              IconButton(
                icon: const Icon(Icons.remove),
                onPressed: enabled && minutes > DeskConfig.minReminderLeadMinutes
                    ? () => notifier.updateReminderLeadMinutes(minutes - 1)
                    : null,
              ),
              SizedBox(
                width: 64,
                child: Text(
                  minutes == 0 ? 'w punkt' : '$minutes min',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add),
                onPressed: enabled && minutes < DeskConfig.maxReminderLeadMinutes
                    ? () => notifier.updateReminderLeadMinutes(minutes + 1)
                    : null,
              ),
            ],
          ),
        ),
        Text(
          'Na ile minut przed startem zadzwonić. 0 = w momencie startu.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// The tools and the owner's instructions of the chats Dzień and Jedzenie
/// (personal-agent's ADR-CHAT-159); a matter's chat is set on its page.
class _ChatsSection extends StatelessWidget {
  const _ChatsSection();

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      icon: Icons.forum_outlined,
      title: 'Rozmowy',
      children: [
        const SizedBox(height: 8),
        for (final (key, chat, title, subtitle) in const [
          ('day', DayChat(), 'Dzień', 'Rozmowa o całym dniu, w Rozmowach i z telefonu.'),
          ('diet', DietChat(), 'Jedzenie', 'Rozmowa w Jedzeniu: posiłki, menu, cel.'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: SignalRow(
              key: Key('settings-chat-$key'),
              title: title,
              kind: key == 'day' ? 'errand' : 'ongoing',
              icon: key == 'day'
                  ? Icons.today_outlined
                  : Icons.restaurant_outlined,
              subtitle: Text(subtitle),
              trailing: const Icon(Icons.tune, size: 20),
              onTap: () => showChatSettings(
                context,
                chat: chat,
                title: 'Rozmowa: $title',
              ),
            ),
          ),
        Text(
          'Narzędzia i instrukcje rozmowy o sprawie ustawiasz na stronie sprawy.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// A8: start desk-agent at login, into the menu bar (no window).
class _StartSection extends ConsumerWidget {
  const _StartSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supported = ref.watch(loginItemProvider).supported;
    final on = ref.watch(loginItemControllerProvider);
    return SectionCard(
      icon: Icons.login,
      title: 'Start',
      children: [
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Uruchamiaj przy logowaniu'),
          subtitle: const Text('desk-agent startuje w pasku menu, bez okna.'),
          value: supported && on,
          onChanged: supported
              ? ref.read(loginItemControllerProvider.notifier).setEnabled
              : null,
        ),
      ],
    );
  }
}
