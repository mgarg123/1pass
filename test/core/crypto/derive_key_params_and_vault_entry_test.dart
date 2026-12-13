import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_pass/core/crypto/crypto_models.dart';
import 'package:one_pass/core/crypto/crypto_service.dart';
import 'package:one_pass/features/vault/models/entry_type.dart';
import 'package:one_pass/features/vault/models/vault_entry.dart';

void main() {
  group('CryptoService.deriveKey custom Argon2Params', () {
    test('derives deterministic key honoring explicit Argon2Params', () async {
      final cryptoService = CryptoService();
      final salt = await cryptoService.generateSalt();

      const paramsA = Argon2Params(
        memoryKB: 1024,
        iterations: 1,
        parallelism: 1,
        hashLengthBytes: 32,
      );
      const paramsB = Argon2Params(
        memoryKB: 2048,
        iterations: 1,
        parallelism: 1,
        hashLengthBytes: 32,
      );

      final keyA1 = await cryptoService.deriveKey(
        password: 'master-password',
        salt: salt,
        params: paramsA,
      );
      final keyA2 = await cryptoService.deriveKey(
        password: 'master-password',
        salt: salt,
        params: paramsA,
      );
      final keyB = await cryptoService.deriveKey(
        password: 'master-password',
        salt: salt,
        params: paramsB,
      );

      expect(keyA1, equals(keyA2));
      expect(keyA1, isNot(equals(keyB)));
    });
  });

  group('VaultEntry.fromDecryptedJson', () {
    test('round-trips sensitivePayload and respects fallback metadata', () {
      final now = DateTime.now().toUtc();
      final original = VaultEntry(
        id: 'entry-42',
        type: EntryType.wifi,
        title: 'Studio Wi-Fi',
        username: '',
        password: 'wifi-secret-password',
        wifiSsid: 'Studio_5G',
        wifiPassword: 'wifi-secret-password',
        wifiSecurityType: 'WPA3',
        wifiIsHidden: true,
        tags: const ['office'],
        ignoredWarnings: const ['old'],
        customFields: const [
          CustomField(name: 'Router IP', value: '192.168.1.1', isObscured: false),
        ],
        createdAt: now,
        updatedAt: now,
        isFavorite: true,
      );

      final decoded = jsonDecode(original.sensitivePayload) as Map<String, dynamic>;
      final restored = VaultEntry.fromDecryptedJson(
        decoded,
        id: original.id,
        createdAt: original.createdAt,
        updatedAt: original.updatedAt,
        isDeleted: original.isDeleted,
      );

      expect(restored, equals(original));
    });
  });
}
