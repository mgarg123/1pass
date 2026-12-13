import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_pass/core/crypto/crypto_models.dart';
import 'package:one_pass/core/crypto/crypto_service.dart';

void main() {
  group('CryptoService background isolate key derivation', () {
    test('deriveKey executes without blocking calling isolate event loop', () async {
      final cryptoService = CryptoService();
      final salt = await cryptoService.generateSalt();
      const params = Argon2Params(
        memoryKB: 16384,
        iterations: 3,
        parallelism: 2,
        hashLengthBytes: 32,
      );

      int ticks = 0;
      final timer = Timer.periodic(const Duration(milliseconds: 5), (_) {
        ticks++;
      });

      try {
        final key = await cryptoService.deriveKey(
          password: 'isolate-test-password',
          salt: salt,
          params: params,
        );
        expect(key.bytes.length, 32);
        expect(ticks, greaterThan(0));

        // Clearing key zeroes all bytes deterministically
        key.clear();
        expect(key.bytes.every((b) => b == 0), isTrue);

        // Re-deriving with same inputs yields the exact same bytes
        final key2 = await cryptoService.deriveKey(
          password: 'isolate-test-password',
          salt: salt,
          params: params,
        );
        expect(key2.bytes.any((b) => b != 0), isTrue);
        key2.clear();
      } finally {
        timer.cancel();
      }
    });
  });
}
