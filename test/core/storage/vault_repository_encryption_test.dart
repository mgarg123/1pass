import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:one_pass/core/crypto/crypto_models.dart';
import 'package:one_pass/core/crypto/crypto_service.dart';
import 'package:one_pass/core/storage/hive_setup.dart';
import 'package:one_pass/core/storage/syncing_vault_repository.dart';
import 'package:one_pass/core/storage/vault_repository.dart';
import 'package:one_pass/core/sync/sync_backend.dart';
import 'package:one_pass/features/vault/models/entry_type.dart';
import 'package:one_pass/features/vault/models/vault_entry.dart';

class _FakeSyncBackend implements SyncBackend {
  @override
  bool get isReady => true;

  List<Map<String, dynamic>> remoteEntriesToPull = [];
  final List<Map<String, dynamic>> pushedEntries = [];

  @override
  Future<List<Map<String, dynamic>>> pullEntries({DateTime? since}) async {
    return remoteEntriesToPull;
  }

  @override
  Future<void> pushEntries(List<Map<String, dynamic>> entries) async {
    pushedEntries.addAll(entries);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory tempDir;
  late CryptoService cryptoService;
  late HiveVaultRepository repository;
  late EncryptionKey key;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('one_pass_vault_repo_test_');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.vaultBoxName);
    await Hive.openBox(HiveSetup.metaBoxName);
    await Hive.openBox(HiveSetup.pendingSyncBoxName);
    await Hive.openBox(HiveSetup.configBoxName);

