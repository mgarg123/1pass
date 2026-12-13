import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../vault/models/vault_entry.dart';
import '../../vault/providers/vault_provider.dart';
import '../../settings/providers/breach_settings_provider.dart';
import '../../settings/providers/health_settings_provider.dart';
import 'breach_check_provider.dart';

class EntryHealth {
  final VaultEntry entry;
  final List<String> warnings; // 'weak', 'reused', 'old', 'pwned'
  final bool isOld;
  final bool? isPwned; // null means checking, true/false means checked

  EntryHealth({
    required this.entry,
    required this.warnings,
    required this.isOld,
    this.isPwned,
  });

  bool get hasWarnings => warnings.isNotEmpty;
}

class PasswordHealthState {
  final List<EntryHealth> items;
  final bool isLoading;

  PasswordHealthState({required this.items, required this.isLoading});
}

class PasswordHealthNotifier extends AsyncNotifier<PasswordHealthState> {
  final Map<String, int> _pwnedCache = {};
  bool _isCheckingBreaches = false;
  int _generation = 0;

  static const Set<String> _commonWeakWords = {
    'password',
    'passw0rd',
    'qwerty',
    'qwertyuiop',
    'asdfgh',
    'asdfghjkl',
    'zxcvbn',
    'zxcvbnm',
    'admin',
    'letmein',
    'welcome',
    'iloveyou',
    '123456',
    '12345678',
    '123456789',
    '1234567890',
    'abc123',
    'monkey',
    'dragon',
    'sunshine',
    'princess',
    'football',
    'baseball',
    'shadow',
    'superman',
    'trustno1',
    'changeme',
    'default',
    'master',
    '1pass',
    'onepass',
  };

  static const List<String> _keyboardRows = [
    '1234567890',
    '0987654321',
    'qwertyuiop',
    'poiuytrewq',
    'asdfghjkl',
    'lkjhgfdsa',
    'zxcvbnm',
    'mnbvcxz',
    'abcdefghijklmnopqrstuvwxyz',
    'zyxwvutsrqponmlkjihgfedcba',
  ];

  @override
  Future<PasswordHealthState> build() async {
    final generation = ++_generation;
    _isCheckingBreaches = false;
    ref.onDispose(() {
      _generation++;
      _isCheckingBreaches = false;
    });

    final entries = await ref.watch(vaultProvider.future);
    final flagOld = ref.watch(flagOldPasswordsProvider);
    final checkBreaches = ref.watch(breachSettingsProvider);

    final needsBreachCheck = checkBreaches && _hasUncachedPasswords(entries);
    if (needsBreachCheck) {
      _isCheckingBreaches = true;
      Future.microtask(() => _checkBreaches(entries, generation));
    }

    return _computeLocalState(
      entries,
      flagOld,
      checkBreaches: checkBreaches,
    );
  }

  bool _hasUncachedPasswords(List<VaultEntry> entries) {
    return entries.any(
      (e) =>
          !e.isDeleted &&
          e.password.isNotEmpty &&
          !_pwnedCache.containsKey(e.password),
    );
  }

  PasswordHealthState _computeLocalState(
    List<VaultEntry> entries,
    bool flagOld, {
    required bool checkBreaches,
  }) {
    final passwordCounts = <String, int>{};
    for (final entry in entries) {
      if (entry.password.isNotEmpty && !entry.isDeleted) {
        passwordCounts[entry.password] = (passwordCounts[entry.password] ?? 0) + 1;
      }
    }

    final healthItems = <EntryHealth>[];

    for (final entry in entries) {
      if (entry.password.isEmpty || entry.isDeleted) continue;

      final warnings = <String>[];

      // Weak Check
      if (_isWeak(entry.password) && !entry.ignoredWarnings.contains('weak')) {
        warnings.add('weak');
      }

      // Reused Check
      if (passwordCounts[entry.password]! > 1 && !entry.ignoredWarnings.contains('reused')) {
        warnings.add('reused');
      }

      // Old Check
      final isOld = entry.updatedAt.isBefore(DateTime.now().subtract(const Duration(days: 365)));
      if (isOld && flagOld && !entry.ignoredWarnings.contains('old')) {
        warnings.add('old');
      }

      // Determine Pwned State from Cache only when breach checking is enabled
      bool? isPwned;
      if (checkBreaches && _pwnedCache.containsKey(entry.password)) {
        isPwned = _pwnedCache[entry.password]! > 0;
        if (isPwned && !entry.ignoredWarnings.contains('pwned')) {
          warnings.add('pwned');
        }
      }

      healthItems.add(EntryHealth(
        entry: entry,
        warnings: warnings,
        isOld: isOld,
        isPwned: isPwned,
      ));
    }

    return PasswordHealthState(
      items: healthItems,
      isLoading: checkBreaches && _isCheckingBreaches,
    );
  }

