import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/clipboard_util.dart';
import '../../auth/providers/auth_provider.dart';
import '../../generator/ui/generator_screen.dart';
import '../../settings/ui/settings_screen.dart';
import '../../vault/models/entry_type.dart';
import '../../vault/models/vault_entry.dart';
import '../../vault/providers/vault_provider.dart';
import '../../vault/ui/add_edit_entry_screen.dart';
import '../../vault/ui/credit_card/add_credit_card_screen.dart';
import '../../vault/ui/identity/view_identity_screen.dart';
import '../../vault/ui/password_health_screen.dart';
import '../../vault/ui/secure_note/view_secure_note_screen.dart';
import '../../vault/ui/vault_list_screen.dart';
import '../../vault/ui/view_entry_screen.dart';
import '../../vault/ui/widgets/add_item_sheet.dart';
import '../../vault/ui/widgets/entry_avatar_widget.dart';
import '../../vault/ui/wifi/view_wifi_screen.dart';

class HomeShellScreen extends ConsumerStatefulWidget {
  static const double desktopBreakpoint = 840.0;

  final VoidCallback? onLockVault;

  const HomeShellScreen({super.key, this.onLockVault});

  @override
  ConsumerState<HomeShellScreen> createState() => _HomeShellScreenState();
}

class _HomeShellScreenState extends ConsumerState<HomeShellScreen> {
  int _selectedIndex = 0;
  VaultEntry? _selectedEntry;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final FocusNode _shellFocusNode = FocusNode();

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    _shellFocusNode.dispose();
    super.dispose();
  }

  void _handleFocusSearch() {
    if (_selectedIndex != 0) {
      setState(() => _selectedIndex = 0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _searchFocusNode.requestFocus();
        }
      });
    } else {
      _searchFocusNode.requestFocus();
    }
  }

  void _handleNewItem() {
    AddItemSheet.show(context);
  }

  void _handleLockVault() {
    if (widget.onLockVault != null) {
      widget.onLockVault!();
      return;
    }
    ref.read(authProvider.notifier).lockVault();
  }

  void _handleEscape() {
    if (_searchController.text.isNotEmpty) {
      _searchController.clear();
    }
    if (_searchFocusNode.hasFocus) {
      _shellFocusNode.requestFocus();
    } else {
      _searchFocusNode.unfocus();
    }
    if (_selectedEntry != null) {
      setState(() => _selectedEntry = null);
    }
  }

  void _onDestinationSelected(int index) {
    if (_selectedIndex == index) return;
    HapticFeedback.selectionClick();
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final themePrimary = Theme.of(context).colorScheme.primary;
    final primaryColor = Theme.of(context).brightness == Brightness.dark
        ? themePrimary
        : AppColors.primary;
    final navBarTheme = AppTheme.navigationBarTheme(primaryColor);
    final navRailTheme = AppTheme.navigationRailTheme(primaryColor);
    final selectedIconAccent = AppTheme.selectedNavIconColor(primaryColor);

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.keyF, control: true): FocusSearchIntent(),
        SingleActivator(LogicalKeyboardKey.keyF, meta: true): FocusSearchIntent(),
        SingleActivator(LogicalKeyboardKey.keyN, control: true): NewVaultItemIntent(),
        SingleActivator(LogicalKeyboardKey.keyN, meta: true): NewVaultItemIntent(),
        SingleActivator(LogicalKeyboardKey.keyL, control: true): LockVaultIntent(),
        SingleActivator(LogicalKeyboardKey.keyL, meta: true): LockVaultIntent(),
        SingleActivator(LogicalKeyboardKey.escape): ClearSearchOrSelectionIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          FocusSearchIntent: CallbackAction<FocusSearchIntent>(
            onInvoke: (_) {
              _handleFocusSearch();
              return null;
            },
          ),
          NewVaultItemIntent: CallbackAction<NewVaultItemIntent>(
            onInvoke: (_) {
              _handleNewItem();
              return null;
            },
          ),
          LockVaultIntent: CallbackAction<LockVaultIntent>(
            onInvoke: (_) {
              _handleLockVault();
              return null;
            },
          ),
          ClearSearchOrSelectionIntent: CallbackAction<ClearSearchOrSelectionIntent>(
            onInvoke: (_) {
              _handleEscape();
              return null;
            },
          ),
        },
        child: Focus(
          focusNode: _shellFocusNode,
          autofocus: true,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= HomeShellScreen.desktopBreakpoint;

              if (isWide) {
                return Scaffold(
                  backgroundColor: AppColors.canvas,
                  body: Row(
                    children: [
                      NavigationRailTheme(
                        data: navRailTheme,
                        child: NavigationRail(
                          selectedIndex: _selectedIndex,
                          onDestinationSelected: _onDestinationSelected,
                          backgroundColor: navRailTheme.backgroundColor,
                          indicatorColor: navRailTheme.indicatorColor,
                          indicatorShape: navRailTheme.indicatorShape,
                          minWidth: navRailTheme.minWidth,
                          labelType: NavigationRailLabelType.all,
                          selectedIconTheme: navRailTheme.selectedIconTheme,
                          unselectedIconTheme: navRailTheme.unselectedIconTheme,
                          selectedLabelTextStyle: navRailTheme.selectedLabelTextStyle,
                          unselectedLabelTextStyle: navRailTheme.unselectedLabelTextStyle,
                          leading: Padding(
                            padding: const EdgeInsets.only(top: 14, bottom: 20),
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    primaryColor.withValues(alpha: 0.28),
                                    primaryColor.withValues(alpha: 0.12),
                                  ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: primaryColor.withValues(alpha: 0.42),
                                  width: 1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: primaryColor.withValues(alpha: 0.2),
                                    blurRadius: 14,
                                    spreadRadius: -2,
                                  ),
                                ],
                              ),
                              child: Icon(
                                Icons.shield_rounded,
                                color: selectedIconAccent,
                                size: 22,
                              ),
                            ),
                          ),
                          trailing: Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 18),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceElevated,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: AppColors.border),
                                  ),
                                  child: IconButton(
                                    icon: const Icon(
                                      Icons.lock_outline_rounded,
                                      color: AppColors.textSecondary,
                                      size: 20,
                                    ),
                                    tooltip: 'Lock Vault',
                                    onPressed: _handleLockVault,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          destinations: const [
                            NavigationRailDestination(
                              icon: Icon(Icons.shield_outlined),
                              selectedIcon: Icon(Icons.shield_rounded),
                              label: Text('Vault'),
                            ),
                            NavigationRailDestination(
                              icon: Icon(Icons.password_outlined),
                              selectedIcon: Icon(Icons.password_rounded),
                              label: Text('Generator'),
                            ),
                            NavigationRailDestination(
                              icon: Icon(Icons.health_and_safety_outlined),
                              selectedIcon: Icon(Icons.health_and_safety_rounded),
                              label: Text('Security'),
                            ),
                            NavigationRailDestination(
                              icon: Icon(Icons.settings_outlined),
                              selectedIcon: Icon(Icons.settings_rounded),
                              label: Text('Settings'),
                            ),
                          ],
                        ),
                      ),
                      const VerticalDivider(
                        width: 1,
                        thickness: 1,
                        color: AppColors.border,
                      ),
                      Expanded(
                        child: _buildTabContent(
                          isWide: true,
                          availableWidth: constraints.maxWidth,
                          primaryColor: primaryColor,
                        ),
                      ),
                    ],
                  ),
                );
              }

              return Scaffold(
                backgroundColor: AppColors.canvas,
                body: _buildTabContent(
                  isWide: false,
                  availableWidth: constraints.maxWidth,
                  primaryColor: primaryColor,
                ),
                bottomNavigationBar: Container(
                  decoration: const BoxDecoration(
                    color: AppColors.navBar,
                    border: Border(
                      top: BorderSide(color: AppColors.border, width: 1),
                    ),
                  ),
                  child: NavigationBarTheme(
                    data: navBarTheme,
                    child: NavigationBar(
                      selectedIndex: _selectedIndex,
                      onDestinationSelected: _onDestinationSelected,
                      backgroundColor: navBarTheme.backgroundColor,
                      surfaceTintColor: Colors.transparent,
                      indicatorColor: navBarTheme.indicatorColor,
                      indicatorShape: navBarTheme.indicatorShape,
                      height: navBarTheme.height,
                      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.shield_outlined),
                          selectedIcon: Icon(Icons.shield_rounded),
                          label: 'Vault',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.password_outlined),
                          selectedIcon: Icon(Icons.password_rounded),
                          label: 'Generator',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.health_and_safety_outlined),
                          selectedIcon: Icon(Icons.health_and_safety_rounded),
                          label: 'Security',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.settings_outlined),
                          selectedIcon: Icon(Icons.settings_rounded),
                          label: 'Settings',
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildTabContent({
    required bool isWide,
    required double availableWidth,
    required Color primaryColor,
  }) {
    switch (_selectedIndex) {
      case 0:
        return _buildVaultTab(
          isWide: isWide,
          availableWidth: availableWidth,
          primaryColor: primaryColor,
        );
      case 1:
        return const GeneratorScreen(isStandalone: true);
      case 2:
        return const PasswordHealthScreen();
      case 3:
        return const SettingsScreen();
      default:
        return _buildVaultTab(
          isWide: isWide,
          availableWidth: availableWidth,
          primaryColor: primaryColor,
        );
    }
  }

  Widget _buildVaultTab({
    required bool isWide,
    required double availableWidth,
    required Color primaryColor,
  }) {
    if (!isWide) {
      return VaultListScreen(
        searchController: _searchController,
        searchFocusNode: _searchFocusNode,
        showSettingsAction: false,
        autofocusShortcuts: false,
      );
    }

    final asyncEntries = ref.watch(vaultProvider);
    final entries = asyncEntries.value ?? const <VaultEntry>[];
    final activeSelectedEntry = _selectedEntry == null
        ? null
        : entries.cast<VaultEntry?>().firstWhere(
              (e) => e?.id == _selectedEntry!.id,
              orElse: () => null,
            );
    final masterWidth = availableWidth >= 1120 ? 410.0 : 350.0;

    return Row(
      children: [
        SizedBox(
          width: masterWidth,
          child: VaultListScreen(
            searchController: _searchController,
            searchFocusNode: _searchFocusNode,
            selectedEntryId: activeSelectedEntry?.id,
            onEntrySelected: (entry) {
              setState(() => _selectedEntry = entry);
            },
            onEscapePressed: () {
              if (_searchFocusNode.hasFocus) {
                _shellFocusNode.requestFocus();
              }
              if (_selectedEntry != null) {
                setState(() => _selectedEntry = null);
              }
            },
            showSettingsAction: false,
            showLockAction: false,
            autofocusShortcuts: false,
          ),
        ),
        const VerticalDivider(
          width: 1,
          thickness: 1,
          color: AppColors.border,
        ),
        Expanded(
          child: activeSelectedEntry == null
              ? _buildEmptySelectionPlaceholder(primaryColor)
              : _buildDetailPane(activeSelectedEntry),
        ),
      ],
    );
  }

  Widget _buildEmptySelectionPlaceholder(Color primaryColor) {
    final accentIcon = AppTheme.selectedNavIconColor(primaryColor);

    return Container(
      color: AppColors.canvas,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          primaryColor.withValues(alpha: 0.24),
                          primaryColor.withValues(alpha: 0.08),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: primaryColor.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Icon(
                      Icons.lock_open_rounded,
                      size: 34,
                      color: accentIcon,
                    ),
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'Select an item to view details',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Choose an entry from the list or use a quick keyboard shortcut to search, create, or lock.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13.5,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 22),
                  FilledButton.icon(
                    onPressed: _handleNewItem,
                    style: FilledButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text(
                      'New Vault Item',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                    ),
                  ),
                  const SizedBox(height: 22),
                  const Divider(color: AppColors.border, height: 1),
                  const SizedBox(height: 18),
                  const Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      _ShortcutChip(keys: 'Ctrl/Cmd + F', label: 'Search'),
                      _ShortcutChip(keys: 'Ctrl/Cmd + N', label: 'New Item'),
                      _ShortcutChip(keys: 'Ctrl/Cmd + L', label: 'Lock'),
                      _ShortcutChip(keys: 'Esc', label: 'Clear'),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDetailPane(VaultEntry entry) {
    switch (entry.type) {
      case EntryType.creditCard:
        return _CreditCardDetailPane(
          key: ValueKey(entry.id),
          entry: entry,
        );
      case EntryType.login:
      case EntryType.authenticator:
        return ViewEntryScreen(
          key: ValueKey(entry.id),
          entry: entry,
        );
      case EntryType.secureNote:
        return ViewSecureNoteScreen(
          key: ValueKey(entry.id),
          entry: entry,
        );
      case EntryType.wifi:
        return ViewWifiScreen(
          key: ValueKey(entry.id),
          entry: entry,
        );
      case EntryType.identity:
        return ViewIdentityScreen(
          key: ValueKey(entry.id),
          entry: entry,
        );
      case EntryType.passkey:
        return AddEditEntryScreen(
          key: ValueKey(entry.id),
          entry: entry,
        );
    }
  }
}

