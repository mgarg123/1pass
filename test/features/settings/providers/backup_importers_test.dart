import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_pass/core/crypto/crypto_models.dart';
import 'package:one_pass/core/crypto/crypto_service.dart';
import 'package:one_pass/core/storage/vault_repository.dart';
import 'package:one_pass/core/sync/sync_provider.dart';
import 'package:one_pass/features/auth/providers/auth_provider.dart';
import 'package:one_pass/features/settings/providers/backup_provider.dart';
import 'package:one_pass/features/vault/models/entry_type.dart';
import 'package:one_pass/features/vault/models/vault_entry.dart';
import 'package:one_pass/features/vault/providers/vault_provider.dart';

class _FakeVaultRepository implements VaultRepository {
  final Map<String, VaultEntry> store = {};
  int saveEntryCalls = 0;

  _FakeVaultRepository([List<VaultEntry> initial = const []]) {
    for (final entry in initial) {
      store[entry.id] = entry;
    }
  }

  @override
  Future<List<VaultEntry>> getAllEntries(EncryptionKey key) async {
    return store.values.toList();
  }

  @override
  Future<void> saveEntry(VaultEntry entry, EncryptionKey key) async {
    saveEntryCalls++;
    store[entry.id] = entry;
  }

  @override
  Future<void> deleteEntry(String id) async {
    final existing = store[id];
    if (existing != null) {
      store[id] = existing.copyWith(isDeleted: true, updatedAt: DateTime.now().toUtc());
    }
  }

  @override
  Future<void> hardDeleteEntry(String id) async {
    store.remove(id);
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
    store.clear();
  }
}

class _FakeAuthNotifier extends AuthNotifier {
  final EncryptionKey? _key;
  _FakeAuthNotifier(this._key);

  @override
  AuthState build() => AuthState(encryptionKey: _key);
}

class _FakeSyncNotifier extends SyncNotifier {
  int triggerSyncCalls = 0;

  @override
  SyncState build() => SyncState.disabled;

  @override
  Future<void> triggerSync() async {
    triggerSyncCalls++;
  }
}

class _FakeVaultNotifier extends VaultNotifier {
  @override
  Future<List<VaultEntry>> build() async => const [];
}

VaultEntry _makeEntry({
  required String id,
  EntryType type = EntryType.login,
  required String title,
  String username = 'user@example.com',
  String password = 'Password#123',
  String? url = 'https://example.com',
  String? notes,
  DateTime? createdAt,
  DateTime? updatedAt,
  bool isDeleted = false,
}) {
  final base = DateTime.utc(2025, 1, 1);
  return VaultEntry(
    id: id,
    type: type,
    title: title,
    username: username,
    password: password,
    url: url,
    notes: notes,
    tags: const [],
    createdAt: createdAt ?? base,
    updatedAt: updatedAt ?? base,
    isDeleted: isDeleted,
  );
}

Future<String> _buildEncryptedBackupJson({
  required CryptoService cryptoService,
  required String masterPassword,
  required List<VaultEntry> entries,
}) async {
  final salt = await cryptoService.generateSalt();
  const params = Argon2Params(
    memoryKB: 64,
    iterations: 1,
    parallelism: 1,
    hashLengthBytes: 32,
  );
  final key = await cryptoService.deriveKey(
    password: masterPassword,
    salt: salt,
    params: params,
  );
  try {
    final verificationBlob = await cryptoService.encrypt(
      Uint8List.fromList(utf8.encode('vault-verify')),
      key,
    );

    final encodedEntries = <Map<String, dynamic>>[];
    for (final entry in entries) {
      final blob = await cryptoService.encrypt(
        Uint8List.fromList(utf8.encode(entry.sensitivePayload)),
        key,
      );
      encodedEntries.add({
        'id': entry.id,
        'createdAt': entry.createdAt.toIso8601String(),
        'updatedAt': entry.updatedAt.toIso8601String(),
        'isDeleted': entry.isDeleted,
        'encryptedData': blob.toStorageString(),
      });
    }

    return jsonEncode({
      'version': 1,
      'salt': salt.toBase64(),
      'argon2_params': params.toJson(),
      'verification_blob': verificationBlob.toStorageString(),
      'entries': encodedEntries,
    });
  } finally {
    key.clear();
  }
}

