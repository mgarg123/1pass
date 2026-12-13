import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';
import 'hive_setup.dart';
import 'vault_repository.dart';
import '../crypto/crypto_service.dart';
import '../crypto/crypto_models.dart';
import '../../features/vault/models/vault_entry.dart';
import 'syncing_vault_repository.dart';
import '../config/storage_mode.dart';

/// Writes a JSON cache of vault entries for the native Android autofill service.
/// This replaces the fragile approach of parsing Hive's binary format from Kotlin.
/// The cache file is written to the app's files directory at a known path.
class AutofillCacheService {
  static const String _cacheFileName = 'autofill_cache.json';
  static const String _pendingSavesFileName = 'autofill_pending_saves.json';

  /// Writes the current vault entries to the JSON cache file.
  /// Should be called after any save, delete, or sync operation.
  static Future<void> writeCache({
    @visibleForTesting Future<Directory> Function()? getSupportDirectory,
    @visibleForTesting Future<Directory> Function()? getDocumentsDirectory,
    @visibleForTesting bool? isAndroidOverride,
  }) async {
    final isAndroid = isAndroidOverride ?? Platform.isAndroid;
    if (!isAndroid) return;

    try {
      final box = HiveSetup.vaultBox;
      final entries = <Map<String, dynamic>>[];

      for (final key in box.keys) {
        final data = box.get(key) as Map?;
        if (data == null) continue;

        final isDeleted = data['isDeleted'] == true;
        if (isDeleted) continue;

        // Minimize plaintext metadata at rest: title, username, password, and url
        // live inside encryptedData and are decrypted only after biometric auth.
        entries.add({
          'id': data['id'] as String? ?? '',
          'encryptedData': data['encryptedData'] as String? ?? '',
        });
      }

      final cacheData = {
        'version': 2,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
        'entries': entries,
      };

      final dir = await (getSupportDirectory ?? getApplicationSupportDirectory)();
      final file = File('${dir.path}/$_cacheFileName');

      // Write atomically: write to temp file then rename
      final tempFile = File('${dir.path}/.$_cacheFileName.tmp');
      await tempFile.writeAsString(jsonEncode(cacheData), flush: true);
      await tempFile.rename(file.path);

      // Remove any legacy cache file previously stored in documents directory
      try {
        final legacyDir =
            await (getDocumentsDirectory ?? getApplicationDocumentsDirectory)();
        if (legacyDir.path != dir.path) {
          final legacyFile = File('${legacyDir.path}/$_cacheFileName');
          if (await legacyFile.exists()) {
            await legacyFile.delete();
          }
        }
      } catch (_) {
        // Ignore legacy cleanup failures
      }

      debugPrint('AutofillCacheService: wrote ${entries.length} entries to cache');
    } catch (e) {
      debugPrint('AutofillCacheService: failed to write cache: $e');
    }
  }

