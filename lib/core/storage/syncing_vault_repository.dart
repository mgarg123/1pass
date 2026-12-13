import 'dart:convert';
import '../../features/vault/models/vault_entry.dart';
import '../crypto/crypto_models.dart';
import '../crypto/crypto_service.dart';
import 'vault_repository.dart';
import 'hive_setup.dart';
import 'autofill_cache_service.dart';
import '../sync/sync_backend.dart';

/// Summary of a [SyncingVaultRepository.sync] execution.
class SyncResult {
  final int pulledCount;
  final int pushedCount;
  final int deletedCount;
  final int decryptionFailureCount;
  final DateTime? lastSyncTime;

  const SyncResult({
    this.pulledCount = 0,
    this.pushedCount = 0,
    this.deletedCount = 0,
    this.decryptionFailureCount = 0,
    this.lastSyncTime,
  });

  bool get hasDecryptionFailures => decryptionFailureCount > 0;
}

/// A VaultRepository that wraps a local repository and syncs changes
/// to a remote backend via the [SyncBackend] abstraction.
///
/// This works identically regardless of whether the backend is Supabase,
/// a BYOD REST API, or any other implementation.
class SyncingVaultRepository implements VaultRepository {
  static const String _hardDeleteAction = 'hard_delete';

  final VaultRepository _localRepository;
  final CryptoService _cryptoService;
  final SyncBackend _syncBackend;

  SyncResult? _lastSyncResult;

  SyncingVaultRepository(this._localRepository, this._cryptoService, this._syncBackend);

  SyncResult? get lastSyncResult => _lastSyncResult;
  int get lastSyncDecryptionFailures => _lastSyncResult?.decryptionFailureCount ?? 0;

  @override
  Future<List<VaultEntry>> getAllEntries(EncryptionKey key) {
    return _localRepository.getAllEntries(key);
  }

  @override
  Future<void> saveEntry(VaultEntry entry, EncryptionKey key) async {
    // Save locally first
    await _localRepository.saveEntry(entry, key);
    // Queue for sync
    await _queueForSync(entry.id);
  }

  @override
  Future<void> deleteEntry(String id) async {
    // Soft delete locally
    await _localRepository.deleteEntry(id);
    // Queue for sync
    await _queueForSync(id);
  }

  @override
  Future<void> hardDeleteEntry(String id) async {
    final existingData = HiveSetup.vaultBox.get(id) as Map?;
    DateTime deletedAt = DateTime.now().toUtc();
    if (existingData != null && existingData['updatedAt'] is String) {
      final existingUpdatedAt = DateTime.tryParse(existingData['updatedAt'] as String)?.toUtc();
      if (existingUpdatedAt != null && !deletedAt.isAfter(existingUpdatedAt)) {
        deletedAt = existingUpdatedAt.add(const Duration(milliseconds: 1));
      }
    }

    Map<String, dynamic>? tombstone;
    if (existingData != null && existingData['encryptedData'] is String) {
      try {
        final encryptedDataStr = existingData['encryptedData'] as String;
        final blob = EncryptedBlob.fromStorageString(encryptedDataStr);
        tombstone = {
          'id': id,
          'encrypted_data': encryptedDataStr,
          'nonce': blob.nonce.toBase64(),
          'created_at': existingData['createdAt'],
          'updated_at': deletedAt.toIso8601String(),
          'is_deleted': true,
        };
      } catch (_) {
        // Skip malformed local encryptedData when building tombstone fallback.
      }
    }

    await _localRepository.hardDeleteEntry(id);
    await HiveSetup.pendingSyncBox.put(id, {
      'action': _hardDeleteAction,
      'deletedAt': deletedAt.toIso8601String(),
      if (tombstone != null) 'tombstone': tombstone,
    });
  }

  @override
  Future<void> saveMeta(
    Salt salt,
    Argon2Params params,
    String verificationBlob, {
    Salt? recoverySalt,
    String? recoveryBlob,
  }) async {
    await _localRepository.saveMeta(
      salt,
      params,
      verificationBlob,
      recoverySalt: recoverySalt,
      recoveryBlob: recoveryBlob,
    );
  }

  @override
  Future<LocalUserMeta?> getMeta() async {
    return _localRepository.getMeta();
  }

  @override
  Future<void> clearVault() async {
    await _localRepository.clearVault();
    await HiveSetup.pendingSyncBox.clear();
  }

  Future<void> _queueForSync(String id) async {
    await HiveSetup.pendingSyncBox.put(id, true);
  }

