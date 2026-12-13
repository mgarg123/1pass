import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_pass/core/sync/sync_provider.dart';
import 'package:one_pass/features/vault/models/entry_type.dart';
import 'package:one_pass/features/vault/models/vault_entry.dart';
import 'package:one_pass/features/vault/providers/password_health_provider.dart';
import 'package:one_pass/features/vault/providers/vault_provider.dart';
import 'package:one_pass/features/vault/ui/vault_list_screen.dart';

class _FakeSyncNotifier extends SyncNotifier {
  final SyncState initial;
  _FakeSyncNotifier(this.initial);

  @override
  SyncState build() => initial;

  @override
  Future<void> triggerSync() async {}
}

class _FakeVaultNotifier extends VaultNotifier {
  int buildCalls = 0;
  final Future<List<VaultEntry>> Function(int call) onBuild;

  _FakeVaultNotifier(this.onBuild);

  @override
  Future<List<VaultEntry>> build() {
    buildCalls++;
    return onBuild(buildCalls);
  }
}

class _FakePasswordHealthNotifier extends PasswordHealthNotifier {
  @override
  Future<PasswordHealthState> build() async =>
      PasswordHealthState(items: const [], isLoading: false);
}

VaultEntry _makeEntry({
  required String id,
  required String title,
  bool isFavorite = false,
  List<String> tags = const [],
}) {
  final now = DateTime.now().toUtc();
  return VaultEntry(
    id: id,
    type: EntryType.login,
    title: title,
    username: 'user@$id.com',
    password: 'StrongPassword#123',
    tags: tags,
    createdAt: now,
    updatedAt: now,
    isFavorite: isFavorite,
  );
}

void main() {
  testWidgets('displays Offline chip when SyncState is offline', (tester) async {
    final vaultNotifier = _FakeVaultNotifier((_) async => [
          _makeEntry(id: '1', title: 'Alpha'),
        ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          syncProvider.overrideWith(() => _FakeSyncNotifier(SyncState.offline)),
          vaultProvider.overrideWith(() => vaultNotifier),
          passwordHealthProvider.overrideWith(_FakePasswordHealthNotifier.new),
        ],
        child: const MaterialApp(home: VaultListScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Offline'), findsOneWidget);
  });

  testWidgets('shows safe error card with Retry button instead of raw error', (tester) async {
    var shouldFail = true;
    final vaultNotifier = _FakeVaultNotifier((call) async {
      if (shouldFail) {
        throw Exception('sensitive-internal-error');
      }
      return [_makeEntry(id: '1', title: 'Recovered Entry')];
    });

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          syncProvider.overrideWith(() => _FakeSyncNotifier(SyncState.synced)),
          vaultProvider.overrideWith(() => vaultNotifier),
          passwordHealthProvider.overrideWith(_FakePasswordHealthNotifier.new),
        ],
        child: const MaterialApp(home: VaultListScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Unable to Load Vault'), findsOneWidget);
    expect(find.textContaining('sensitive-internal-error'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);

    shouldFail = false;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(vaultNotifier.buildCalls, 2);
    expect(find.text('Recovered Entry'), findsOneWidget);
  });

  testWidgets('avoids duplicating favorites in A-Z buckets and renders tags bar', (tester) async {
    final vaultNotifier = _FakeVaultNotifier((_) async => [
          _makeEntry(id: '1', title: 'Pinned Service', isFavorite: true, tags: const ['work']),
          _makeEntry(id: '2', title: 'Beta Service', isFavorite: false, tags: const ['personal']),
        ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          syncProvider.overrideWith(() => _FakeSyncNotifier(SyncState.synced)),
          vaultProvider.overrideWith(() => vaultNotifier),
          passwordHealthProvider.overrideWith(_FakePasswordHealthNotifier.new),
        ],
        child: const MaterialApp(home: VaultListScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('FAVORITES'), findsOneWidget);
    expect(find.text('Pinned Service'), findsOneWidget);
    expect(find.text('P (1)'), findsNothing);
    expect(find.text('B (1)'), findsOneWidget);

    await tester.tap(find.byTooltip('Filter by Tag'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('work'), findsOneWidget);
  });
}