  /// Processes pending save requests queued by SaveAuthActivity.
  /// Called on app startup/resume to handle credentials saved while the main
  /// Flutter engine wasn't running.
  static Future<int> processPendingSaves({
    VaultRepository? repository,
    @visibleForTesting Future<Directory> Function()? getSupportDirectory,
    @visibleForTesting Future<Directory> Function()? getDocumentsDirectory,
    @visibleForTesting Future<String?> Function()? readBiometricKey,
    @visibleForTesting bool? isAndroidOverride,
    @visibleForTesting bool? queuePendingSync,
  }) async {
    final isAndroid = isAndroidOverride ?? Platform.isAndroid;
    if (!isAndroid) return 0;

    try {
      final dir = await (getSupportDirectory ?? getApplicationSupportDirectory)();
      final file = File('${dir.path}/$_pendingSavesFileName');

      if (!await file.exists()) return 0;

      final content = await file.readAsString();
      final List<dynamic> pendingSaves = jsonDecode(content);

      if (pendingSaves.isEmpty) {
        await file.delete();
        return 0;
      }

      // Get encryption key
      final keyBase64 = await (readBiometricKey ??
          () => const FlutterSecureStorage().read(key: 'biometric_derived_key'))();
      if (keyBase64 == null) {
        debugPrint('AutofillCacheService: No key found, skipping pending saves');
        return 0;
      }

      final keyBytes = base64Decode(keyBase64);
      final encryptionKey = EncryptionKey(keyBytes);
      try {
        final cryptoService = CryptoService();
        final VaultRepository repo = repository ?? HiveVaultRepository(cryptoService);
        final bool shouldQueueSync = queuePendingSync ??
            (repo is! SyncingVaultRepository && _isSyncModeConfigured());
        final existingEntries = List<VaultEntry>.from(
          await repo.getAllEntries(encryptionKey),
        );
        int processed = 0;

        for (final save in pendingSaves) {
          try {
            final type = save['type'] as String? ?? 'password';
            final domain = save['domain'] as String? ?? '';
            final username = save['username'] as String? ?? '';
            final password = save['password'] as String? ?? '';

            final userHandle = save['userHandle'] as String? ?? '';
            final credentialId = save['credentialId'] as String? ?? '';
            final privateKey = save['privateKey'] as String? ?? '';

            if (domain.isEmpty && (username.isEmpty || password.isEmpty) && type != 'passkey') {
              continue;
            }

            // Fuzzy match against existing entries
            int matchIndex = -1;
            for (int i = 0; i < existingEntries.length; i++) {
              final entry = existingEntries[i];
              final t = domain.toLowerCase();
              final url = entry.url?.toLowerCase() ?? '';
              final title = entry.title.toLowerCase();

              bool isMatch = false;
              if (t.isNotEmpty && (url.contains(t) || t.contains(url) || title.contains(t) || t.contains(title))) {
                isMatch = true;
              } else if (t.isNotEmpty && url.isNotEmpty) {
                final cleanU = url.replaceAll('https://', '').replaceAll('http://', '').replaceAll('www.', '').split('/')[0];
                if (t.contains(cleanU) || cleanU.contains(t)) {
                  isMatch = true;
                }
              }

              if (isMatch && entry.username == username) {
                matchIndex = i;
                break;
              }
            }

            VaultEntry? entryToSave;
            if (matchIndex >= 0) {
              final match = existingEntries[matchIndex];
              var updatedEntry = match;
              bool changed = false;
              if (type == 'password' && match.password != password) {
                updatedEntry = updatedEntry.copyWith(password: password);
                changed = true;
              } else if (type == 'passkey' && credentialId.isNotEmpty) {
                updatedEntry = updatedEntry.copyWith(
                  passkeyRelyingPartyId: domain,
                  passkeyUserHandle: userHandle,
                  passkeyPublicKey: '', // not strictly needed in Vault
                  passkeyPrivateKey: privateKey,
                );
                changed = true;
              }
              if (changed) {
                updatedEntry = updatedEntry.copyWith(updatedAt: DateTime.now().toUtc());
                existingEntries[matchIndex] = updatedEntry;
                entryToSave = updatedEntry;
              }
            } else {
              // Create new entry
              var newEntry = VaultEntry(
                id: const Uuid().v4(),
                title: domain.isNotEmpty ? domain : (type == 'passkey' ? 'Passkey' : 'Saved Credential'),
                username: username,
                password: password,
                url: domain,
                notes: '',
                tags: const [],
                createdAt: DateTime.now().toUtc(),
                updatedAt: DateTime.now().toUtc(),
              );
              if (type == 'passkey' && credentialId.isNotEmpty) {
                newEntry = newEntry.copyWith(
                  passkeyRelyingPartyId: domain,
                  passkeyUserHandle: userHandle,
                  passkeyPublicKey: '',
                  passkeyPrivateKey: privateKey,
                );
              }
              existingEntries.add(newEntry);
              entryToSave = newEntry;
            }

            if (entryToSave != null) {
              await repo.saveEntry(entryToSave, encryptionKey);
              if (shouldQueueSync) {
                await HiveSetup.pendingSyncBox.put(entryToSave.id, true);
              }
              processed++;
            }
          } catch (e) {
            debugPrint('AutofillCacheService: failed to process save: $e');
          }
        }

        // Delete pending file after processing
        await file.delete();
        debugPrint('AutofillCacheService: processed $processed pending saves');

        // Refresh the autofill cache with updated entries
        if (processed > 0) {
          await writeCache(
            getSupportDirectory: getSupportDirectory,
            getDocumentsDirectory: getDocumentsDirectory,
            isAndroidOverride: isAndroid,
          );
        }
        return processed;
      } finally {
        encryptionKey.clear();
      }
    } catch (e) {
      debugPrint('AutofillCacheService: failed to process pending saves: $e');
      return 0;
    }
  }

  static bool _isSyncModeConfigured() {
    try {
      final config = StorageModeConfig.load();
      return config != null && !config.isLocal;
    } catch (_) {
      return false;
    }
  }

  /// Deletes the cache file (e.g. on logout or vault clear).
  static Future<void> clearCache({
    @visibleForTesting Future<Directory> Function()? getSupportDirectory,
    @visibleForTesting Future<Directory> Function()? getDocumentsDirectory,
    @visibleForTesting bool? isAndroidOverride,
  }) async {
    final isAndroid = isAndroidOverride ?? Platform.isAndroid;
    if (!isAndroid) return;

    try {
      final dir = await (getSupportDirectory ?? getApplicationSupportDirectory)();
      final file = File('${dir.path}/$_cacheFileName');
      if (await file.exists()) {
        await file.delete();
      }

      try {
        final legacyDir =
            await (getDocumentsDirectory ?? getApplicationDocumentsDirectory)();
        if (legacyDir.path != dir.path) {
          final legacyFile = File('${legacyDir.path}/$_cacheFileName');
          if (await legacyFile.exists()) {
            await legacyFile.delete();
          }
        }
      } catch (_) {
        // Ignore legacy cleanup failures
      }
    } catch (e) {
      debugPrint('AutofillCacheService: failed to clear cache: $e');
    }
  }
}
