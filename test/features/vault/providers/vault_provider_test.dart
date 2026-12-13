import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_pass/core/crypto/crypto_models.dart';
import 'package:one_pass/core/storage/vault_repository.dart';
import 'package:one_pass/core/sync/sync_provider.dart';
import 'package:one_pass/features/auth/providers/auth_provider.dart';
import 'package:one_pass/features/vault/models/entry_type.dart';
import 'package:one_pass/features/vault/models/vault_entry.dart';
import 'package:one_pass/features/vault/providers/vault_provider.dart';

class _CountingFakeVaultRepository implements VaultRepository {
  final Map<String, VaultEntry> _store = {};
  int getAllEntriesCalls = 0;
  int saveEntryCalls = 0;
  int deleteEntryCalls = 0;
  int hardDeleteEntryCalls = 0;

  _CountingFakeVaultRepository(List<VaultEntry> initial) {
    for (final e in initial) {
      _store[e.id] = e;
    }
  }

  @override
  Future<List<VaultEntry>> getAllEntries(EncryptionKey key) async {
    getAllEntriesCalls++;
    return _store.values.toList();
  }

  @override
  Future<void> saveEntry(VaultEntry entry, EncryptionKey key) async {
    saveEntryCalls++;
    _store[entry.id] = entry;
  }

  @override
  Future<void> deleteEntry(String id) async {
    deleteEntryCalls++;
    final existing = _store[id];
    if (existing != null) {
      _store[id] = existing.copyWith(isDeleted: true, updatedAt: DateTime.now().toUtc());
    }
  }

  @override
  Future<void> hardDeleteEntry(String id) async {
    hardDeleteEntryCalls++;
    _store.remove(id);
  }

  @override
  Future<void> saveMeta(
    Salt salt,
    Argon2Params params,
    String verificationBlob, {
    Salt? recoverySalt,
    String? recoveryBlob,
  }) async {}

  @override
  Future<LocalUserMeta?> getMeta() async => null;

  @override
  Future<void> clearVault() async {
    _store.clear();
  }
}

class _FakeAuthNotifier extends AuthNotifier {
  final EncryptionKey _key;
  _FakeAuthNotifier(this._key);

  @override
  AuthState build() => AuthState(encryptionKey: _key);
}

class _FakeSyncNotifier extends SyncNotifier {
  @override
  SyncState build() => SyncState.disabled;

  @override
  Future<void> triggerSync() async {}
}

VaultEntry _makeEntry(
  String id,
  String title, {
  bool isFavorite = false,
  bool isDeleted = false,
}) {
  final now = DateTime.now().toUtc();
  return VaultEntry(
    id: id,
    type: EntryType.login,
    title: title,
    username: 'user@$id.com',
    password: 'StrongPassword#123',
    tags: const [],
    createdAt: now,
    updatedAt: now,
    isFavorite: isFavorite,
    isDeleted: isDeleted,
  );
}

void main() {
  test('VaultNotifier updates state incrementally on mutations without full re-decryption', () async {
    final repo = _CountingFakeVaultRepository([
      _makeEntry('1', 'Zeta'),
      _makeEntry('2', 'Alpha'),
      _makeEntry('trash-1', 'Old Entry', isDeleted: true),
    ]);
    final key = EncryptionKey(Uint8List(32));

    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => _FakeAuthNotifier(key)),
        vaultRepositoryProvider.overrideWithValue(repo),
        syncProvider.overrideWith(_FakeSyncNotifier.new),
      ],
    );
    addTearDown(container.dispose);

    // Initial load decrypts once and sorts alphabetically
    final initial = await container.read(vaultProvider.future);
    expect(repo.getAllEntriesCalls, 1);
    expect(initial.map((e) => e.id).toList(), ['2', '1']);

    final notifier = container.read(vaultProvider.notifier);

    // saveEntry (insert) updates in memory without calling getAllEntries
    await notifier.saveEntry(_makeEntry('3', 'Middle'));
    expect(repo.getAllEntriesCalls, 1);
    expect(
      container.read(vaultProvider).value!.map((e) => e.id).toList(),
      ['2', '3', '1'],
    );

    // toggleFavorite updates sort order incrementally without calling getAllEntries
    await notifier.toggleFavorite(container.read(vaultProvider).value!.last);
    expect(repo.getAllEntriesCalls, 1);
    expect(
      container.read(vaultProvider).value!.map((e) => e.id).toList(),
      ['1', '2', '3'],
    );

    // deleteEntry removes incrementally without calling getAllEntries
    await notifier.deleteEntry('2');
    expect(repo.getAllEntriesCalls, 1);
    expect(
      container.read(vaultProvider).value!.map((e) => e.id).toList(),
      ['1', '3'],
    );

    // hardDeleteEntry removes incrementally without calling getAllEntries
    await notifier.hardDeleteEntry('3');
    expect(repo.getAllEntriesCalls, 1);
    expect(
      container.read(vaultProvider).value!.map((e) => e.id).toList(),
      ['1'],
    );

    // restoreEntry performs one lookup for the trashed entry and upserts incrementally (no extra _loadEntries call)
    await notifier.restoreEntry('trash-1');
    expect(repo.getAllEntriesCalls, 2);
    expect(
      container.read(vaultProvider).value!.map((e) => e.id).toList(),
      ['1', 'trash-1'],
    );
  });
}
