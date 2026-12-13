import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../core/crypto/crypto_models.dart';
import '../../../core/crypto/crypto_service.dart';
import '../../../core/storage/hive_setup.dart';
import '../../../core/storage/vault_repository.dart';
import '../../vault/models/entry_type.dart';
import '../../vault/models/vault_entry.dart';
import '../../auth/providers/auth_provider.dart';
import '../../vault/providers/vault_provider.dart';
import '../../../core/sync/sync_provider.dart';

enum ImportConflictStrategy {
  skipDuplicates,
  keepNewest,
  overwrite,
}

class ImportResult {
  final int imported;
  final int updated;
  final int skipped;

  const ImportResult({
    this.imported = 0,
    this.updated = 0,
    this.skipped = 0,
  });

  int get totalProcessed => imported + updated + skipped;
}

final backupProvider = Provider((ref) => BackupService(ref));

class BackupService {
  final Ref _ref;

  BackupService(this._ref);

  Future<void> exportVault() async {
    final metaBox = HiveSetup.metaBox;
    final vaultBox = HiveSetup.vaultBox;

    final salt = metaBox.get('user_salt');
    final params = metaBox.get('argon2_params');
    final blob = metaBox.get('verification_blob');

    if (salt == null || blob == null) {
      throw Exception('No vault to export.');
    }

    final entries = [];
    for (final key in vaultBox.keys) {
      final data = vaultBox.get(key) as Map;
      entries.add(data);
    }

    final backupData = {
      'version': 1,
      'salt': salt,
      'argon2_params': params,
      'verification_blob': blob,
      'entries': entries,
    };

    final jsonString = jsonEncode(backupData);
    final fileName = 'vault-backup-${DateTime.now().toIso8601String().split('T')[0]}.encrypted.json';

    final bytes = utf8.encode(jsonString);
    await Share.shareXFiles(
      [
        XFile.fromData(
          Uint8List.fromList(bytes),
          name: fileName,
          mimeType: 'application/json',
        )
      ],
      subject: 'My Vault Backup',
    );
  }

  Future<ImportResult> importVault(
    String jsonString,
    String masterPassword, {
    ImportConflictStrategy conflictStrategy = ImportConflictStrategy.keepNewest,
  }) async {
    final backupData = jsonDecode(jsonString) as Map<String, dynamic>;

    if (backupData['version'] != 1) {
      throw Exception('Unsupported backup version.');
    }

    final saltStr = backupData['salt'] as String;
    final verificationBlobStr = backupData['verification_blob'] as String;
    final entriesData = backupData['entries'] as List;

    final salt = Salt.fromBase64(saltStr);
    final blob = EncryptedBlob.fromStorageString(verificationBlobStr);

    Argon2Params? argon2Params;
    final rawParams = backupData['argon2_params'];
    if (rawParams is Map) {
      final paramsMap = Map<String, dynamic>.from(rawParams);
      if (paramsMap['memory_kb'] is int &&
          paramsMap['iterations'] is int &&
          paramsMap['parallelism'] is int &&
          paramsMap['hash_length_bytes'] is int) {
        argon2Params = Argon2Params.fromJson(paramsMap);
      }
    }

    final cryptoService = _ref.read(cryptoServiceProvider);

    // Verify password
    final backupKey = await cryptoService.deriveKey(
      password: masterPassword,
      salt: salt,
      params: argon2Params,
    );
    final List<VaultEntry> importedEntries = [];
    try {
      try {
        final dec = await cryptoService.decrypt(blob, backupKey);
        try {
          if (utf8.decode(dec) != 'vault-verify') {
            throw Exception();
          }
        } finally {
          for (int i = 0; i < dec.length; i++) {
            dec[i] = 0;
          }
        }
      } catch (_) {
        throw Exception('Incorrect master password for this backup file.');
      }

      // Pass verification. Let's decrypt entries.
      for (final entryDataMap in entriesData) {
        final entryData = Map<String, dynamic>.from(entryDataMap as Map);
        final encryptedDataStr = entryData['encryptedData'] as String;
        final entryBlob = EncryptedBlob.fromStorageString(encryptedDataStr);

        try {
          final decryptedBytes = await cryptoService.decrypt(entryBlob, backupKey);
          try {
            final decryptedJson = jsonDecode(utf8.decode(decryptedBytes)) as Map<String, dynamic>;

            importedEntries.add(
              VaultEntry.fromDecryptedJson(
                decryptedJson,
                id: entryData['id'] as String,
                createdAt: DateTime.parse(entryData['createdAt'] as String),
                updatedAt: DateTime.parse(entryData['updatedAt'] as String),
                isDeleted: entryData['isDeleted'] == true,
                fallbackTitle: entryData['title'] as String?,
                fallbackTags: List<String>.from(entryData['tags'] ?? const []),
                fallbackIsFavorite: (entryData['isFavorite'] as bool?) ?? false,
              ),
            );
          } finally {
            for (int i = 0; i < decryptedBytes.length; i++) {
              decryptedBytes[i] = 0;
            }
          }
        } catch (e) {
          // Skip corrupted entries
        }
      }
    } finally {
      backupKey.clear();
    }

    // Now merge into current vault.
    // We use the current VaultRepository to save them. It will encrypt them with the current key.
    final currentKey = _ref.read(authProvider).encryptionKey;
    if (currentKey == null) {
      throw Exception("You must be logged in to import a backup.");
    }

    return _mergeAndSaveEntries(
      importedEntries,
      currentKey,
      conflictStrategy: conflictStrategy,
      forceTimestampBumpOnOverwrite: true,
    );
  }

