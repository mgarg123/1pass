import 'dart:math' as math;
import 'wordlist.dart';

class GeneratorService {
  static const String _uppercaseChars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const String _lowercaseChars = 'abcdefghijklmnopqrstuvwxyz';
  static const String _numberChars = '0123456789';
  static const String _symbolChars = '!@#\$&*~_+-=?';
  static const Set<String> _ambiguousChars = {'0', 'O', '1', 'l', 'I'};

  static String _filterAmbiguous(String source, bool excludeAmbiguous) {
    if (!excludeAmbiguous) return source;
    final buffer = StringBuffer();
    for (int i = 0; i < source.length; i++) {
      final ch = source[i];
      if (!_ambiguousChars.contains(ch)) {
        buffer.write(ch);
      }
    }
    return buffer.toString();
  }

  static String generate({
    int length = 16,
    bool uppercase = true,
    bool lowercase = true,
    bool numbers = true,
    bool symbols = true,
    bool excludeAmbiguous = false,
  }) {
    if (length <= 0) return '';

    final pools = <String>[];
    if (uppercase) pools.add(_filterAmbiguous(_uppercaseChars, excludeAmbiguous));
    if (lowercase) pools.add(_filterAmbiguous(_lowercaseChars, excludeAmbiguous));
    if (numbers) pools.add(_filterAmbiguous(_numberChars, excludeAmbiguous));
    if (symbols) pools.add(_symbolChars);

    pools.removeWhere((p) => p.isEmpty);
    if (pools.isEmpty) return '';

    final charSet = pools.join();
    final chars = <String>[];

    // Guarantee at least one character from each enabled class when length permits.
    if (length < pools.length) {
      final poolIndices = List<int>.generate(pools.length, (i) => i);
      _shuffleList(poolIndices);
      for (int i = 0; i < length; i++) {
        final pool = pools[poolIndices[i]];
        chars.add(pool[_getUnbiasedRandomInt(pool.length)]);
      }
    } else {
      for (final pool in pools) {
        chars.add(pool[_getUnbiasedRandomInt(pool.length)]);
      }
      for (int i = chars.length; i < length; i++) {
        chars.add(charSet[_getUnbiasedRandomInt(charSet.length)]);
      }
    }

    _shuffleList(chars);
    return chars.join();
  }

  static void _shuffleList<T>(List<T> items) {
    for (int i = items.length - 1; i > 0; i--) {
      final j = _getUnbiasedRandomInt(i + 1);
      final tmp = items[i];
      items[i] = items[j];
      items[j] = tmp;
    }
  }

  static String generatePassphrase({
    int wordCount = 5,
    String separator = '-',
    bool capitalize = false,
    bool includeNumber = false,
  }) {
    if (wordCount < 1) return '';
    if (effLargeWordlist.isEmpty) return '';
    
    final words = <String>[];
    for (int i = 0; i < wordCount; i++) {
      int index = _getUnbiasedRandomInt(effLargeWordlist.length);
      String word = effLargeWordlist[index];
      if (capitalize && word.isNotEmpty) {
        word = word[0].toUpperCase() + word.substring(1);
      }
      words.add(word);
    }
    
    if (includeNumber) {
      // randomly append a number from 0-9 to one of the words
      int wordToModify = _getUnbiasedRandomInt(wordCount);
      int numberToAppend = _getUnbiasedRandomInt(10);
      words[wordToModify] = '${words[wordToModify]}$numberToAppend';
    }
    
    return words.join(separator);
  }

  /// Secure unbiased random selection using rejection sampling.
  /// Generates 2 random bytes (0-65535) and rejects values outside a clean multiple of [max].
  static int _getUnbiasedRandomInt(int max) {
    if (max <= 0) return 0;
    if (max > 65535) throw ArgumentError('max > 65535 not supported');
    
    final random = math.Random.secure();
    final limit = 65536 - (65536 % max);
    
    while (true) {
      // Pull 2 random bytes
      final byte0 = random.nextInt(256);
      final byte1 = random.nextInt(256);
      final val = byte0 | (byte1 << 8);
      
      // Reject and retry if value falls outside clean multiple of max to avoid modulo bias
      if (val < limit) {
        return val % max;
      }
    }
  }
}