  bool _isWeak(String password) => isWeakPassword(password);

  /// Evaluates password strength using diversity, repetition, common-word,
  /// keyboard-walk/sequence masking, and entropy checks.
  static bool isWeakPassword(String password) {
    if (password.length < 8) return true;

    final runes = password.runes.toList();
    final uniqueCount = runes.toSet().length;
    if (uniqueCount < 5) return true;
    if (password.length > 12 && uniqueCount < 6) return true;

    // Reject exact periodic repeats (e.g. "Pass1!Pass1!")
    if ((password + password).indexOf(password, 1) < password.length) {
      return true;
    }

    // Reject 4+ identical consecutive characters (e.g. "aaaa", "Pass1111!")
    if (RegExp(r'(.)\1{3,}').hasMatch(password)) {
      return true;
    }

    final lower = password.toLowerCase();
    final deLeeted = _deLeet(lower);

    // Reject common words with optional numeric/symbol affixes (e.g. "Password123!", "p@ssw0rd!")
    final strippedCore = lower.replaceAll(RegExp(r'^[^a-z]+|[^a-z]+$'), '');
    if (strippedCore.isNotEmpty &&
        (_commonWeakWords.contains(strippedCore) ||
            _commonWeakWords.contains(_deLeet(strippedCore)))) {
      return true;
    }
    if (_commonWeakWords.contains(lower) || _commonWeakWords.contains(deLeeted)) {
      return true;
    }

    // Mask predictable substrings before measuring effective entropy
    final masked = List<bool>.filled(password.length, false);

    // 1. Mask consecutive runs of 3+ identical characters
    int runStart = 0;
    while (runStart < password.length) {
      int runEnd = runStart + 1;
      while (runEnd < password.length &&
          password.codeUnitAt(runEnd) == password.codeUnitAt(runStart)) {
        runEnd++;
      }
      if (runEnd - runStart >= 3) {
        for (int k = runStart; k < runEnd; k++) {
          masked[k] = true;
        }
      }
      runStart = runEnd;
    }

    // 2. Mask common weak words (length >= 5)
    for (final word in _commonWeakWords) {
      if (word.length < 5) continue;
      _maskOccurrences(lower, word, masked);
      _maskOccurrences(deLeeted, word, masked);
    }

    // 3. Mask sequential & QWERTY keyboard walks (length >= 4)
    for (int i = 0; i <= lower.length - 4; i++) {
      for (final row in _keyboardRows) {
        int maxMatchEnd = i;
        for (int j = i + 4; j <= lower.length; j++) {
          if (row.contains(lower.substring(i, j))) {
            maxMatchEnd = j;
          } else {
            break;
          }
        }
        for (int k = i; k < maxMatchEnd; k++) {
          masked[k] = true;
        }
      }
    }

    final maskedCount = masked.where((m) => m).length;
    final effectiveLength = password.length - maskedCount;
    if (effectiveLength < 8) return true;

    // Compute Shannon entropy across actual characters
    final counts = <int, int>{};
    for (final r in runes) {
      counts[r] = (counts[r] ?? 0) + 1;
    }
    double shannonPerChar = 0.0;
    for (final count in counts.values) {
      final p = count / runes.length;
      shannonPerChar -= p * (math.log(p) / math.ln2);
    }
    final shannonBits = shannonPerChar * effectiveLength;

    // Compute character-pool entropy on unmasked characters
    bool hasLower = false;
    bool hasUpper = false;
    bool hasDigit = false;
    bool hasSymbol = false;
    for (int i = 0; i < password.length; i++) {
      if (masked[i]) continue;
      final code = password.codeUnitAt(i);
      if (code >= 97 && code <= 122) {
        hasLower = true;
      } else if (code >= 65 && code <= 90) {
        hasUpper = true;
      } else if (code >= 48 && code <= 57) {
        hasDigit = true;
      } else {
        hasSymbol = true;
      }
    }

    final poolSize = (hasLower ? 26 : 0) +
        (hasUpper ? 26 : 0) +
        (hasDigit ? 10 : 0) +
        (hasSymbol ? 32 : 0);
    if (poolSize == 0) return true;

    final poolBits = effectiveLength * (math.log(poolSize) / math.ln2);
    return poolBits < 47.0 || shannonBits < 22.0;
  }