  Future<ImportResult> importBitwardenJson(
    String jsonContent, {
    ImportConflictStrategy conflictStrategy = ImportConflictStrategy.keepNewest,
  }) async {
    final entries = parseBitwardenJson(jsonContent);
    final currentKey = _ref.read(authProvider).encryptionKey;
    if (currentKey == null) {
      throw Exception('You must be logged in to import entries.');
    }

    return _mergeAndSaveEntries(
      entries,
      currentKey,
      conflictStrategy: conflictStrategy,
    );
  }

  Future<ImportResult> importCsv(
    String csvContent, {
    ImportConflictStrategy conflictStrategy = ImportConflictStrategy.keepNewest,
  }) async {
    final entries = parseCsv(csvContent);
    final currentKey = _ref.read(authProvider).encryptionKey;
    if (currentKey == null) {
      throw Exception('You must be logged in to import entries.');
    }

    return _mergeAndSaveEntries(
      entries,
      currentKey,
      conflictStrategy: conflictStrategy,
    );
  }

  String exportPlaintextCsv(List<VaultEntry> entries) {
    final buffer = StringBuffer('name,url,username,password,notes');
    for (final entry in entries) {
      if (entry.isDeleted) continue;
      final effectivePassword =
          (entry.type == EntryType.wifi && entry.password.isEmpty)
              ? (entry.wifiPassword ?? '')
              : entry.password;
      buffer.write('\n');
      buffer.write([
        _escapeCsvField(entry.title),
        _escapeCsvField(entry.url ?? ''),
        _escapeCsvField(entry.username),
        _escapeCsvField(effectivePassword),
        _escapeCsvField(entry.notes ?? ''),
      ].join(','));
    }
    return buffer.toString();
  }

