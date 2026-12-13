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

class _RecordingSyncBackend implements SyncBackend {
  @override
  bool get isReady => ready;

  bool ready = true;
  DateTime? lastPullSince;
  List<Map<String, dynamic>> remoteEntriesToPull = [];
  final List<Map<String, dynamic>> pushedEntries = [];
  final List<String> deletedEntryIds = [];
  bool throwUnsupportedOnDelete = false;

  @override
  Future<List<Map<String, dynamic>>> pullEntries({DateTime? since}) async {
    lastPullSince = since;
    return remoteEntriesToPull;
  }

  @override
  Future<void> pushEntries(List<Map<String, dynamic>> entries) async {
    pushedEntries.addAll(entries);
  }

  @override
  Future<void> deleteEntries(List<String> ids) async {
    if (throwUnsupportedOnDelete) {
      throw UnsupportedError('Remote hard delete unsupported');
    }
    deletedEntryIds.addAll(ids);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory tempDir;
  late CryptoService cryptoService;
  late HiveVaultRepository localRepository;
  late _RecordingSyncBackend backend;
  late SyncingVaultRepository syncingRepo;
  late EncryptionKey key;
  late EncryptionKey wrongKey;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('one_pass_sync_hardening_test_');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.vaultBoxName);
    await Hive.openBox(HiveSetup.metaBoxName);
    await Hive.openBox(HiveSetup.pendingSyncBoxName);
    await Hive.openBox(HiveSetup.configBoxName);

