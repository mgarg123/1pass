import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_pass/core/sync/sync_provider.dart';
import 'package:one_pass/core/theme/app_theme.dart';
import 'package:one_pass/features/home/ui/home_shell_screen.dart';
import 'package:one_pass/features/vault/models/entry_type.dart';
import 'package:one_pass/features/vault/models/vault_entry.dart';
import 'package:one_pass/features/vault/providers/password_health_provider.dart';
import 'package:one_pass/features/vault/providers/vault_provider.dart';
import 'package:one_pass/features/vault/ui/vault_list_screen.dart';

class _FakeSyncNotifier extends SyncNotifier {
  @override
  SyncState build() => SyncState.synced;

  @override
  Future<void> triggerSync() async {}
}

class _FakeVaultNotifier extends VaultNotifier {
  final List<VaultEntry> _entries;
  _FakeVaultNotifier(this._entries);

  @override
  Future<List<VaultEntry>> build() async => _entries;
}

class _FakePasswordHealthNotifier extends PasswordHealthNotifier {
  @override
  Future<PasswordHealthState> build() async =>
      PasswordHealthState(items: const [], isLoading: false);
}

VaultEntry _makeEntry(String id, String title) {
  final now = DateTime.now().toUtc();
  return VaultEntry(
    id: id,
    type: EntryType.login,
    title: title,
    username: 'user@$id.example',
    password: 'StrongPassword#123',
    url: 'https://$id.example',
    tags: const ['work'],
    createdAt: now,
    updatedAt: now,
  );
}

Widget _buildTestApp({
  required List<VaultEntry> entries,
  VoidCallback? onLockVault,
  ThemeData? theme,
}) {
  return ProviderScope(
    overrides: [
      syncProvider.overrideWith(_FakeSyncNotifier.new),
      vaultProvider.overrideWith(() => _FakeVaultNotifier(entries)),
      passwordHealthProvider.overrideWith(_FakePasswordHealthNotifier.new),
    ],
    child: MaterialApp(
      theme: theme,
      home: HomeShellScreen(onLockVault: onLockVault),
    ),
  );
}

