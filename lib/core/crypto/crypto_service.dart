import 'dart:isolate';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import '../constants/crypto_constants.dart';
import 'crypto_models.dart';

class DecryptionFailedException implements Exception {
  final String message;
  DecryptionFailedException([this.message = 'Decryption failed: tampered data or wrong key.']);
  
  @override
  String toString() => 'DecryptionFailedException: $message';
}

class CryptoService {
  /// Generates a cryptographically secure random Salt
  Future<Salt> generateSalt() async {
    final bytes = _generateRandomBytes(CryptoConstants.saltLengthBytes);
    return Salt(bytes);
  }

  Uint8List _generateRandomBytes(int length) {
    final random = SecureRandom.fast;
    final bytes = Uint8List(length);
    for (int i = 0; i < length; i++) {
      bytes[i] = random.nextInt(256);
    }
    return bytes;
  }

  static void _zeroBytes(Uint8List bytes) {
    for (int i = 0; i < bytes.length; i++) {
      bytes[i] = 0;
    }
  }

  static Future<Uint8List> _deriveKeyBytes({
    required String password,
    required Uint8List saltBytes,
    required int memoryKB,
    required int iterations,
    required int parallelism,
    required int hashLengthBytes,
  }) async {
    final argon2 = Argon2id(
      memory: memoryKB,
      iterations: iterations,
      parallelism: parallelism,
      hashLength: hashLengthBytes,
    );

    final secretKey = await argon2.deriveKeyFromPassword(
      password: password,
      nonce: saltBytes,
    );

    final bytes = await secretKey.extractBytes();
    return Uint8List.fromList(bytes);
  }

  /// Derives an EncryptionKey from a master password and salt using Argon2id
  /// on a background isolate (falling back to in-isolate execution on web).
  Future<EncryptionKey> deriveKey({
    required String password,
    required Salt salt,
    Argon2Params? params,
  }) async {
    final memoryKB = params?.memoryKB ?? CryptoConstants.argon2MemoryKB;
    final iterations = params?.iterations ?? CryptoConstants.argon2Iterations;
    final parallelism = params?.parallelism ?? CryptoConstants.argon2Parallelism;
    final hashLengthBytes = params?.hashLengthBytes ?? CryptoConstants.keyLengthBytes;
    final saltBytes = Uint8List.fromList(salt.bytes);

    final Uint8List derivedBytes = kIsWeb
        ? await _deriveKeyBytes(
            password: password,
            saltBytes: saltBytes,
            memoryKB: memoryKB,
            iterations: iterations,
            parallelism: parallelism,
            hashLengthBytes: hashLengthBytes,
          )
        : await Isolate.run(
            () => _deriveKeyBytes(
              password: password,
              saltBytes: saltBytes,
              memoryKB: memoryKB,
              iterations: iterations,
              parallelism: parallelism,
              hashLengthBytes: hashLengthBytes,
            ),
          );

    final keyCopy = Uint8List.fromList(derivedBytes);
    try {
      return EncryptionKey(keyCopy);
    } catch (_) {
      _zeroBytes(keyCopy);
      rethrow;
    } finally {
      _zeroBytes(derivedBytes);
    }
  }

  /// Encrypts plaintext using AES-256-GCM.
  /// Generates a fresh random nonce on every call.
  Future<EncryptedBlob> encrypt(Uint8List plaintext, EncryptionKey key) async {
    final algorithm = AesGcm.with256bits();
    
    // Generate fresh 12-byte nonce
    final nonceList = _generateRandomBytes(CryptoConstants.nonceLengthBytes);
    final nonce = Nonce(nonceList);

    final secretKey = SecretKey(key.bytes);

    try {
      final secretBox = await algorithm.encrypt(
        plaintext,
        secretKey: secretKey,
        nonce: nonce.bytes,
      );

      return EncryptedBlob(
        cipherText: Uint8List.fromList(secretBox.cipherText),
        nonce: nonce,
        mac: Uint8List.fromList(secretBox.mac.bytes),
      );
    } finally {
      // Best effort to not let SecretKey leak if the package caches it.
      // We rely on the caller to clear the EncryptionKey when done.
    }
  }

  /// Decrypts an EncryptedBlob using AES-256-GCM.
  /// Throws DecryptionFailedException on failure (tamper detection or wrong key).
  Future<Uint8List> decrypt(EncryptedBlob blob, EncryptionKey key) async {
    final algorithm = AesGcm.with256bits();
    final secretKey = SecretKey(key.bytes);

    final secretBox = SecretBox(
      blob.cipherText,
      nonce: blob.nonce.bytes,
      mac: Mac(blob.mac),
    );

    try {
      final clearText = await algorithm.decrypt(
        secretBox,
        secretKey: secretKey,
      );
      return Uint8List.fromList(clearText);
    } on SecretBoxAuthenticationError {
      throw DecryptionFailedException('Authentication failed: wrong key or data was tampered.');
    } catch (e) {
      throw DecryptionFailedException('Decryption failed: $e');
    }
  }

  static const String _crockfordAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  /// Generates a 120-bit secure random Emergency Recovery Key formatted as:
  /// OP-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX
  String generateRecoveryKey() {
    final randomBytes = _generateRandomBytes(24);
    final buffer = StringBuffer('OP');
    
    for (int i = 0; i < 24; i++) {
      if (i % 4 == 0) {
        buffer.write('-');
      }
      final index = randomBytes[i] % _crockfordAlphabet.length;
      buffer.write(_crockfordAlphabet[index]);
    }

    return buffer.toString();
  }

  /// Normalizes a user-entered recovery key by removing prefixes, hyphens, and whitespace.
  String normalizeRecoveryKey(String input) {
    var cleaned = input.trim().toUpperCase();
    if (cleaned.startsWith('OP-') || cleaned.startsWith('OP:')) {
      cleaned = cleaned.substring(3);
    } else if (cleaned.startsWith('OP')) {
      cleaned = cleaned.substring(2);
    }
    // Replace common character confusions
    cleaned = cleaned.replaceAll(RegExp(r'[\s\-_:]'), '');
    cleaned = cleaned.replaceAll('I', '1').replaceAll('L', '1').replaceAll('O', '0');
    return cleaned;
  }

  /// Derives an EncryptionKey from a recovery key string and salt using Argon2id
  Future<EncryptionKey> deriveKeyFromRecoveryKey({
    required String recoveryKey,
    required Salt salt,
  }) async {
    final normalized = normalizeRecoveryKey(recoveryKey);
    if (normalized.length < 16) {
      throw Exception('Invalid recovery key format. Too short.');
    }
    return deriveKey(password: normalized, salt: salt);
  }
}