  static void _maskOccurrences(String haystack, String needle, List<bool> masked) {
    int index = haystack.indexOf(needle);
    while (index != -1) {
      for (int k = index; k < index + needle.length && k < masked.length; k++) {
        masked[k] = true;
      }
      index = haystack.indexOf(needle, index + 1);
    }
  }

  static String _deLeet(String input) {
    return input
        .replaceAll('@', 'a')
        .replaceAll('4', 'a')
        .replaceAll('0', 'o')
        .replaceAll('1', 'i')
        .replaceAll('3', 'e')
        .replaceAll('5', 's')
        .replaceAll(r'$', 's')
        .replaceAll('7', 't');
  }

  Future<void> _checkBreaches(List<VaultEntry> entries, int generation) async {
    if (generation != _generation || !ref.read(breachSettingsProvider)) {
      if (generation == _generation) {
        _isCheckingBreaches = false;
      }
      return;
    }

    _isCheckingBreaches = true;
    final breachService = ref.read(breachCheckerServiceProvider);

    try {
      final currentState = state.value;
      if (currentState != null) {
        state = AsyncData(PasswordHealthState(items: currentState.items, isLoading: true));
      }

      final uniquePasswords = entries
          .where((e) => !e.isDeleted && e.password.isNotEmpty)
          .map((e) => e.password)
          .toSet();

      for (final password in uniquePasswords) {
        if (generation != _generation || !ref.read(breachSettingsProvider)) {
          return;
        }

        if (!_pwnedCache.containsKey(password)) {
          final count = await breachService.checkPasswordBreachCount(password);
          if (generation != _generation || !ref.read(breachSettingsProvider)) {
            return;
          }
          if (count >= 0) {
            _pwnedCache[password] = count;
          }

          if (state.value != null) {
            final updatedEntries = ref.read(vaultProvider).value ?? entries;
            final flagOld = ref.read(flagOldPasswordsProvider);
            final partialState = _computeLocalState(
              updatedEntries,
              flagOld,
              checkBreaches: true,
            );
            state = AsyncData(PasswordHealthState(items: partialState.items, isLoading: true));
          }
        }
      }
    } finally {
      if (generation == _generation) {
        _isCheckingBreaches = false;
        if (state.value != null) {
          final updatedEntries = ref.read(vaultProvider).value ?? entries;
          final flagOld = ref.read(flagOldPasswordsProvider);
          final checkBreaches = ref.read(breachSettingsProvider);
          state = AsyncData(
            _computeLocalState(
              updatedEntries,
              flagOld,
              checkBreaches: checkBreaches,
            ),
          );
        }
      }
    }
  }

  Future<void> ignoreWarning(VaultEntry entry, String warning) async {
    final currentIgnored = List<String>.from(entry.ignoredWarnings);
    if (!currentIgnored.contains(warning)) {
      currentIgnored.add(warning);
      final updatedEntry = entry.copyWith(ignoredWarnings: currentIgnored);
      await ref.read(vaultProvider.notifier).saveEntry(updatedEntry);
      // State updates automatically because we watch vaultProvider
    }
  }
}

final passwordHealthProvider = AsyncNotifierProvider<PasswordHealthNotifier, PasswordHealthState>(
  PasswordHealthNotifier.new,
);