class _ShortcutChip extends StatelessWidget {
  final String keys;
  final String label;

  const _ShortcutChip({required this.keys, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.surfaceHighlight,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.borderStrong),
            ),
            child: Text(
              keys,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                fontFamily: 'monospace',
              ),
            ),
          ),
          const SizedBox(width: 7),
          Text(
            label,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _CreditCardDetailPane extends StatefulWidget {
  final VaultEntry entry;

  const _CreditCardDetailPane({super.key, required this.entry});

  @override
  State<_CreditCardDetailPane> createState() => _CreditCardDetailPaneState();
}

class _CreditCardDetailPaneState extends State<_CreditCardDetailPane> {
  bool _obscureCardNumber = true;
  bool _obscureCvv = true;
  bool _obscurePin = true;

  void _copy(String value, String label) {
    HapticFeedback.lightImpact();
    ClipboardUtil.copyTemporary(value);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied to clipboard')),
    );
  }

  String _maskedCardNumber(String number) {
    final clean = number.replaceAll(RegExp(r'\s+'), '');
    if (clean.length <= 4) return '••••';
    return '•••• •••• •••• ${clean.substring(clean.length - 4)}';
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final fields = <Widget>[];

    void addField(Widget tile) {
      if (fields.isNotEmpty) {
        fields.add(const Divider(height: 1, thickness: 0.8, color: AppColors.border));
      }
      fields.add(tile);
    }

    if (entry.cardholderName != null && entry.cardholderName!.isNotEmpty) {
      addField(
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          title: const Text('Cardholder', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          subtitle: Text(
            entry.cardholderName!,
            style: const TextStyle(color: AppColors.textPrimary, fontSize: 15.5, fontWeight: FontWeight.w500),
          ),
          trailing: IconButton(
            icon: const Icon(Icons.copy_rounded, color: AppColors.textSecondary, size: 19),
            tooltip: 'Copy Cardholder',
            onPressed: () => _copy(entry.cardholderName!, 'Cardholder'),
          ),
        ),
      );
    }

    if (entry.cardNumber != null && entry.cardNumber!.isNotEmpty) {
      addField(
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          title: const Text('Card Number', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          subtitle: Text(
            _obscureCardNumber ? _maskedCardNumber(entry.cardNumber!) : entry.cardNumber!,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15.5,
              fontFamily: 'monospace',
              letterSpacing: 0.6,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: Icon(
                  _obscureCardNumber ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  color: AppColors.textSecondary,
                  size: 19,
                ),
                onPressed: () => setState(() => _obscureCardNumber = !_obscureCardNumber),
              ),
              IconButton(
                icon: const Icon(Icons.copy_rounded, color: AppColors.textSecondary, size: 19),
                tooltip: 'Copy Card Number',
                onPressed: () => _copy(entry.cardNumber!, 'Card Number'),
              ),
            ],
          ),
        ),
      );
    }

    if (entry.expiryDate != null && entry.expiryDate!.isNotEmpty) {
      addField(
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          title: const Text('Expiry Date', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          subtitle: Text(
            entry.expiryDate!,
            style: const TextStyle(color: AppColors.textPrimary, fontSize: 15.5, fontWeight: FontWeight.w500),
          ),
        ),
      );
    }

    if (entry.cvv != null && entry.cvv!.isNotEmpty) {
      addField(
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          title: const Text('CVV', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          subtitle: Text(
            _obscureCvv ? '•••' : entry.cvv!,
            style: const TextStyle(color: AppColors.textPrimary, fontSize: 15.5, fontFamily: 'monospace'),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: Icon(
                  _obscureCvv ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  color: AppColors.textSecondary,
                  size: 19,
                ),
                onPressed: () => setState(() => _obscureCvv = !_obscureCvv),
              ),
              IconButton(
                icon: const Icon(Icons.copy_rounded, color: AppColors.textSecondary, size: 19),
                tooltip: 'Copy CVV',
                onPressed: () => _copy(entry.cvv!, 'CVV'),
              ),
            ],
          ),
        ),
      );
    }

    if (entry.pin != null && entry.pin!.isNotEmpty) {
      addField(
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          title: const Text('PIN', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          subtitle: Text(
            _obscurePin ? '••••' : entry.pin!,
            style: const TextStyle(color: AppColors.textPrimary, fontSize: 15.5, fontFamily: 'monospace'),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: Icon(
                  _obscurePin ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  color: AppColors.textSecondary,
                  size: 19,
                ),
                onPressed: () => setState(() => _obscurePin = !_obscurePin),
              ),
              IconButton(
                icon: const Icon(Icons.copy_rounded, color: AppColors.textSecondary, size: 19),
                tooltip: 'Copy PIN',
                onPressed: () => _copy(entry.pin!, 'PIN'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.canvas,
        title: const Text('Card Details'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton(
              icon: const Icon(Icons.edit_outlined, size: 20),
              tooltip: 'Edit',
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => AddCreditCardScreen(entry: entry)),
                );
              },
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        entry.type.color.withValues(alpha: 0.16),
                        AppColors.surface,
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    children: [
                      EntryAvatarWidget(entry: entry, size: 58),
                      const SizedBox(height: 14),
                      Text(
                        entry.title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                      if (entry.bankName != null && entry.bankName!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          entry.bankName!,
                          style: const TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
                        ),
                      ],
                    ],
                  ),
                ),
                if (fields.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Column(children: fields),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
