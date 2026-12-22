import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/core/login_item/login_item.dart';

void main() {
  late Directory home;

  setUp(() => home = Directory.systemTemp.createTempSync('desk-login-'));
  tearDown(() => home.deleteSync(recursive: true));

  LoginItem mac([
    String exe = '/Applications/desk_agent.app/Contents/MacOS/desk_agent',
  ]) => LoginItem(home: home.path, executable: exe, isMacOS: true);

  group('LoginItem on macOS', () {
    test('writes a LaunchAgent that starts the executable at login', () async {
      final item = mac();
      expect(item.isEnabled, isFalse);
      await item.setEnabled(true);
      expect(
        item.file.path,
        '${home.path}/Library/LaunchAgents/casa.jarco.deskAgent.login.plist',
      );
      final plist = item.file.readAsStringSync();
      expect(
        plist,
        contains(
          '<string>/Applications/desk_agent.app/Contents/MacOS/desk_agent</string>',
        ),
      );
      expect(plist, contains('<key>$loginEnvVar</key>'));
      expect(plist, contains('<key>RunAtLoad</key>\n  <true/>'));
      expect(item.isEnabled, isTrue);
    });

    test('off removes the file', () async {
      final item = mac();
      await item.setEnabled(true);
      await item.setEnabled(false);
      expect(item.isEnabled, isFalse);
      await item.setEnabled(false); // idempotent
    });

    test('refresh points an existing entry at a moved app', () async {
      await mac('/old/desk_agent.app/Contents/MacOS/desk_agent')
          .setEnabled(true);
      final moved = mac('/Users/x/desk_agent.app/Contents/MacOS/desk_agent');
      await moved.refresh();
      expect(
        moved.file.readAsStringSync(),
        contains('/Users/x/desk_agent.app'),
      );
    });

    test('refresh does not create an entry that is off', () async {
      await mac().refresh();
      expect(mac().isEnabled, isFalse);
    });

    test('escapes XML in the path', () {
      expect(mac('/a&b/<x>').content(), contains('/a&amp;b/&lt;x&gt;'));
    });
  });

  test('on Linux it is an autostart entry', () async {
    final item = LoginItem(
      home: home.path,
      executable: '/opt/desk/desk_agent',
      isMacOS: false,
    );
    expect(item.file.path, '${home.path}/.config/autostart/desk-agent.desktop');
    expect(
      item.content(),
      contains('Exec=env $loginEnvVar=1 "/opt/desk/desk_agent"'),
    );
  });

  group('LoginItemController', () {
    test('turns it on once at the first run, then respects off', () async {
      SharedPreferences.setMockInitialValues({});
      final item = mac();
      final c = LoginItemController(item, SharedPreferences.getInstance);
      await c.init();
      expect(c.state, isTrue);
      expect(item.isEnabled, isTrue);

      await c.setEnabled(false);
      expect(c.state, isFalse);

      final again = LoginItemController(item, SharedPreferences.getInstance);
      await again.init();
      expect(again.state, isFalse);
      expect(item.isEnabled, isFalse);
    });
  });
}
