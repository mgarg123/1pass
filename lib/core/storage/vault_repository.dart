import 'dart:convert';
import 'dart:typed_data';
import '../../features/vault/models/vault_entry.dart';
import '../crypto/crypto_models.dart';
import '../crypto/crypto_service.dart';
import 'hive_setup.dart';
import 'autofill_cache_service.dart';

class LocalUserMeta {
  final Salt salt;
  final Argon2Params? argon2Params;
  final String? verificationBlob;
  final Salt? recoverySalt;
  final String? recoveryBlob;

  LocalUserMeta({
    required this.salt,
    this.argon2Params,
    this.verificationBlob,
    this.recoverySalt,
    this.recoveryBlob,
  });
}

abstract class VaultRepository {
  Future<List<VaultEntry>> getAllEntries(EncryptionKey key);
  Future<void> saveEntry(VaultEntry entry, EncryptionKey key);
  Future<void> deleteEntry(String id);
  Future<void> hardDeleteEntry(String id);
  Future<void> saveMeta(
    Salt salt,
    Argon2Params params,
    String verificationBlob, {
    Salt? recoverySalt,
    String? recoveryBlob,
  });
  Future<LocalUserMeta?> getMeta();
  Future<void> clearVault();
}

class HiveVaultRepository implements VaultRepository {
  final CryptoService _cryptoService;

  HiveVaultRepository(this._cryptoService);

  @override
  Future<List<VaultEntry>> getAllEntries(EncryptionKey key) async {
    final box = HiveSetup.vaultBox;
    final entries = <VaultEntry>[];
    bool migratedAny = false;

    for (final keyInBox in box.keys.toList()) {
      final data = box.get(keyInBox) as Map;

      final encryptedDataStr = data['encryptedData'] as String;
      final blob = EncryptedBlob.fromStorageString(encryptedDataStr);

      final decryptedBytes = await _cryptoService.decrypt(blob, key);
      final VaultEntry entry;
      final bool needsReEncrypt;
      try {
        final decryptedJson = jsonDecode(utf8.decode(decryptedBytes)) as Map<String, dynamic>;

        needsReEncrypt = decryptedJson['title'] == null ||
            decryptedJson['tags'] == null ||
            decryptedJson['type'] == null ||
            decryptedJson['isFavorite'] == null;

        entry = VaultEntry.fromDecryptedJson(
          decryptedJson,
          id: data['id'] as String,
          createdAt: DateTime.parse(data['createdAt'] as String),
          updatedAt: DateTime.parse(data['updatedAt'] as String),
          isDeleted: data['isDeleted'] == true,
          fallbackTitle: data['title'] as String?,
          fallbackTags: List<String>.from(data['tags'] ?? const []),
          fallbackIsFavorite: (data['isFavorite'] as bool?) ?? false,
        );
      } finally {
        for (int i = 0; i < decryptedBytes.length; i++) {
          decryptedBytes[i] = 0;
        }
      }

      final hasPlaintextMeta = data.containsKey('title') ||
          data.containsKey('tags') ||
          data.containsKey('type') ||
          data.containsKey('isFavorite');

      if (hasPlaintextMeta || needsReEncrypt) {
        String updatedEncryptedDataStr = encryptedDataStr;
        if (needsReEncrypt) {
          final payloadBytes = Uint8List.fromList(utf8.encode(entry.sensitivePayload));
          try {
            final reEncryptedBlob = await _cryptoService.encrypt(payloadBytes, key);
            updatedEncryptedDataStr = reEncryptedBlob.toStorageString();
          } finally {
            for (int i = 0; i < payloadBytes.length; i++) {
              payloadBytes[i] = 0;
            }
          }
        }

        await box.put(keyInBox, {
          'id': data['id'],
          'createdAt': data['createdAt'],
          'updatedAt': data['updatedAt'],
          'isDeleted': data['isDeleted'] == true,
          'encryptedData': updatedEncryptedDataStr,
        });
        migratedAny = true;
      }

      entries.add(entry);
    }

    if (migratedAny) {
      await AutofillCacheService.writeCache();
    }

    return entries;
  }

