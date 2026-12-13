import 'package:flutter_test/flutter_test.dart';
import 'package:one_pass/features/generator/generator_service.dart';

void main() {
  group('GeneratorService.generate', () {
    test('guarantees at least one character from each enabled class', () {
      final upper = RegExp(r'[A-Z]');
      final lower = RegExp(r'[a-z]');
      final digit = RegExp(r'[0-9]');
      final symbol = RegExp(r'[!@#\$&*~_+\-=?]');

      for (int i = 0; i < 100; i++) {
        final pw = GeneratorService.generate(
          length: 4,
          uppercase: true,
          lowercase: true,
          numbers: true,
          symbols: true,
        );
        expect(pw.length, 4);
        expect(upper.hasMatch(pw), isTrue, reason: 'Missing uppercase in $pw');
        expect(lower.hasMatch(pw), isTrue, reason: 'Missing lowercase in $pw');
        expect(digit.hasMatch(pw), isTrue, reason: 'Missing digit in $pw');
        expect(symbol.hasMatch(pw), isTrue, reason: 'Missing symbol in $pw');
      }
    });

    test('excludes ambiguous characters when excludeAmbiguous is true', () {
      const ambiguous = ['0', 'O', '1', 'l', 'I'];
      for (int i = 0; i < 100; i++) {
        final pw = GeneratorService.generate(
          length: 24,
          uppercase: true,
          lowercase: true,
          numbers: true,
          symbols: true,
          excludeAmbiguous: true,
        );
        expect(pw.length, 24);
        for (final ch in ambiguous) {
          expect(pw.contains(ch), isFalse, reason: 'Found ambiguous $ch in $pw');
        }
      }
    });

    test('handles edge cases cleanly', () {
      expect(GeneratorService.generate(length: 0), isEmpty);
      expect(
        GeneratorService.generate(
          length: 12,
          uppercase: false,
          lowercase: false,
          numbers: false,
          symbols: false,
        ),
        isEmpty,
      );
      final shortPw = GeneratorService.generate(
        length: 2,
        uppercase: true,
        lowercase: true,
        numbers: true,
        symbols: true,
      );
      expect(shortPw.length, 2);
    });
  });

  group('GeneratorService.generatePassphrase', () {
    test('respects word count, separator, capitalization, and number', () {
      final phrase = GeneratorService.generatePassphrase(
        wordCount: 5,
        separator: '_',
        capitalize: true,
        includeNumber: true,
      );
      final parts = phrase.split('_');
      expect(parts.length, 5);
      for (final word in parts) {
        expect(word.isNotEmpty, isTrue);
        expect(word[0], word[0].toUpperCase());
      }
      expect(RegExp(r'[0-9]').hasMatch(phrase), isTrue);
    });
  });
}