ProviderContainer _createContainer({
  required _FakeVaultRepository repo,
  required _FakeSyncNotifier syncNotifier,
  EncryptionKey? key,
}) {
  return ProviderContainer(
    overrides: [
      authProvider.overrideWith(() => _FakeAuthNotifier(key)),
      vaultRepositoryProvider.overrideWithValue(repo),
      syncProvider.overrideWith(() => syncNotifier),
      vaultProvider.overrideWith(_FakeVaultNotifier.new),
    ],
  );
}

void main() {
  group('BackupService.importVault conflict resolution', () {
    late CryptoService cryptoService;
    late EncryptionKey currentKey;

    setUp(() {
      cryptoService = CryptoService();
      currentKey = EncryptionKey(Uint8List.fromList(List<int>.generate(32, (i) => i + 1)));
    });

    test('skipDuplicates keeps existing entry even when backup is newer', () async {
      final tOld = DateTime.utc(2025, 1, 1);
      final tNew = DateTime.utc(2025, 2, 1);

      final repo = _FakeVaultRepository([
        _makeEntry(id: 'entry-1', title: 'GitHub', password: 'local-password', updatedAt: tOld),
      ]);
      final sync = _FakeSyncNotifier();
      final container = _createContainer(repo: repo, syncNotifier: sync, key: currentKey);
      addTearDown(container.dispose);

      final backupJson = await _buildEncryptedBackupJson(
        cryptoService: cryptoService,
        masterPassword: 'backup-master-password',
        entries: [
          _makeEntry(id: 'entry-1', title: 'GitHub', password: 'backup-password', updatedAt: tNew),
          _makeEntry(id: 'entry-2', title: 'GitLab', url: 'https://gitlab.com', password: 'gitlab-password', updatedAt: tNew),
        ],
      );

      final result = await container.read(backupProvider).importVault(
            backupJson,
            'backup-master-password',
            conflictStrategy: ImportConflictStrategy.skipDuplicates,
          );

      expect(result.imported, 1);
      expect(result.updated, 0);
      expect(result.skipped, 1);
      expect(repo.store['entry-1']!.password, 'local-password');
      expect(repo.store['entry-2']!.password, 'gitlab-password');
      expect(sync.triggerSyncCalls, 1);
    });

    test('keepNewest (default) updates older local entries and skips newer local entries', () async {
      final t1 = DateTime.utc(2025, 1, 1);
      final t2 = DateTime.utc(2025, 2, 1);
      final t3 = DateTime.utc(2025, 3, 1);

      final repo = _FakeVaultRepository([
        _makeEntry(id: 'older-local', title: 'Site A', password: 'local-old', updatedAt: t1),
        _makeEntry(id: 'newer-local', title: 'Site B', password: 'local-new', updatedAt: t3),
      ]);
      final sync = _FakeSyncNotifier();
      final container = _createContainer(repo: repo, syncNotifier: sync, key: currentKey);
      addTearDown(container.dispose);

      final backupJson = await _buildEncryptedBackupJson(
        cryptoService: cryptoService,
        masterPassword: 'pw',
        entries: [
          _makeEntry(id: 'older-local', title: 'Site A', password: 'backup-new', updatedAt: t2),
          _makeEntry(id: 'newer-local', title: 'Site B', password: 'backup-old', updatedAt: t2),
        ],
      );

      final result = await container.read(backupProvider).importVault(backupJson, 'pw');

      expect(result.imported, 0);
      expect(result.updated, 1);
      expect(result.skipped, 1);
      expect(repo.store['older-local']!.password, 'backup-new');
      expect(repo.store['older-local']!.updatedAt, t2);
      expect(repo.store['newer-local']!.password, 'local-new');
      expect(repo.store['newer-local']!.updatedAt, t3);
    });

    test('overwrite replaces newer local entries and tombstones while bumping updatedAt', () async {
      final tOld = DateTime.utc(2025, 1, 1);
      final tFuture = DateTime.now().toUtc().add(const Duration(days: 2));

      final repo = _FakeVaultRepository([
        _makeEntry(id: 'entry-1', title: 'Site A', password: 'local-future', updatedAt: tFuture),
        _makeEntry(id: 'tombstone-1', title: 'Deleted Site', password: 'old', updatedAt: tFuture, isDeleted: true),
      ]);
      final sync = _FakeSyncNotifier();
      final container = _createContainer(repo: repo, syncNotifier: sync, key: currentKey);
      addTearDown(container.dispose);

      final backupJson = await _buildEncryptedBackupJson(
        cryptoService: cryptoService,
        masterPassword: 'pw',
        entries: [
          _makeEntry(id: 'entry-1', title: 'Site A', password: 'backup-restored', updatedAt: tOld),
          _makeEntry(id: 'tombstone-1', title: 'Deleted Site', password: 'resurrected', updatedAt: tOld),
        ],
      );

      final result = await container.read(backupProvider).importVault(
            backupJson,
            'pw',
            conflictStrategy: ImportConflictStrategy.overwrite,
          );

      expect(result.updated, 2);
      expect(repo.store['entry-1']!.password, 'backup-restored');
      expect(repo.store['entry-1']!.updatedAt.isAfter(tFuture), isTrue);
      expect(repo.store['tombstone-1']!.isDeleted, isFalse);
      expect(repo.store['tombstone-1']!.password, 'resurrected');
    });

    test('throws on wrong master password', () async {
      final repo = _FakeVaultRepository();
      final sync = _FakeSyncNotifier();
      final container = _createContainer(repo: repo, syncNotifier: sync, key: currentKey);
      addTearDown(container.dispose);

      final backupJson = await _buildEncryptedBackupJson(
        cryptoService: cryptoService,
        masterPassword: 'correct-password',
        entries: [_makeEntry(id: '1', title: 'Site')],
      );

      expect(
        () => container.read(backupProvider).importVault(backupJson, 'wrong-password'),
        throwsException,
      );
    });
  });

  group('BackupService.importBitwardenJson', () {
    late EncryptionKey currentKey;

    setUp(() {
      currentKey = EncryptionKey(Uint8List.fromList(List<int>.generate(32, (i) => i + 5)));
    });

    test('parses login, secureNote, card, identity, folders, custom fields, and history', () async {
      final repo = _FakeVaultRepository();
      final sync = _FakeSyncNotifier();
      final container = _createContainer(repo: repo, syncNotifier: sync, key: currentKey);
      addTearDown(container.dispose);

      final bwJson = jsonEncode({
        'encrypted': false,
        'folders': [
          {'id': 'f-work', 'name': 'Work'},
        ],
        'items': [
          {
            'id': 'bw-login-1',
            'folderId': 'f-work',
            'type': 1,
            'name': 'GitHub',
            'notes': 'Work account',
            'favorite': true,
            'creationDate': '2024-01-01T00:00:00.000Z',
            'revisionDate': '2024-06-01T12:00:00.000Z',
            'login': {
              'uris': [
                {'uri': 'https://github.com/login'},
              ],
              'username': 'alice@acme.com',
              'password': 'gh-password',
              'totp': 'otpauth://totp/GitHub:alice?secret=JBSWY3DPEHPK3PXP&issuer=GitHub',
            },
            'fields': [
              {'name': 'PIN', 'value': '9876', 'type': 1},
            ],
            'passwordHistory': [
              {'lastUsedDate': '2024-02-01T00:00:00.000Z', 'password': 'old-gh-password'},
            ],
          },
          {
            'id': 'bw-note-1',
            'type': 2,
            'name': 'Recovery Codes',
            'notes': 'code-1\ncode-2',
            'secureNote': {'type': 0},
          },
          {
            'id': 'bw-card-1',
            'type': 3,
            'name': 'Corporate Card',
            'card': {
              'cardholderName': 'Alice Smith',
              'brand': 'Visa',
              'number': '4111222233334444',
              'expMonth': '4',
              'expYear': '2029',
              'code': '321',
            },
          },
          {
            'id': 'bw-id-1',
            'type': 4,
            'name': 'Alice Identity',
            'identity': {
              'firstName': 'Alice',
              'lastName': 'Smith',
              'email': 'alice@acme.com',
              'city': 'Seattle',
            },
          },
        ],
      });

      final result = await container.read(backupProvider).importBitwardenJson(bwJson);
      expect(result.imported, 4);
      expect(repo.store.length, 4);

      final login = repo.store['bw-login-1']!;
      expect(login.type, EntryType.login);
      expect(login.title, 'GitHub');
      expect(login.url, 'https://github.com/login');
      expect(login.username, 'alice@acme.com');
      expect(login.password, 'gh-password');
      expect(login.totpSecret, 'JBSWY3DPEHPK3PXP');
      expect(login.tags, ['Work']);
      expect(login.isFavorite, isTrue);
      expect(login.customFields.single.isObscured, isTrue);
      expect(login.passwordHistory.single.password, 'old-gh-password');

      final note = repo.store['bw-note-1']!;
      expect(note.type, EntryType.secureNote);
      expect(note.notes, 'code-1\ncode-2');

      final card = repo.store['bw-card-1']!;
      expect(card.type, EntryType.creditCard);
      expect(card.cardNumber, '4111222233334444');
      expect(card.expiryDate, '04/29');
      expect(card.cvv, '321');
      expect(card.bankName, 'Visa');

      final identity = repo.store['bw-id-1']!;
      expect(identity.type, EntryType.identity);
      expect(identity.identityFirstName, 'Alice');
      expect(identity.identityCity, 'Seattle');
      expect(sync.triggerSyncCalls, 1);
    });

    test('respects conflictStrategy on Bitwarden JSON import', () async {
      final repo = _FakeVaultRepository([
        _makeEntry(
          id: 'bw-1',
          title: 'GitHub',
          password: 'local-password',
          updatedAt: DateTime.utc(2025, 5, 1),
        ),
      ]);
      final sync = _FakeSyncNotifier();
      final container = _createContainer(repo: repo, syncNotifier: sync, key: currentKey);
      addTearDown(container.dispose);

      final olderBwJson = jsonEncode({
        'encrypted': false,
        'items': [
          {
            'id': 'bw-1',
            'type': 1,
            'name': 'GitHub',
            'revisionDate': '2024-01-01T00:00:00.000Z',
            'login': {
              'uris': [
                {'uri': 'https://github.com'},
              ],
              'username': 'user@example.com',
              'password': 'bw-older-password',
            },
          },
        ],
      });

      final skippedResult = await container.read(backupProvider).importBitwardenJson(
            olderBwJson,
            conflictStrategy: ImportConflictStrategy.keepNewest,
          );
      expect(skippedResult.skipped, 1);
      expect(repo.store['bw-1']!.password, 'local-password');

      final overwrittenResult = await container.read(backupProvider).importBitwardenJson(
            olderBwJson,
            conflictStrategy: ImportConflictStrategy.overwrite,
          );
      expect(overwrittenResult.updated, 1);
      expect(repo.store['bw-1']!.password, 'bw-older-password');
    });

    test('rejects encrypted Bitwarden JSON exports', () async {
      final repo = _FakeVaultRepository();
      final sync = _FakeSyncNotifier();
      final container = _createContainer(repo: repo, syncNotifier: sync, key: currentKey);
      addTearDown(container.dispose);

      final encryptedJson = jsonEncode({'encrypted': true, 'data': 'ciphertext'});
      expect(
        () => container.read(backupProvider).importBitwardenJson(encryptedJson),
        throwsException,
      );
    });
  });

  group('BackupService CSV import & exportPlaintextCsv', () {
    late EncryptionKey currentKey;

    setUp(() {
      currentKey = EncryptionKey(Uint8List.fromList(List<int>.generate(32, (i) => i + 9)));
    });

    test('parses Chrome CSV with BOM, commas, escaped quotes, and multiline notes', () async {
      final repo = _FakeVaultRepository();
      final sync = _FakeSyncNotifier();
      final container = _createContainer(repo: repo, syncNotifier: sync, key: currentKey);
      addTearDown(container.dispose);

      const chromeCsv = '\uFEFFname,url,username,password,note\r\n'
          '"Acme, Inc.",https://acme.example.com,alice@acme.com,"p@ss""word","Line 1\nLine 2"\r\n'
          ',https://portal.dev/login,bob,secret123,\r\n';

      final result = await container.read(backupProvider).importCsv(chromeCsv);
      expect(result.imported, 2);
      expect(repo.store.length, 2);

      final acme = repo.store.values.firstWhere((e) => e.username == 'alice@acme.com');
      expect(acme.title, 'Acme, Inc.');
      expect(acme.password, 'p@ss"word');
      expect(acme.notes, 'Line 1\nLine 2');

      final portal = repo.store.values.firstWhere((e) => e.username == 'bob');
      expect(portal.title, 'portal.dev');
    });

    test('parses LastPass and Bitwarden CSV column formats', () async {
      final repo = _FakeVaultRepository();
      final sync = _FakeSyncNotifier();
      final container = _createContainer(repo: repo, syncNotifier: sync, key: currentKey);
      addTearDown(container.dispose);

      const lastPassCsv = 'url,username,password,totp,extra,name,grouping,fav\n'
          'https://lp.example.com,lpuser,lppass,JBSWY3DPEHPK3PXP,LP notes,LastPass Item,Finance,1\n';
      const bitwardenCsv = 'folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n'
          'Dev,0,login,BW Login,BW notes,,0,https://bw.example.com,bwuser,bwpass,ABCDEF\n'
          'Personal,1,note,My Note,Secret body,,,,,,\n';

      final backup = container.read(backupProvider);
      final lpResult = await backup.importCsv(lastPassCsv);
      final bwResult = await backup.importCsv(bitwardenCsv);

      expect(lpResult.imported, 1);
      expect(bwResult.imported, 2);

      final lp = repo.store.values.firstWhere((e) => e.title == 'LastPass Item');
      expect(lp.notes, 'LP notes');
      expect(lp.totpSecret, 'JBSWY3DPEHPK3PXP');
      expect(lp.tags, ['Finance']);
      expect(lp.isFavorite, isTrue);

      final bwLogin = repo.store.values.firstWhere((e) => e.title == 'BW Login');
      expect(bwLogin.url, 'https://bw.example.com');
      expect(bwLogin.username, 'bwuser');
      expect(bwLogin.password, 'bwpass');
      expect(bwLogin.totpSecret, 'ABCDEF');
      expect(bwLogin.tags, ['Dev']);

      final bwNote = repo.store.values.firstWhere((e) => e.title == 'My Note');
      expect(bwNote.type, EntryType.secureNote);
      expect(bwNote.notes, 'Secret body');
      expect(bwNote.isFavorite, isTrue);
    });

    test('applies skipDuplicates, keepNewest, and overwrite on CSV imports', () async {
      final futureTime = DateTime.now().toUtc().add(const Duration(days: 1));
      final pastTime = DateTime.utc(2024, 1, 1);

      final repo = _FakeVaultRepository([
        _makeEntry(
          id: 'existing-past',
          title: 'GitHub',
          url: 'https://github.com',
          username: 'alice',
          password: 'old-password',
          updatedAt: pastTime,
        ),
        _makeEntry(
          id: 'existing-future',
          title: 'GitLab',
          url: 'https://gitlab.com',
          username: 'bob',
          password: 'newest-local-password',
          updatedAt: futureTime,
        ),
      ]);
      final sync = _FakeSyncNotifier();
      final container = _createContainer(repo: repo, syncNotifier: sync, key: currentKey);
      addTearDown(container.dispose);

      const csv = 'title,url,username,password,notes\n'
          'GitHub,https://github.com,alice,csv-github-pw,updated note\n'
          'GitLab,https://gitlab.com,bob,csv-gitlab-pw,older csv\n';

      final backup = container.read(backupProvider);

      // skipDuplicates leaves both untouched
      final skipRes = await backup.importCsv(
        csv,
        conflictStrategy: ImportConflictStrategy.skipDuplicates,
      );
      expect(skipRes.skipped, 2);
      expect(repo.store['existing-past']!.password, 'old-password');
      expect(repo.store['existing-future']!.password, 'newest-local-password');

      // keepNewest updates past entry, keeps future entry
      final newestRes = await backup.importCsv(
        csv,
        conflictStrategy: ImportConflictStrategy.keepNewest,
      );
      expect(newestRes.updated, 1);
      expect(newestRes.skipped, 1);
      expect(repo.store['existing-past']!.password, 'csv-github-pw');
      expect(repo.store['existing-future']!.password, 'newest-local-password');

      // overwrite replaces even future entry in-place (preserving existing id)
      final overwriteRes = await backup.importCsv(
        csv,
        conflictStrategy: ImportConflictStrategy.overwrite,
      );
      expect(overwriteRes.updated, 2);
      expect(repo.store['existing-future']!.password, 'csv-gitlab-pw');
      expect(repo.store.length, 2);
    });

    test('exportPlaintextCsv escapes special characters, omits deleted entries, and round-trips', () {
      final repo = _FakeVaultRepository();
      final sync = _FakeSyncNotifier();
      final container = _createContainer(repo: repo, syncNotifier: sync, key: currentKey);
      addTearDown(container.dispose);

      final entries = [
        _makeEntry(
          id: '1',
          title: 'Bank, Corp',
          url: 'https://bank.example.com',
          username: 'alice',
          password: 'p"ss,word',
          notes: 'Line A\nLine B',
        ),
        _makeEntry(
          id: '2',
          title: 'Trashed Entry',
          isDeleted: true,
        ),
      ];

      final backup = container.read(backupProvider);
      final csv = backup.exportPlaintextCsv(entries);
      expect(csv, contains('"Bank, Corp"'));
      expect(csv, contains('"p""ss,word"'));
      expect(csv, isNot(contains('Trashed Entry')));

      final parsed = backup.parseCsv(csv);
      expect(parsed.length, 1);
      expect(parsed.single.title, 'Bank, Corp');
      expect(parsed.single.url, 'https://bank.example.com');
      expect(parsed.single.username, 'alice');
      expect(parsed.single.password, 'p"ss,word');
      expect(parsed.single.notes, 'Line A\nLine B');
    });

    test('throws FormatException on invalid or empty CSV', () {
      final repo = _FakeVaultRepository();
      final sync = _FakeSyncNotifier();
      final container = _createContainer(repo: repo, syncNotifier: sync, key: currentKey);
      addTearDown(container.dispose);

      final backup = container.read(backupProvider);
      expect(() => backup.parseCsv(''), throwsFormatException);
      expect(() => backup.parseCsv('colA,colB\n1,2'), throwsFormatException);
      expect(
        () => backup.parseCsv('name,password\n"unterminated,abc'),
        throwsFormatException,
      );
    });
  });
}