    cryptoService = CryptoService();
    repository = HiveVaultRepository(cryptoService);
    key = EncryptionKey(Uint8List.fromList(List.generate(32, (i) => i + 1)));
  });

  tearDown(() async {
    key.clear();
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('saveEntry does not store plaintext title, tags, type, or isFavorite in Hive', () async {
    final now = DateTime.now().toUtc();
    final entry = VaultEntry(
      id: 'entry-1',
      type: EntryType.login,
      title: 'Secret Bank',
      username: 'alice@bank.example',
      password: 'UltraSecretPassword!',
      url: 'https://bank.example',
      tags: const ['finance', 'vip'],
      createdAt: now,
      updatedAt: now,
      isFavorite: true,
    );

    await repository.saveEntry(entry, key);

    final raw = HiveSetup.vaultBox.get(entry.id) as Map;
    expect(raw.containsKey('title'), isFalse);
    expect(raw.containsKey('tags'), isFalse);
    expect(raw.containsKey('type'), isFalse);
    expect(raw.containsKey('isFavorite'), isFalse);

    final encryptedData = raw['encryptedData'] as String;
    expect(encryptedData, isNotEmpty);
    expect(encryptedData.contains('Secret Bank'), isFalse);
    expect(encryptedData.contains('finance'), isFalse);

    final decrypted = await repository.getAllEntries(key);
    expect(decrypted, hasLength(1));
    expect(decrypted.first.title, 'Secret Bank');
    expect(decrypted.first.tags, ['finance', 'vip']);
    expect(decrypted.first.type, EntryType.login);
    expect(decrypted.first.isFavorite, isTrue);
    expect(decrypted.first.username, 'alice@bank.example');
    expect(decrypted.first.password, 'UltraSecretPassword!');
  });

  test('getAllEntries migrates legacy Hive entries that stored plaintext title and tags', () async {
    final now = DateTime.now().toUtc();
    final entry = VaultEntry(
      id: 'legacy-1',
      type: EntryType.login,
      title: 'Legacy GitHub',
      username: 'octocat',
      password: 'gh-password',
      tags: const ['dev', 'code'],
      createdAt: now,
      updatedAt: now,
      isFavorite: true,
    );

    final blob = await cryptoService.encrypt(
      Uint8List.fromList(utf8.encode(entry.sensitivePayload)),
      key,
    );

    await HiveSetup.vaultBox.put(entry.id, {
      'id': entry.id,
      'type': entry.type.name,
      'title': entry.title,
      'tags': entry.tags,
      'createdAt': now.toIso8601String(),
      'updatedAt': now.toIso8601String(),
      'isDeleted': false,
      'isFavorite': true,
      'encryptedData': blob.toStorageString(),
    });

    final loaded = await repository.getAllEntries(key);
    expect(loaded, hasLength(1));
    expect(loaded.first.title, 'Legacy GitHub');
    expect(loaded.first.tags, ['dev', 'code']);
    expect(loaded.first.isFavorite, isTrue);

    final migratedRaw = HiveSetup.vaultBox.get(entry.id) as Map;
    expect(migratedRaw.containsKey('title'), isFalse);
    expect(migratedRaw.containsKey('tags'), isFalse);
    expect(migratedRaw.containsKey('type'), isFalse);
    expect(migratedRaw.containsKey('isFavorite'), isFalse);
  });

  test('getAllEntries re-encrypts ultra-legacy entries missing title/tags inside encryptedData', () async {
    final now = DateTime.now().toUtc();
    final legacyPayload = jsonEncode({
      'username': 'bob',
      'password': 'old-password',
      'url': 'https://old.example',
    });
    final blob = await cryptoService.encrypt(
      Uint8List.fromList(utf8.encode(legacyPayload)),
      key,
    );

    await HiveSetup.vaultBox.put('ultra-legacy-1', {
      'id': 'ultra-legacy-1',
      'title': 'Old Portal',
      'tags': ['legacy'],
      'createdAt': now.toIso8601String(),
      'updatedAt': now.toIso8601String(),
      'isDeleted': false,
      'isFavorite': true,
      'encryptedData': blob.toStorageString(),
    });

    final firstLoad = await repository.getAllEntries(key);
    expect(firstLoad.single.title, 'Old Portal');
    expect(firstLoad.single.tags, ['legacy']);
    expect(firstLoad.single.isFavorite, isTrue);

    final migratedRaw = HiveSetup.vaultBox.get('ultra-legacy-1') as Map;
    expect(migratedRaw.containsKey('title'), isFalse);
    expect(migratedRaw.containsKey('tags'), isFalse);
    expect(migratedRaw.containsKey('isFavorite'), isFalse);

    // Subsequent read must recover metadata solely from re-encrypted encryptedData
    final secondLoad = await repository.getAllEntries(key);
    expect(secondLoad.single.title, 'Old Portal');
    expect(secondLoad.single.tags, ['legacy']);
    expect(secondLoad.single.isFavorite, isTrue);
  });

  test('SyncingVaultRepository.sync does not write plaintext title or tags on remote pull', () async {
    final now = DateTime.now().toUtc();
    final remoteEntry = VaultEntry(
      id: 'remote-1',
      type: EntryType.login,
      title: 'Synced Cloud App',
      username: 'cloud-user',
      password: 'cloud-password',
      tags: const ['cloud'],
      createdAt: now,
      updatedAt: now,
    );
    final blob = await cryptoService.encrypt(
      Uint8List.fromList(utf8.encode(remoteEntry.sensitivePayload)),
      key,
    );

    final backend = _FakeSyncBackend()
      ..remoteEntriesToPull = [
        {
          'id': remoteEntry.id,
          'encrypted_data': blob.toStorageString(),
          'created_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
          'is_deleted': false,
        },
      ];
    final syncingRepo = SyncingVaultRepository(repository, cryptoService, backend);

    await syncingRepo.sync(key);

    final raw = HiveSetup.vaultBox.get(remoteEntry.id) as Map;
    expect(raw.containsKey('title'), isFalse);
    expect(raw.containsKey('tags'), isFalse);

    final entries = await syncingRepo.getAllEntries(key);
    expect(entries.single.title, 'Synced Cloud App');
    expect(entries.single.tags, ['cloud']);
  });
}
