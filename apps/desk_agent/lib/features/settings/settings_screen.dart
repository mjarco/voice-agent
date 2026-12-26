import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/core/shortcuts/page_keys.dart';
import 'package:desk_agent/features/common/chat_settings_dialog.dart';
import 'package:pa_core/features/chat_settings/domain/chat_settings_repository.dart';

import 'package:desk_agent/config/desk_config.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/login_item/login_item.dart';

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
    return Scaffold(
      appBar: AppBar(title: const Text('Ustawienia')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text('Połączenie z personal-agent',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 16),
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
              const SizedBox(height: 16),
              TextField(
                controller: _token,
                obscureText: _obscureToken,
                decoration: InputDecoration(
                  labelText: 'Token',
                  helperText: 'Przechowywany w pęku kluczy systemu.',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(_obscureToken
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined),
                    onPressed: () =>
                        setState(() => _obscureToken = !_obscureToken),
                  ),
                ),
                autocorrect: false,
              ),
              const SizedBox(height: 24),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(onPressed: _save, child: const Text('Zapisz')),
              ),
              const Divider(height: 48),
              const _RemindersSection(),
              const Divider(height: 48),
              const _ChatsSection(),
              const Divider(height: 48),
              const _StartSection(),
            ],
          ),
        ),
      ),
    );
  }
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Przypomnienia',
            style: Theme.of(context).textTheme.titleMedium),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Rozmowy', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final (key, chat, title, subtitle) in const [
          ('day', DayChat(), 'Dzień', 'Rozmowa o całym dniu, w Rozmowach i z telefonu.'),
          ('diet', DietChat(), 'Jedzenie', 'Rozmowa w Jedzeniu: posiłki, menu, cel.'),
        ])
          ListTile(
            key: Key('settings-chat-$key'),
            contentPadding: EdgeInsets.zero,
            title: Text(title),
            subtitle: Text(subtitle),
            trailing: const Icon(Icons.tune),
            onTap: () => showChatSettings(context, chat: chat, title: 'Rozmowa: $title'),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Start', style: Theme.of(context).textTheme.titleMedium),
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