  List<VaultEntry> parseBitwardenJson(String jsonContent) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(jsonContent);
    } catch (e) {
      throw FormatException('Invalid Bitwarden JSON: $e');
    }
    if (decoded is! Map) {
      throw const FormatException('Invalid Bitwarden JSON: expected a JSON object.');
    }

    final root = Map<String, dynamic>.from(decoded);
    if (root['encrypted'] == true) {
      throw Exception(
        'Encrypted Bitwarden JSON exports are not supported. Please export as unencrypted JSON.',
      );
    }

    final rawItems = root['items'];
    if (rawItems is! List) {
      throw const FormatException('Invalid Bitwarden JSON: missing "items" list.');
    }

    final folderNamesById = <String, String>{};
    final rawFolders = root['folders'];
    if (rawFolders is List) {
      for (final folder in rawFolders) {
        if (folder is Map) {
          final id = folder['id'] as String?;
          final name = (folder['name'] as String?)?.trim();
          if (id != null && name != null && name.isNotEmpty) {
            folderNamesById[id] = name;
          }
        }
      }
    }

    const uuid = Uuid();
    final now = DateTime.now().toUtc();
    final entries = <VaultEntry>[];

    for (final rawItem in rawItems) {
      if (rawItem is! Map) continue;
      final item = Map<String, dynamic>.from(rawItem);

      final rawId = (item['id'] as String?)?.trim();
      final id = (rawId != null && rawId.isNotEmpty) ? rawId : uuid.v4();

      final bwType = item['type'] as int?;
      final EntryType entryType;
      switch (bwType) {
        case 2:
          entryType = EntryType.secureNote;
        case 3:
          entryType = EntryType.creditCard;
        case 4:
          entryType = EntryType.identity;
        case 1:
        default:
          entryType = EntryType.login;
      }

      final tags = <String>[];
      final folderId = item['folderId'] as String?;
      if (folderId != null && folderNamesById.containsKey(folderId)) {
        tags.add(folderNamesById[folderId]!);
      }

      final customFields = <CustomField>[];
      final rawFields = item['fields'];
      if (rawFields is List) {
        for (final f in rawFields) {
          if (f is Map) {
            final fieldName = (f['name'] as String?)?.trim() ?? '';
            final fieldValue = f['value']?.toString() ?? '';
            if (fieldName.isNotEmpty || fieldValue.isNotEmpty) {
              customFields.add(
                CustomField(
                  name: fieldName,
                  value: fieldValue,
                  isObscured: f['type'] == 1,
                ),
              );
            }
          }
        }
      }

      final passwordHistory = <PasswordHistoryItem>[];
      final rawHistory = item['passwordHistory'];
      if (rawHistory is List) {
        for (final h in rawHistory) {
          if (h is Map) {
            final pw = h['password'] as String?;
            if (pw != null && pw.isNotEmpty) {
              final usedAt = DateTime.tryParse(
                    (h['lastUsedDate'] as String?) ?? '',
                  )?.toUtc() ??
                  now;
              passwordHistory.add(
                PasswordHistoryItem(password: pw, changedAt: usedAt),
              );
            }
          }
        }
      }

      final createdAt =
          DateTime.tryParse((item['creationDate'] as String?) ?? '')?.toUtc() ??
              now;
      final updatedAt =
          DateTime.tryParse((item['revisionDate'] as String?) ?? '')?.toUtc() ??
              createdAt;

      String username = '';
      String password = '';
      String? url;
      String? totpSecret;
      String? cardNumber;
      String? cardholderName;
      String? expiryDate;
      String? cvv;
      String? bankName;
      String? identityTitle;
      String? identityFirstName;
      String? identityMiddleName;
      String? identityLastName;
      String? identityEmail;
      String? identityPhone;
      String? identityAddress1;
      String? identityAddress2;
      String? identityCity;
      String? identityState;
      String? identityPostalCode;
      String? identityCountry;
      String? identityCompany;
      String? identityPassportNumber;
      String? identityNationalId;
      String? identityLicenseNumber;

      final login = item['login'];
      if (login is Map) {
        username = (login['username'] as String?) ?? '';
        password = (login['password'] as String?) ?? '';
        totpSecret = _extractTotpSecret(login['totp'] as String?);
        final uris = login['uris'];
        if (uris is List) {
          for (final u in uris) {
            if (u is Map) {
              final uriStr = (u['uri'] as String?)?.trim();
              if (uriStr != null && uriStr.isNotEmpty) {
                url = uriStr;
                break;
              }
            }
          }
        }
      }

      final card = item['card'];
      if (card is Map) {
        cardholderName = card['cardholderName'] as String?;
        cardNumber = card['number'] as String?;
        cvv = card['code'] as String?;
        bankName = card['brand'] as String?;
        expiryDate = _formatBitwardenExpiry(
          card['expMonth']?.toString(),
          card['expYear']?.toString(),
        );
      }

      final identity = item['identity'];
      if (identity is Map) {
        identityTitle = identity['title'] as String?;
        identityFirstName = identity['firstName'] as String?;
        identityMiddleName = identity['middleName'] as String?;
        identityLastName = identity['lastName'] as String?;
        identityEmail = identity['email'] as String?;
        identityPhone = identity['phone'] as String?;
        identityAddress1 = identity['address1'] as String?;
        identityAddress2 = identity['address2'] as String?;
        identityCity = identity['city'] as String?;
        identityState = identity['state'] as String?;
        identityPostalCode = identity['postalCode'] as String?;
        identityCountry = identity['country'] as String?;
        identityCompany = identity['company'] as String?;
        identityPassportNumber = identity['passportNumber'] as String?;
        identityNationalId = identity['ssn'] as String?;
        identityLicenseNumber = identity['licenseNumber'] as String?;
        if (username.isEmpty) {
          username = (identity['username'] as String?) ?? '';
        }
      }

      final title = ((item['name'] as String?) ?? '').trim();
      final fallbackTitle = title.isNotEmpty
          ? title
          : (url != null && url.isNotEmpty ? _hostOrValue(url) : 'Untitled');

      entries.add(
        VaultEntry(
          id: id,
          type: entryType,
          title: fallbackTitle,
          username: username,
          password: password,
          url: url,
          notes: item['notes'] as String?,
          totpSecret: totpSecret,
          cardNumber: cardNumber,
          cardholderName: cardholderName,
          expiryDate: expiryDate,
          cvv: cvv,
          bankName: bankName,
          identityTitle: identityTitle,
          identityFirstName: identityFirstName,
          identityMiddleName: identityMiddleName,
          identityLastName: identityLastName,
          identityEmail: identityEmail,
          identityPhone: identityPhone,
          identityAddress1: identityAddress1,
          identityAddress2: identityAddress2,
          identityCity: identityCity,
          identityState: identityState,
          identityPostalCode: identityPostalCode,
          identityCountry: identityCountry,
          identityPassportNumber: identityPassportNumber,
          identityNationalId: identityNationalId,
          identityLicenseNumber: identityLicenseNumber,
          tags: tags,
          passwordHistory: passwordHistory,
          customFields: customFields,
          createdAt: createdAt,
          updatedAt: updatedAt,
          isDeleted: item['deletedDate'] != null,
          isFavorite: item['favorite'] == true,
        ),
      );
    }

    return entries;
  }

  List<VaultEntry> parseCsv(String csvContent) {
    final rows = _parseRfc4180Csv(csvContent);
    if (rows.isEmpty) {
      throw const FormatException('CSV content is empty.');
    }

    final headerRow = rows.first.map((h) => h.trim().toLowerCase()).toList();
    int? findCol(List<String> aliases) {
      for (final alias in aliases) {
        final idx = headerRow.indexOf(alias);
        if (idx != -1) return idx;
      }
      return null;
    }

    final titleCol = findCol(['name', 'title', 'account']);
    final urlCol = findCol(['url', 'login_uri', 'website', 'uri']);
    final usernameCol = findCol(['username', 'login_username', 'user', 'login', 'email']);
    final passwordCol = findCol(['password', 'login_password', 'pass']);
    final notesCol = findCol(['notes', 'note', 'extra', 'comments']);
    final totpCol = findCol(['totp', 'login_totp']);
    final tagsCol = findCol(['grouping', 'folder', 'tags', 'group']);
    final favoriteCol = findCol(['favorite', 'fav']);
    final typeCol = findCol(['type']);

    if (titleCol == null &&
        urlCol == null &&
        usernameCol == null &&
        passwordCol == null &&
        notesCol == null) {
      throw const FormatException(
        'CSV header must include at least one recognized column (name, title, url, username, password, or notes).',
      );
    }

    String cell(List<String> row, int? idx) {
      if (idx == null || idx < 0 || idx >= row.length) return '';
      return row[idx];
    }

    const uuid = Uuid();
    final now = DateTime.now().toUtc();
    final entries = <VaultEntry>[];

    for (int r = 1; r < rows.length; r++) {
      final row = rows[r];
      final rawTitle = cell(row, titleCol).trim();
      final rawUrl = cell(row, urlCol).trim();
      final username = cell(row, usernameCol).trim();
      final password = cell(row, passwordCol);
      final rawNotes = cell(row, notesCol);
      final rawTotp = cell(row, totpCol);
      final rawTags = cell(row, tagsCol).trim();
      final rawFav = cell(row, favoriteCol).trim().toLowerCase();
      final rawType = cell(row, typeCol).trim().toLowerCase();

      if (rawTitle.isEmpty &&
          rawUrl.isEmpty &&
          username.isEmpty &&
          password.isEmpty &&
          rawNotes.trim().isEmpty) {
        continue;
      }

      final title = rawTitle.isNotEmpty
          ? rawTitle
          : (rawUrl.isNotEmpty ? _hostOrValue(rawUrl) : 'Untitled');

      final EntryType entryType;
      if (rawType == 'note' || rawType == 'securenote' || rawType == 'secure_note') {
        entryType = EntryType.secureNote;
      } else {
        entryType = EntryType.login;
      }

      final tags = rawTags.isEmpty
          ? const <String>[]
          : rawTags
              .split(RegExp(r'[;,]'))
              .map((t) => t.trim())
              .where((t) => t.isNotEmpty)
              .toList();

      final isFavorite = rawFav == '1' || rawFav == 'true' || rawFav == 'yes';

      entries.add(
        VaultEntry(
          id: uuid.v4(),
          type: entryType,
          title: title,
          username: username,
          password: password,
          url: rawUrl.isEmpty ? null : rawUrl,
          notes: rawNotes.isEmpty ? null : rawNotes,
          totpSecret: _extractTotpSecret(rawTotp),
          tags: tags,
          createdAt: now,
          updatedAt: now,
          isFavorite: isFavorite,
        ),
      );
    }

    return entries;
  }

  Future<ImportResult> _mergeAndSaveEntries(
    List<VaultEntry> importedEntries,
    EncryptionKey currentKey, {
    required ImportConflictStrategy conflictStrategy,
    bool forceTimestampBumpOnOverwrite = false,
  }) async {
    final vaultRepository = _ref.read(vaultRepositoryProvider);
    final existingEntries = await vaultRepository.getAllEntries(currentKey);

    final byId = <String, VaultEntry>{};
    final byLogicalKey = <String, VaultEntry>{};
    final byUrlUser = <String, VaultEntry>{};

    void indexEntry(VaultEntry entry) {
      byId[entry.id] = entry;
      if (!entry.isDeleted) {
        final lKey = _logicalKey(entry);
        if (lKey != null) {
          byLogicalKey[lKey] = entry;
        }
        final uKey = _urlUserKey(entry);
        if (uKey != null) {
          byUrlUser[uKey] = entry;
        }
      }
    }

    for (final existing in existingEntries) {
      indexEntry(existing);
    }

    int imported = 0;
    int updated = 0;
    int skipped = 0;

    for (final importedEntry in importedEntries) {
      VaultEntry? existing = byId[importedEntry.id];
      if (existing == null) {
        final lKey = _logicalKey(importedEntry);
        if (lKey != null) {
          existing = byLogicalKey[lKey];
        }
      }
      if (existing == null) {
        final uKey = _urlUserKey(importedEntry);
        if (uKey != null) {
          existing = byUrlUser[uKey];
        }
      }

      if (existing == null) {
        final toSave = (forceTimestampBumpOnOverwrite &&
                conflictStrategy == ImportConflictStrategy.overwrite)
            ? importedEntry.copyWith(
                updatedAt: DateTime.now().toUtc().add(const Duration(milliseconds: 1)),
              )
            : importedEntry;
        await vaultRepository.saveEntry(toSave, currentKey);
        indexEntry(toSave);
        imported++;
        continue;
      }

      switch (conflictStrategy) {
        case ImportConflictStrategy.skipDuplicates:
          skipped++;
          break;
        case ImportConflictStrategy.keepNewest:
          if (importedEntry.updatedAt.isAfter(existing.updatedAt)) {
            final toSave = importedEntry.copyWith(
              id: existing.id,
              createdAt: existing.createdAt,
            );
            await vaultRepository.saveEntry(toSave, currentKey);
            indexEntry(toSave);
            updated++;
          } else {
            skipped++;
          }
          break;
        case ImportConflictStrategy.overwrite:
          final toSave = importedEntry.copyWith(
            id: existing.id,
            createdAt: existing.createdAt,
            updatedAt: _nextUpdatedAt(existing.updatedAt),
          );
          await vaultRepository.saveEntry(toSave, currentKey);
          indexEntry(toSave);
          updated++;
          break;
      }
    }

    if (imported > 0 || updated > 0) {
      // Refresh the vault list in the UI and trigger sync to push restored entries
      _ref.invalidate(vaultProvider);
      _ref.read(syncProvider.notifier).triggerSync();
    }

    return ImportResult(
      imported: imported,
      updated: updated,
      skipped: skipped,
    );
  }

  static DateTime _nextUpdatedAt(DateTime existingUpdatedAt) {
    final now = DateTime.now().toUtc().add(const Duration(milliseconds: 1));
    if (!now.isAfter(existingUpdatedAt)) {
      return existingUpdatedAt.add(const Duration(milliseconds: 1));
    }
    return now;
  }

  static String? _logicalKey(VaultEntry entry) {
    final title = entry.title.trim().toLowerCase();
    if (title.isEmpty) return null;
    final username = entry.username.trim().toLowerCase();
    return '${entry.type.name}\u0000$title\u0000$username';
  }

  static String? _urlUserKey(VaultEntry entry) {
    if (entry.type != EntryType.login) return null;
    final username = entry.username.trim().toLowerCase();
    final normalizedUrl = _normalizeUrl(entry.url);
    if (username.isEmpty || normalizedUrl.isEmpty) return null;
    return '$normalizedUrl\u0000$username';
  }

  static String _normalizeUrl(String? rawUrl) {
    if (rawUrl == null) return '';
    final trimmed = rawUrl.trim().toLowerCase();
    if (trimmed.isEmpty) return '';
    final uri = Uri.tryParse(trimmed.contains('://') ? trimmed : 'https://$trimmed');
    if (uri != null && uri.host.isNotEmpty) {
      var host = uri.host;
      if (host.startsWith('www.')) {
        host = host.substring(4);
      }
      return host;
    }
    return trimmed.replaceAll(RegExp(r'/+$'), '');
  }

  static String _hostOrValue(String rawUrl) {
    final normalized = _normalizeUrl(rawUrl);
    return normalized.isNotEmpty ? normalized : rawUrl.trim();
  }

  static String? _extractTotpSecret(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.toLowerCase().startsWith('otpauth://')) {
      final uri = Uri.tryParse(trimmed);
      final secret = uri?.queryParameters['secret']?.trim();
      if (secret != null && secret.isNotEmpty) {
        return secret;
      }
    }
    return trimmed;
  }

  static String? _formatBitwardenExpiry(String? monthRaw, String? yearRaw) {
    final month = (monthRaw ?? '').trim();
    final year = (yearRaw ?? '').trim();
    if (month.isEmpty && year.isEmpty) return null;
    final paddedMonth = month.isNotEmpty ? month.padLeft(2, '0') : '';
    final shortYear = year.length == 4 ? year.substring(2) : year;
    if (paddedMonth.isNotEmpty && shortYear.isNotEmpty) {
      return '$paddedMonth/$shortYear';
    }
    return paddedMonth.isNotEmpty ? paddedMonth : shortYear;
  }

  static String _escapeCsvField(String value) {
    final needsQuotes = value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r') ||
        value.startsWith(' ') ||
        value.endsWith(' ');
    if (!needsQuotes) return value;
    return '"${value.replaceAll('"', '""')}"';
  }

  static List<List<String>> _parseRfc4180Csv(String content) {
    var input = content;
    if (input.startsWith('\uFEFF')) {
      input = input.substring(1);
    }
    if (input.trim().isEmpty) return const [];

    final rows = <List<String>>[];
    var currentRow = <String>[];
    final field = StringBuffer();
    var inQuotes = false;

    for (int i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else {
        if (ch == '"' && field.isEmpty) {
          inQuotes = true;
        } else if (ch == ',') {
          currentRow.add(field.toString());
          field.clear();
        } else if (ch == '\r' || ch == '\n') {
          if (ch == '\r' && i + 1 < input.length && input[i + 1] == '\n') {
            i++;
          }
          currentRow.add(field.toString());
          field.clear();
          if (!(currentRow.length == 1 && currentRow.first.trim().isEmpty)) {
            rows.add(currentRow);
          }
          currentRow = <String>[];
        } else {
          field.write(ch);
        }
      }
    }

    if (inQuotes) {
      throw const FormatException('Malformed CSV: unterminated quoted field.');
    }

    if (field.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(field.toString());
      if (!(currentRow.length == 1 && currentRow.first.trim().isEmpty)) {
        rows.add(currentRow);
      }
    }

    return rows;
  }
}