double _contrastRatio(Color foreground, Color background) {
  final l1 = foreground.computeLuminance();
  final l2 = background.computeLuminance();
  final lighter = l1 > l2 ? l1 : l2;
  final darker = l1 > l2 ? l2 : l1;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  testWidgets('renders bottom NavigationBar on mobile (< 840px) and switches tabs', (tester) async {
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      _buildTestApp(entries: [_makeEntry('alpha', 'Alpha Login')]),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('Select an item to view details'), findsNothing);

    expect(find.text('Vault'), findsOneWidget);
    expect(find.text('Generator'), findsOneWidget);
    expect(find.text('Security'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    await tester.tap(find.text('Security'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Password Health'), findsOneWidget);

    await tester.tap(find.text('Generator'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Vault'), findsOneWidget);
  });

  testWidgets('renders NavigationRail and Master-Detail split view on desktop (>= 840px)', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      _buildTestApp(
        entries: [
          _makeEntry('alpha', 'Alpha Login'),
          _makeEntry('beta', 'Beta Service'),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Select an item to view details'), findsOneWidget);
    expect(find.text('Alpha Login'), findsOneWidget);
    expect(find.text('Beta Service'), findsOneWidget);

    // Selecting an entry renders its detail view in the right pane alongside the list
    await tester.tap(find.text('Alpha Login'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Select an item to view details'), findsNothing);
    expect(find.text('Entry Details'), findsOneWidget);
    expect(find.text('My Vault'), findsOneWidget);
    expect(find.text('Beta Service'), findsOneWidget);
  });

  testWidgets('supports desktop keyboard shortcuts Ctrl+F, Esc, Ctrl+N, and Ctrl+L', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    int lockCalls = 0;
    await tester.pumpWidget(
      _buildTestApp(
        entries: [
          _makeEntry('alpha', 'Alpha Login'),
          _makeEntry('beta', 'Beta Service'),
        ],
        onLockVault: () => lockCalls++,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Select an entry first
    await tester.tap(find.text('Alpha Login'));
    await tester.pump();
    expect(find.text('Entry Details'), findsOneWidget);

    // Ctrl + F focuses search field
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    final searchField = tester.widget<TextField>(find.byType(TextField));
    expect(searchField.focusNode?.hasFocus, isTrue);

    // Type query to filter
    await tester.enterText(find.byType(TextField), 'Beta');
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(VaultListScreen),
        matching: find.text('Alpha Login'),
      ),
      findsNothing,
    );
    expect(find.text('Beta Service'), findsOneWidget);

    // Esc clears search query and closes detail selection
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('Alpha Login'), findsOneWidget);
    expect(find.text('Select an item to view details'), findsOneWidget);
    expect(find.text('Entry Details'), findsNothing);

    // Ctrl + L locks vault
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(lockCalls, 1);

    // Ctrl + N opens AddItemSheet
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Add to Vault'), findsOneWidget);
  });

  test('AppTheme dark theme defines accessible NavigationBar, NavigationRail, and onSecondaryContainer colors', () {
    final theme = AppTheme.darkTheme(useGoogleFonts: false);

    // Regression guard: onSecondaryContainer must not default to black on dark surfaces
    expect(theme.colorScheme.onSecondaryContainer, isNot(equals(Colors.black)));
    expect(
      _contrastRatio(theme.colorScheme.onSecondaryContainer, AppColors.navBar),
      greaterThan(7.0),
    );

    final selectedIcon = theme.navigationBarTheme.iconTheme?.resolve({WidgetState.selected});
    final unselectedIcon = theme.navigationBarTheme.iconTheme?.resolve({});
    final selectedLabel = theme.navigationBarTheme.labelTextStyle?.resolve({WidgetState.selected});
    final unselectedLabel = theme.navigationBarTheme.labelTextStyle?.resolve({});

    expect(selectedIcon?.color, isNotNull);
    expect(selectedIcon!.color, isNot(equals(Colors.black)));
    expect(_contrastRatio(selectedIcon.color!, AppColors.navBar), greaterThan(7.0));
    expect(_contrastRatio(unselectedIcon!.color!, AppColors.navBar), greaterThan(4.5));
    expect(_contrastRatio(selectedLabel!.color!, AppColors.navBar), greaterThan(7.0));
    expect(_contrastRatio(unselectedLabel!.color!, AppColors.navBar), greaterThan(4.5));

    expect(theme.navigationRailTheme.selectedIconTheme?.color, isNot(equals(Colors.black)));
    expect(
      _contrastRatio(theme.navigationRailTheme.selectedIconTheme!.color!, AppColors.navBar),
      greaterThan(7.0),
    );
  });

  testWidgets('bottom NavigationBar selected and unselected icons keep crisp non-black contrast across tab switches', (tester) async {
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      _buildTestApp(
        entries: [_makeEntry('alpha', 'Alpha Login')],
        theme: AppTheme.darkTheme(useGoogleFonts: false),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final navBarContext = tester.element(find.byType(NavigationBar));
    final navTheme = NavigationBarTheme.of(navBarContext);
    final resolvedSelectedIcon = navTheme.iconTheme?.resolve({WidgetState.selected});
    final resolvedUnselectedIcon = navTheme.iconTheme?.resolve({});

    expect(resolvedSelectedIcon?.color, isNot(equals(Colors.black)));
    expect(resolvedSelectedIcon!.color!.computeLuminance(), greaterThan(0.35));
    expect(resolvedUnselectedIcon!.color!.computeLuminance(), greaterThan(0.20));

    // Check the actual painted IconTheme on the selected Vault destination icon
    final vaultSelectedIconFinder = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.byIcon(Icons.shield_rounded),
    );
    expect(vaultSelectedIconFinder, findsOneWidget);
    final vaultIconTheme = IconTheme.of(tester.element(vaultSelectedIconFinder));
    expect(vaultIconTheme.color, isNot(equals(Colors.black)));
    expect(_contrastRatio(vaultIconTheme.color!, AppColors.navBar), greaterThan(7.0));

    // Switch to Security tab and verify its selected icon is also crisp and non-black
    await tester.tap(find.text('Security'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final securitySelectedIconFinder = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.byIcon(Icons.health_and_safety_rounded),
    );
    expect(securitySelectedIconFinder, findsOneWidget);
    final securityIconTheme = IconTheme.of(tester.element(securitySelectedIconFinder));
    expect(securityIconTheme.color, isNot(equals(Colors.black)));
    expect(_contrastRatio(securityIconTheme.color!, AppColors.navBar), greaterThan(7.0));
  });

  testWidgets('bottom NavigationBar maintains accessible contrast even under default MaterialApp theme', (tester) async {
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      _buildTestApp(entries: [_makeEntry('alpha', 'Alpha Login')]),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final selectedIconFinder = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.byIcon(Icons.shield_rounded),
    );
    expect(selectedIconFinder, findsOneWidget);
    final selectedIconTheme = IconTheme.of(tester.element(selectedIconFinder));
    expect(selectedIconTheme.color, isNot(equals(Colors.black)));
    expect(_contrastRatio(selectedIconTheme.color!, AppColors.navBar), greaterThan(7.0));
  });

  testWidgets('desktop NavigationRail keeps crisp non-black selected and unselected icon contrast', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      _buildTestApp(
        entries: [_makeEntry('alpha', 'Alpha Login')],
        theme: AppTheme.darkTheme(useGoogleFonts: false),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.selectedIconTheme?.color, isNotNull);
    expect(rail.selectedIconTheme!.color, isNot(equals(Colors.black)));
    expect(_contrastRatio(rail.selectedIconTheme!.color!, AppColors.navBar), greaterThan(7.0));
    expect(_contrastRatio(rail.unselectedIconTheme!.color!, AppColors.navBar), greaterThan(4.5));
  });
}