  @override
  Future<void> saveEntry(VaultEntry entry, EncryptionKey key) async {
    final box = HiveSetup.vaultBox;
    
    final payloadString = entry.sensitivePayload;
    final payloadBytes = Uint8List.fromList(utf8.encode(payloadString));
    final EncryptedBlob blob;
    try {
      blob = await _cryptoService.encrypt(payloadBytes, key);
    } finally {
      for (int i = 0; i < payloadBytes.length; i++) {
        payloadBytes[i] = 0;
      }
    }

    final data = {
      'id': entry.id,
      'createdAt': entry.createdAt.toIso8601String(),
      'updatedAt': entry.updatedAt.toIso8601String(),
      'isDeleted': entry.isDeleted,
      'encryptedData': blob.toStorageString(),
    };

    await box.put(entry.id, data);
    // Update autofill cache for native Android autofill service
    await AutofillCacheService.writeCache();
  }

  @override
  Future<void> deleteEntry(String id) async {
    final box = HiveSetup.vaultBox;
    final data = box.get(id);
    if (data != null) {
      final updatedData = Map<dynamic, dynamic>.from(data as Map);
      updatedData['isDeleted'] = true;
      
      final currentUpdatedAt = DateTime.parse(data['updatedAt'] as String);
      DateTime newUpdatedAt = DateTime.now().toUtc();
      if (!newUpdatedAt.isAfter(currentUpdatedAt)) {
        newUpdatedAt = currentUpdatedAt.add(const Duration(milliseconds: 1));
      }
      updatedData['updatedAt'] = newUpdatedAt.toIso8601String();
      
      await box.put(id, updatedData);
      // Update autofill cache for native Android autofill service
      await AutofillCacheService.writeCache();
    }
  }

  @override
  Future<void> hardDeleteEntry(String id) async {
    final box = HiveSetup.vaultBox;
    await box.delete(id);
    await AutofillCacheService.writeCache();
  }

  @override
  Future<void> saveMeta(
    Salt salt,
    Argon2Params params,
    String verificationBlob, {
    Salt? recoverySalt,
    String? recoveryBlob,
  }) async {
    await HiveSetup.metaBox.put('user_salt', salt.toBase64());
    await HiveSetup.metaBox.put('argon2_params', params.toJson());
    await HiveSetup.metaBox.put('verification_blob', verificationBlob);
    if (recoverySalt != null) {
      await HiveSetup.metaBox.put('recovery_salt', recoverySalt.toBase64());
    }
    if (recoveryBlob != null) {
      await HiveSetup.metaBox.put('recovery_blob', recoveryBlob);
    }
  }

  @override
  Future<LocalUserMeta?> getMeta() async {
    final saltStr = HiveSetup.metaBox.get('user_salt') as String?;
    if (saltStr == null) return null;
    
    final paramsJson = HiveSetup.metaBox.get('argon2_params') as Map?;
    final verificationBlob = HiveSetup.metaBox.get('verification_blob') as String?;
    final recoverySaltStr = HiveSetup.metaBox.get('recovery_salt') as String?;
    final recoveryBlob = HiveSetup.metaBox.get('recovery_blob') as String?;

    return LocalUserMeta(
      salt: Salt.fromBase64(saltStr),
      argon2Params: paramsJson != null ? Argon2Params.fromJson(Map<String, dynamic>.from(paramsJson)) : null,
      verificationBlob: verificationBlob,
      recoverySalt: recoverySaltStr != null ? Salt.fromBase64(recoverySaltStr) : null,
      recoveryBlob: recoveryBlob,
    );
  }

  @override
  Future<void> clearVault() async {
    await HiveSetup.vaultBox.clear();
    await HiveSetup.metaBox.clear();
    // Clear autofill cache on vault reset
    await AutofillCacheService.clearCache();
  }
}
