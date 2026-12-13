import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:one_pass/core/crypto/crypto_models.dart';
import 'package:one_pass/core/crypto/crypto_service.dart';
import 'package:one_pass/core/storage/autofill_cache_service.dart';
import 'package:one_pass/core/storage/hive_setup.dart';
import 'package:one_pass/core/storage/syncing_vault_repository.dart';
import 'package:one_pass/core/storage/vault_repository.dart';
import 'package:one_pass/core/sync/sync_backend.dart';
import 'package:one_pass/features/vault/models/entry_type.dart';
import 'package:one_pass/features/vault/models/vault_entry.dart';

class _FakeSyncBackend implements SyncBackend {
  @override
  bool get isReady => true;

  final List<Map<String, dynamic>> pushedEntries = [];

  @override
  Future<List<Map<String, dynamic>>> pullEntries({DateTime? since}) async => [];

  @override
  Future<void> pushEntries(List<Map<String, dynamic>> entries) async {
    pushedEntries.addAll(entries);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory tempDir;
  late Directory supportDir;
  late Directory documentsDir;
  late CryptoService cryptoService;
  late HiveVaultRepository localRepo;
  late EncryptionKey key;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('one_pass_autofill_test_');
    supportDir = await Directory('${tempDir.path}/files').create(recursive: true);
    documentsDir = await Directory('${tempDir.path}/app_flutter').create(recursive: true);

    Hive.init('${tempDir.path}/hive');
    await Hive.openBox(HiveSetup.vaultBoxName);
    await Hive.openBox(HiveSetup.metaBoxName);
    await Hive.openBox(HiveSetup.pendingSyncBoxName);
    await Hive.openBox(HiveSetup.configBoxName);

    cryptoService = CryptoService();
    localRepo = HiveVaultRepository(cryptoService);
    key = EncryptionKey(Uint8List.fromList(List.generate(32, (i) => i + 7)));
  });

  tearDown(() async {
    key.clear();
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('writeCache omits plaintext title, writes to support dir, and cleans legacy documents cache', () async {
    final now = DateTime.now().toUtc();
    await localRepo.saveEntry(
      VaultEntry(
        id: 'entry-1',
        type: EntryType.login,
        title: 'Private Corporate Portal',
        username: 'alice',
        password: 'pw',
        url: 'https://corp.example',
        tags: const ['work'],
        createdAt: now,
        updatedAt: now,
      ),
      key,
    );

    final legacyCache = File('${documentsDir.path}/autofill_cache.json');
    await legacyCache.writeAsString('{"entries":[{"title":"Plaintext Leak"}]}');

    await AutofillCacheService.writeCache(
      getSupportDirectory: () async => supportDir,
      getDocumentsDirectory: () async => documentsDir,
      isAndroidOverride: true,
    );

    final cacheFile = File('${supportDir.path}/autofill_cache.json');
    expect(await cacheFile.exists(), isTrue);
    expect(await legacyCache.exists(), isFalse);

    final rawJson = await cacheFile.readAsString();
    expect(rawJson.contains('Private Corporate Portal'), isFalse);

    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    expect(decoded['version'], 2);
    final entries = decoded['entries'] as List<dynamic>;
    expect(entries, hasLength(1));
    final cacheEntry = entries.first as Map<String, dynamic>;
    expect(cacheEntry['id'], 'entry-1');
    expect(cacheEntry.containsKey('title'), isFalse);
    expect((cacheEntry['encryptedData'] as String), isNotEmpty);
  });

  test('clearCache deletes cache from both support and legacy documents directories', () async {
    final supportCache = File('${supportDir.path}/autofill_cache.json');
    final legacyCache = File('${documentsDir.path}/autofill_cache.json');
    await supportCache.writeAsString('{}');
    await legacyCache.writeAsString('{}');

    await AutofillCacheService.clearCache(
      getSupportDirectory: () async => supportDir,
      getDocumentsDirectory: () async => documentsDir,
      isAndroidOverride: true,
    );

    expect(await supportCache.exists(), isFalse);
    expect(await legacyCache.exists(), isFalse);
  });

  test('processPendingSaves routes through SyncingVaultRepository, queues sync, and updates cache', () async {
    final pendingFile = File('${supportDir.path}/autofill_pending_saves.json');
    await pendingFile.writeAsString(
      jsonEncode([
        {
          'domain': 'login.example.com',
          'username': 'alice@example.com',
          'password': 'SavedPassword#1',
          'timestamp': DateTime.now().millisecondsSinceEpoch,
        },
      ]),
    );

    final backend = _FakeSyncBackend();
    final syncingRepo = SyncingVaultRepository(localRepo, cryptoService, backend);

    final importedCount = await AutofillCacheService.processPendingSaves(
      repository: syncingRepo,
      getSupportDirectory: () async => supportDir,
      getDocumentsDirectory: () async => documentsDir,
      readBiometricKey: () async => base64Encode(key.bytes),
      isAndroidOverride: true,
    );

    expect(importedCount, 1);
    expect(await pendingFile.exists(), isFalse);

    final savedEntries = await syncingRepo.getAllEntries(key);
    expect(savedEntries, hasLength(1));
    expect(savedEntries.first.url, 'login.example.com');
    expect(savedEntries.first.username, 'alice@example.com');
    expect(savedEntries.first.password, 'SavedPassword#1');

    // Queued in pendingSyncBox and pushed on sync
    expect(HiveSetup.pendingSyncBox.get(savedEntries.first.id), isTrue);
    await syncingRepo.sync(key);
    expect(backend.pushedEntries, hasLength(1));
    expect(backend.pushedEntries.first['id'], savedEntries.first.id);
    expect(HiveSetup.pendingSyncBox.isEmpty, isTrue);

    // Cache file updated in supportDir without plaintext title
    final cacheFile = File('${supportDir.path}/autofill_cache.json');
    expect(await cacheFile.exists(), isTrue);
    final cacheRaw = await cacheFile.readAsString();
    expect(cacheRaw.contains('login.example.com'), isFalse);
  });

  test('processPendingSaves queues pendingSyncBox when using fallback HiveVaultRepository with sync enabled', () async {
    final pendingFile = File('${supportDir.path}/autofill_pending_saves.json');
    await pendingFile.writeAsString(
      jsonEncode([
        {
          'domain': 'byod.example.com',
          'username': 'bob',
          'password': 'ByodPassword#2',
        },
      ]),
    );

    final importedCount = await AutofillCacheService.processPendingSaves(
      repository: localRepo,
      getSupportDirectory: () async => supportDir,
      getDocumentsDirectory: () async => documentsDir,
      readBiometricKey: () async => base64Encode(key.bytes),
      isAndroidOverride: true,
      queuePendingSync: true,
    );

    expect(importedCount, 1);
    final entries = await localRepo.getAllEntries(key);
    expect(entries, hasLength(1));
    expect(HiveSetup.pendingSyncBox.get(entries.first.id), isTrue);
  });

  test('processPendingSaves skips sync queue if matched password is unchanged and updates when changed', () async {
    final now = DateTime.now().toUtc();
    await localRepo.saveEntry(
      VaultEntry(
        id: 'existing-1',
        type: EntryType.login,
        title: 'github.com',
        username: 'dev',
        password: 'pw1',
        url: 'https://github.com',
        tags: const [],
        createdAt: now,
        updatedAt: now,
      ),
      key,
    );

    final pendingFile = File('${supportDir.path}/autofill_pending_saves.json');
    await pendingFile.writeAsString(
      jsonEncode([
        {'domain': 'github.com', 'username': 'dev', 'password': 'pw1'},
      ]),
    );

    final backend = _FakeSyncBackend();
    final syncingRepo = SyncingVaultRepository(localRepo, cryptoService, backend);

    final unchangedCount = await AutofillCacheService.processPendingSaves(
      repository: syncingRepo,
      getSupportDirectory: () async => supportDir,
      getDocumentsDirectory: () async => documentsDir,
      readBiometricKey: () async => base64Encode(key.bytes),
      isAndroidOverride: true,
    );
    expect(unchangedCount, 0);
    expect(HiveSetup.pendingSyncBox.isEmpty, isTrue);

    await pendingFile.writeAsString(
      jsonEncode([
        {'domain': 'github.com', 'username': 'dev', 'password': 'pw2'},
      ]),
    );
    final updatedCount = await AutofillCacheService.processPendingSaves(
      repository: syncingRepo,
      getSupportDirectory: () async => supportDir,
      getDocumentsDirectory: () async => documentsDir,
      readBiometricKey: () async => base64Encode(key.bytes),
      isAndroidOverride: true,
    );
    expect(updatedCount, 1);
    expect(HiveSetup.pendingSyncBox.get('existing-1'), isTrue);
    final entries = await syncingRepo.getAllEntries(key);
    expect(entries.single.password, 'pw2');
  });
}
