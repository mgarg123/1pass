import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_pass/core/services/breach_checker_service.dart';
import 'package:one_pass/features/settings/providers/breach_settings_provider.dart';
import 'package:one_pass/features/settings/providers/health_settings_provider.dart';
import 'package:one_pass/features/vault/models/entry_type.dart';
import 'package:one_pass/features/vault/models/vault_entry.dart';
import 'package:one_pass/features/vault/providers/breach_check_provider.dart';
import 'package:one_pass/features/vault/providers/password_health_provider.dart';
import 'package:one_pass/features/vault/providers/vault_provider.dart';

class _FakeVaultNotifier extends VaultNotifier {
  final List<VaultEntry> _entries;
  _FakeVaultNotifier(this._entries);

  @override
  Future<List<VaultEntry>> build() async => _entries;
}

class _FakeBreachSettingsNotifier extends BreachSettingsNotifier {
  final bool initialValue;
  _FakeBreachSettingsNotifier(this.initialValue);

  @override
  bool build() => initialValue;

  @override
  Future<void> setEnabled(bool enabled) async {
    state = enabled;
  }
}

class _FakeFlagOldPasswordsNotifier extends FlagOldPasswordsNotifier {
  final bool initialValue;
  _FakeFlagOldPasswordsNotifier(this.initialValue);

  @override
  bool build() => initialValue;

  @override
  Future<void> setEnabled(bool enabled) async {
    state = enabled;
  }
}

class _FakeBreachCheckerService extends BreachCheckerService {
  int callCount = 0;
  final Map<String, int> counts;

  _FakeBreachCheckerService({this.counts = const {}});

  @override
  Future<int> checkPasswordBreachCount(String password) async {
    callCount++;
    return counts[password] ?? 0;
  }
}

VaultEntry _makeEntry(String id, String password) {
  final now = DateTime.now().toUtc();
  return VaultEntry(
    id: id,
    type: EntryType.login,
    title: 'Site $id',
    username: 'user$id@example.com',
    password: password,
    tags: const [],
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('PasswordHealthNotifier.isWeakPassword', () {
    test('flags short, repeated, sequential, keyboard-walk, and common passwords', () {
      const weakPasswords = [
        'Ab1!',
        'Pass12!',
        'aaaaaaaaaaaaaaaaa',
        'abababababababab',
        'Pass1!Pass1!',
        'Pass1111word!',
        '123456789012',
        'abcdefghij',
        'qwertyuiop',
        'Qwerty1234!',
        'password1',
        'Password123!',
        'P@ssw0rd123!',
        '83920174',
      ];
      for (final pw in weakPasswords) {
        expect(
          PasswordHealthNotifier.isWeakPassword(pw),
          isTrue,
          reason: 'Expected "$pw" to be flagged as weak',
        );
      }
    });

    test('accepts strong random passwords and Diceware passphrases', () {
      const strongPasswords = [
        'K9#mP2\$vL8@xQ4!n',
        'aB3dE6gH',
        'correct-horse-battery-staple',
        'liberty-velvet-cactus-prism',
      ];
      for (final pw in strongPasswords) {
        expect(
          PasswordHealthNotifier.isWeakPassword(pw),
          isFalse,
          reason: 'Expected "$pw" to be considered strong',
        );
      }
    });
  });

  group('PasswordHealthNotifier breachSettingsProvider integration', () {
    test('skips breach checks when breachSettingsProvider is disabled', () async {
      final fakeService = _FakeBreachCheckerService(counts: {'K9#mP2\$vL8@xQ4!n': 42});
      final container = ProviderContainer(
        overrides: [
          vaultProvider.overrideWith(() => _FakeVaultNotifier([_makeEntry('1', 'K9#mP2\$vL8@xQ4!n')])),
          breachSettingsProvider.overrideWith(() => _FakeBreachSettingsNotifier(false)),
          flagOldPasswordsProvider.overrideWith(() => _FakeFlagOldPasswordsNotifier(false)),
          breachCheckerServiceProvider.overrideWithValue(fakeService),
        ],
      );
      addTearDown(container.dispose);

      final state = await container.read(passwordHealthProvider.future);
      await Future<void>.delayed(Duration.zero);

      expect(fakeService.callCount, 0);
      expect(state.items.single.isPwned, isNull);
      expect(state.items.single.warnings, isEmpty);

      // Enabling breach checks triggers check and flags pwned entry
      await container.read(breachSettingsProvider.notifier).setEnabled(true);
      await container.read(passwordHealthProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final updatedState = container.read(passwordHealthProvider).value!;
      expect(fakeService.callCount, 1);
      expect(updatedState.items.single.isPwned, isTrue);
      expect(updatedState.items.single.warnings, contains('pwned'));
    });
  });
}