  /// Syncs data with the remote backend.
  Future<SyncResult> sync(EncryptionKey key) async {
    final lastSyncStr = HiveSetup.metaBox.get('last_sync_time') as String?;
    final DateTime? lastSyncTime =
        lastSyncStr != null ? DateTime.parse(lastSyncStr).toUtc() : null;

    if (!_syncBackend.isReady) {
      final result = SyncResult(lastSyncTime: lastSyncTime);
      _lastSyncResult = result;
      return result;
    }

    // 1. Pull changes from remote
    final remoteEntries = await _syncBackend.pullEntries(since: lastSyncTime);

    // Resolve conflicts and save remote entries locally
    final localEntriesBox = HiveSetup.vaultBox;
    DateTime? maxRemoteUpdatedAt;
    int pulledCount = 0;
    int decryptionFailureCount = 0;

    for (final remoteEntry in remoteEntries) {
      final id = remoteEntry['id'] as String;
      final remoteUpdatedAt = DateTime.parse(remoteEntry['updated_at'] as String).toUtc();
      final isDeleted = remoteEntry['is_deleted'] as bool;

      if (maxRemoteUpdatedAt == null || remoteUpdatedAt.isAfter(maxRemoteUpdatedAt)) {
        maxRemoteUpdatedAt = remoteUpdatedAt;
      }

      final pendingValue = HiveSetup.pendingSyncBox.get(id);
      if (pendingValue is Map && pendingValue['action'] == _hardDeleteAction) {
        final deletedAtStr = pendingValue['deletedAt'] as String?;
        final deletedAt = deletedAtStr != null ? DateTime.tryParse(deletedAtStr)?.toUtc() : null;
        if (deletedAt == null || !remoteUpdatedAt.isAfter(deletedAt)) {
          // Local hard delete is newer than or equal to remote; keep pending hard delete.
          continue;
        }
      }

      final localData = localEntriesBox.get(id) as Map?;

      if (localData != null) {
        final localUpdatedAt = DateTime.parse(localData['updatedAt'] as String).toUtc();
        if (localUpdatedAt.isAfter(remoteUpdatedAt)) {
          // Local is newer, let it be pushed
          await _queueForSync(id);
          continue;
        }
      }

      // Remote is newer or entry doesn't exist locally
      final encryptedDataStr = remoteEntry['encrypted_data'] as String;

      try {
        final blob = EncryptedBlob.fromStorageString(encryptedDataStr);
        final decryptedBytes = await _cryptoService.decrypt(blob, key);
        try {
          jsonDecode(utf8.decode(decryptedBytes)) as Map<String, dynamic>;
        } finally {
          for (int i = 0; i < decryptedBytes.length; i++) {
            decryptedBytes[i] = 0;
          }
        }

        final localEntryMap = {
          'id': id,
          'createdAt': remoteEntry['created_at'],
          'updatedAt': remoteEntry['updated_at'],
          'isDeleted': isDeleted,
          'encryptedData': encryptedDataStr, // save the storage string locally
        };

        await localEntriesBox.put(id, localEntryMap);
        // Remove from sync queue if it was there
        await HiveSetup.pendingSyncBox.delete(id);
        pulledCount++;
      } on DecryptionFailedException {
        decryptionFailureCount++;
      } catch (_) {
        // Malformed remote payload — skip this entry
      }
    }

    // 2. Push local pending changes to remote
    final pendingKeys = HiveSetup.pendingSyncBox.keys.toList();
    final entriesToPush = <Map<String, dynamic>>[];
    final pushedIds = <String>[];
    final hardDeleteIds = <String>[];
    final hardDeleteTombstones = <Map<String, dynamic>>[];

    for (final id in pendingKeys) {
      if (id is! String) continue;
      final pendingValue = HiveSetup.pendingSyncBox.get(id);
      if (pendingValue is Map && pendingValue['action'] == _hardDeleteAction) {
        hardDeleteIds.add(id);
        final rawTombstone = pendingValue['tombstone'];
        if (rawTombstone is Map) {
          hardDeleteTombstones.add(Map<String, dynamic>.from(rawTombstone));
        }
        continue;
      }

      final localData = localEntriesBox.get(id) as Map?;
      if (localData == null) {
        await HiveSetup.pendingSyncBox.delete(id);
        continue;
      }

      final encryptedDataStr = localData['encryptedData'] as String;
      final blob = EncryptedBlob.fromStorageString(encryptedDataStr);

      entriesToPush.add({
        'id': id,
        'encrypted_data': encryptedDataStr,
        'nonce': blob.nonce.toBase64(),
        'created_at': localData['createdAt'],
        'updated_at': localData['updatedAt'],
        'is_deleted': localData['isDeleted'],
      });
      pushedIds.add(id);
    }

    if (entriesToPush.isNotEmpty) {
      await _syncBackend.pushEntries(entriesToPush);
      for (final id in pushedIds) {
        await HiveSetup.pendingSyncBox.delete(id);
      }
    }

    if (hardDeleteIds.isNotEmpty) {
      try {
        await _syncBackend.deleteEntries(hardDeleteIds);
      } on UnsupportedError {
        if (hardDeleteTombstones.isNotEmpty) {
          await _syncBackend.pushEntries(hardDeleteTombstones);
        }
      } on UnimplementedError {
        if (hardDeleteTombstones.isNotEmpty) {
          await _syncBackend.pushEntries(hardDeleteTombstones);
        }
      }
      for (final id in hardDeleteIds) {
        await HiveSetup.pendingSyncBox.delete(id);
      }
    }

    // Update last sync time using the server's max updated_at
    DateTime? effectiveLastSyncTime = lastSyncTime;
    if (maxRemoteUpdatedAt != null &&
        (lastSyncTime == null || maxRemoteUpdatedAt.isAfter(lastSyncTime))) {
      effectiveLastSyncTime = maxRemoteUpdatedAt;
      await HiveSetup.metaBox.put('last_sync_time', maxRemoteUpdatedAt.toIso8601String());
    }

    // Update autofill cache after sync
    await AutofillCacheService.writeCache();

    final result = SyncResult(
      pulledCount: pulledCount,
      pushedCount: entriesToPush.length,
      deletedCount: hardDeleteIds.length,
      decryptionFailureCount: decryptionFailureCount,
      lastSyncTime: effectiveLastSyncTime,
    );
    _lastSyncResult = result;
    return result;
  }
}
