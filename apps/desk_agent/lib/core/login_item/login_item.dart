import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The environment variable the login entry sets, so a start at login is told
/// apart from the owner opening the app: then the window stays hidden and only
/// the menu-bar icon appears (A8).
const loginEnvVar = 'DESK_AGENT_AT_LOGIN';

/// True when this process was started by the login entry.
bool get launchedAtLogin => Platform.environment[loginEnvVar] == '1';

/// Start at login (A8, owner M2: "wystarczy start przy logowaniu").
///
/// On macOS a per-user LaunchAgent (`~/Library/LaunchAgents/<label>.plist`)
/// runs the app's executable with [loginEnvVar] set; on Linux an XDG autostart
/// entry does the same. The file is the state: present = on. Both point at
/// the running executable, so [refresh] rewrites the entry after the app has
/// been moved or replaced by a new version in another place.
class LoginItem {
  LoginItem({
    required this.home,
    required this.executable,
    required this.isMacOS,
  });

  factory LoginItem.forPlatform() => LoginItem(
    home: Platform.environment['HOME'] ?? '',
    executable: Platform.resolvedExecutable,
    isMacOS: Platform.isMacOS,
  );

  static const label = 'casa.jarco.deskAgent.login';

  final String home;
  final String executable;
  final bool isMacOS;

  bool get supported => home.isNotEmpty && (isMacOS || Platform.isLinux);

  File get file => File(
    isMacOS
        ? '$home/Library/LaunchAgents/$label.plist'
        : '$home/.config/autostart/desk-agent.desktop',
  );

  bool get isEnabled => file.existsSync();

  Future<void> setEnabled(bool on) async {
    if (on) {
      await file.parent.create(recursive: true);
      await file.writeAsString(content());
    } else if (file.existsSync()) {
      await file.delete();
    }
  }

  /// Rewrite an existing entry when it points at another executable.
  Future<void> refresh() async {
    if (!isEnabled) return;
    final want = content();
    if (await file.readAsString() != want) await file.writeAsString(want);
  }

  String content() => isMacOS ? _plist() : _desktop();

  String _plist() =>
      '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>${_xml(executable)}</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>$loginEnvVar</key>
    <string>1</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>LimitLoadToSessionType</key>
  <string>Aqua</string>
  <key>ProcessType</key>
  <string>Interactive</string>
</dict>
</plist>
''';

  String _desktop() =>
      '''[Desktop Entry]
Type=Application
Name=desk-agent
Exec=env $loginEnvVar=1 "$executable"
X-GNOME-Autostart-enabled=true
''';

  static String _xml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}

final loginItemProvider = Provider<LoginItem>((_) => LoginItem.forPlatform());

/// Whether starting at login is on, for the settings switch. On the first run
/// it is turned on once (the owner asked for it); after that the file decides,
/// so turning it off in Settings stays off.
class LoginItemController extends StateNotifier<bool> {
  LoginItemController(this._item, this._prefs) : super(_item.isEnabled);

  static const offeredKey = 'login_item_offered';

  final LoginItem _item;
  final Future<SharedPreferences> Function() _prefs;

  Future<void> init() async {
    if (!_item.supported) return;
    final prefs = await _prefs();
    if (!(prefs.getBool(offeredKey) ?? false)) {
      await prefs.setBool(offeredKey, true);
      await _item.setEnabled(true);
    } else {
      await _item.refresh();
    }
    if (mounted) state = _item.isEnabled;
  }

  Future<void> setEnabled(bool on) async {
    await _item.setEnabled(on);
    if (mounted) state = _item.isEnabled;
  }
}

final loginItemControllerProvider =
    StateNotifierProvider<LoginItemController, bool>((ref) {
      final controller = LoginItemController(
        ref.watch(loginItemProvider),
        SharedPreferences.getInstance,
      );
      if (!Platform.environment.containsKey('FLUTTER_TEST')) controller.init();
      return controller;
    });