    cryptoService = CryptoService();
    localRepository = HiveVaultRepository(cryptoService);
    backend = _RecordingSyncBackend();
    syncingRepo = SyncingVaultRepository(localRepository, cryptoService, backend);
    key = EncryptionKey(Uint8List.fromList(List.generate(32, (i) => i + 1)));
    wrongKey = EncryptionKey(Uint8List.fromList(List.generate(32, (i) => i + 99)));
  });

  tearDown(() async {
    key.clear();
    wrongKey.clear();
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<Map<String, dynamic>> makeRemoteEntry({
    required String id,
    required String title,
    required DateTime createdAt,
    required DateTime updatedAt,
    required EncryptionKey encryptWithKey,
    bool isDeleted = false,
  }) async {
    final entry = VaultEntry(
      id: id,
      type: EntryType.login,
      tags: const [],
      title: title,
      username: 'user-$id',
      password: 'pw-$id',
      createdAt: createdAt,
      updatedAt: updatedAt,
      isDeleted: isDeleted,
    );
    final blob = await cryptoService.encrypt(
      Uint8List.fromList(utf8.encode(entry.sensitivePayload)),
      encryptWithKey,
    );
    return {
      'id': id,
      'encrypted_data': blob.toStorageString(),
      'nonce': blob.nonce.toBase64(),
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'is_deleted': isDeleted,
    };
  }

  group('last_sync_time tracking', () {
    test('uses max server updated_at from pullEntries instead of local clock', () async {
      final t1 = DateTime.utc(2025, 1, 10, 8, 0, 0);
      final t3 = DateTime.utc(2025, 1, 10, 12, 30, 0);
      final t2 = DateTime.utc(2025, 1, 10, 9, 15, 0);

      backend.remoteEntriesToPull = [
        await makeRemoteEntry(id: 'e1', title: 'First', createdAt: t1, updatedAt: t1, encryptWithKey: key),
        await makeRemoteEntry(id: 'e3', title: 'Latest', createdAt: t1, updatedAt: t3, encryptWithKey: key),
        await makeRemoteEntry(id: 'e2', title: 'Middle', createdAt: t1, updatedAt: t2, encryptWithKey: key),
      ];

      final result = await syncingRepo.sync(key);

      expect(result.pulledCount, 3);
      expect(result.lastSyncTime, t3);
      expect(HiveSetup.metaBox.get('last_sync_time'), t3.toIso8601String());

      backend.remoteEntriesToPull = [];
      await syncingRepo.sync(key);
      expect(backend.lastPullSince, t3);
      expect(HiveSetup.metaBox.get('last_sync_time'), t3.toIso8601String());
    });

    test('leaves last_sync_time null when initial pull returns no entries', () async {
      backend.remoteEntriesToPull = [];

      final result = await syncingRepo.sync(key);

      expect(result.lastSyncTime, isNull);
      expect(HiveSetup.metaBox.get('last_sync_time'), isNull);
    });
  });

  group('hardDeleteEntry propagation', () {
    test('queues hardDeleteEntry and calls backend deleteEntries on sync', () async {
      final now = DateTime.utc(2025, 2, 1, 10, 0, 0);
      final entry = VaultEntry(
        id: 'hard-del-1',
        type: EntryType.login,
      tags: const [],
        title: 'Disposable',
        username: 'u',
        password: 'p',
        createdAt: now,
        updatedAt: now,
      );
      await syncingRepo.saveEntry(entry, key);
      await syncingRepo.deleteEntry(entry.id);
      await syncingRepo.hardDeleteEntry(entry.id);

      expect(HiveSetup.vaultBox.get(entry.id), isNull);
      expect(HiveSetup.pendingSyncBox.containsKey(entry.id), isTrue);

      final result = await syncingRepo.sync(key);

      expect(result.deletedCount, 1);
      expect(backend.deletedEntryIds, ['hard-del-1']);
      expect(backend.pushedEntries, isEmpty);
      expect(HiveSetup.pendingSyncBox.isEmpty, isTrue);
    });

    test('does not resurrect locally hard-deleted entry when pull returns stale copy', () async {
      final oldTime = DateTime.utc(2025, 2, 1, 10, 0, 0);
      final entry = VaultEntry(
        id: 'hard-del-2',
        type: EntryType.login,
      tags: const [],
        title: 'Do Not Resurrect',
        username: 'u',
        password: 'p',
        createdAt: oldTime,
        updatedAt: oldTime,
      );
      await syncingRepo.saveEntry(entry, key);
      await syncingRepo.hardDeleteEntry(entry.id);

      backend.remoteEntriesToPull = [
        await makeRemoteEntry(
          id: entry.id,
          title: 'Stale Remote',
          createdAt: oldTime,
          updatedAt: oldTime,
          encryptWithKey: key,
        ),
      ];

      final result = await syncingRepo.sync(key);

      expect(HiveSetup.vaultBox.get(entry.id), isNull);
      expect(backend.deletedEntryIds, ['hard-del-2']);
      expect(result.deletedCount, 1);
    });

    test('falls back to pushing is_deleted tombstone when backend throws UnsupportedError', () async {
      final now = DateTime.utc(2025, 2, 1, 10, 0, 0);
      final entry = VaultEntry(
        id: 'hard-del-fallback',
        type: EntryType.login,
      tags: const [],
        title: 'Fallback Tombstone',
        username: 'u',
        password: 'p',
        createdAt: now,
        updatedAt: now,
      );
      await syncingRepo.saveEntry(entry, key);
      await syncingRepo.hardDeleteEntry(entry.id);
      backend.throwUnsupportedOnDelete = true;

      final result = await syncingRepo.sync(key);

      expect(result.deletedCount, 1);
      expect(backend.deletedEntryIds, isEmpty);
      expect(backend.pushedEntries, hasLength(1));
      expect(backend.pushedEntries.single['id'], 'hard-del-fallback');
      expect(backend.pushedEntries.single['is_deleted'], isTrue);
      expect(HiveSetup.pendingSyncBox.isEmpty, isTrue);
    });
  });

  group('DecryptionFailedException counting', () {
    test('surfaces decryption failure count while still syncing valid entries', () async {
      final t1 = DateTime.utc(2025, 3, 1, 9, 0, 0);
      final t2 = DateTime.utc(2025, 3, 1, 10, 0, 0);
      final t3 = DateTime.utc(2025, 3, 1, 11, 0, 0);

      backend.remoteEntriesToPull = [
        await makeRemoteEntry(id: 'ok-1', title: 'Valid 1', createdAt: t1, updatedAt: t1, encryptWithKey: key),
        await makeRemoteEntry(id: 'bad-1', title: 'Wrong Key 1', createdAt: t1, updatedAt: t2, encryptWithKey: wrongKey),
        await makeRemoteEntry(id: 'bad-2', title: 'Wrong Key 2', createdAt: t1, updatedAt: t2, encryptWithKey: wrongKey),
        await makeRemoteEntry(id: 'ok-2', title: 'Valid 2', createdAt: t1, updatedAt: t3, encryptWithKey: key),
      ];

      final result = await syncingRepo.sync(key);

      expect(result.pulledCount, 2);
      expect(result.decryptionFailureCount, 2);
      expect(result.hasDecryptionFailures, isTrue);
      expect(syncingRepo.lastSyncDecryptionFailures, 2);
      expect(syncingRepo.lastSyncResult, same(result));
      expect(HiveSetup.metaBox.get('last_sync_time'), t3.toIso8601String());

      final localEntries = await syncingRepo.getAllEntries(key);
      expect(localEntries.map((e) => e.id), unorderedEquals(['ok-1', 'ok-2']));
    });

    test('reports zero decryption failures when all pulled entries decrypt', () async {
      final t1 = DateTime.utc(2025, 3, 1, 9, 0, 0);
      backend.remoteEntriesToPull = [
        await makeRemoteEntry(id: 'ok-1', title: 'Valid', createdAt: t1, updatedAt: t1, encryptWithKey: key),
      ];

      final result = await syncingRepo.sync(key);

      expect(result.decryptionFailureCount, 0);
      expect(result.hasDecryptionFailures, isFalse);
      expect(syncingRepo.lastSyncDecryptionFailures, 0);
    });
  });
}
