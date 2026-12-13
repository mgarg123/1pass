import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/sync/sync_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/clipboard_util.dart';
import '../../auth/providers/auth_provider.dart';
import '../../settings/ui/settings_screen.dart';
import '../models/entry_type.dart';
import '../models/vault_entry.dart';
import '../providers/vault_provider.dart';
import '../utils/totp_util.dart';
import 'add_edit_entry_screen.dart';
import 'credit_card/add_credit_card_screen.dart';
import 'identity/view_identity_screen.dart';
import 'secure_note/view_secure_note_screen.dart';
import 'view_entry_screen.dart';
import 'widgets/add_item_sheet.dart';
import 'widgets/entry_avatar_widget.dart';
import 'widgets/totp_live_subtitle.dart';
import 'widgets/vault_category_chips.dart';
import 'widgets/vault_favorites_carousel.dart';
import 'widgets/vault_health_banner.dart';
import 'widgets/vault_overview_strip.dart';
import 'wifi/view_wifi_screen.dart';

enum SortOption { alphabetical, recentlyAdded }

class FocusSearchIntent extends Intent {
  const FocusSearchIntent();
}

class NewVaultItemIntent extends Intent {
  const NewVaultItemIntent();
}

class LockVaultIntent extends Intent {
  const LockVaultIntent();
}

class ClearSearchOrSelectionIntent extends Intent {
  const ClearSearchOrSelectionIntent();
}

class VaultListScreen extends ConsumerStatefulWidget {
  final ValueChanged<VaultEntry>? onEntrySelected;
  final String? selectedEntryId;
  final TextEditingController? searchController;
  final FocusNode? searchFocusNode;
  final VoidCallback? onEscapePressed;
  final bool showSettingsAction;
  final bool showLockAction;
  final bool autofocusShortcuts;

  const VaultListScreen({
    super.key,
    this.onEntrySelected,
    this.selectedEntryId,
    this.searchController,
    this.searchFocusNode,
    this.onEscapePressed,
    this.showSettingsAction = true,
    this.showLockAction = true,
    this.autofocusShortcuts = true,
  });

  @override
  ConsumerState<VaultListScreen> createState() => _VaultListScreenState();
}

class _VaultListScreenState extends ConsumerState<VaultListScreen> {
  TextEditingController? _ownedSearchController;
  FocusNode? _ownedSearchFocusNode;
  final FocusNode _shellFocusNode = FocusNode();
  String _searchQuery = '';
  bool _isSearchFocused = false;
  String? _selectedTag;
  bool _showTags = false;
  String _selectedCategory = 'all';
  SortOption _sortOption = SortOption.alphabetical;

  TextEditingController get _searchController =>
      widget.searchController ?? (_ownedSearchController ??= TextEditingController());

  FocusNode get _searchFocusNode =>
      widget.searchFocusNode ?? (_ownedSearchFocusNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _searchQuery = _searchController.text.trim().toLowerCase();
    _searchController.addListener(_onSearchControllerChanged);
    _isSearchFocused = _searchFocusNode.hasFocus;
    _searchFocusNode.addListener(_onSearchFocusChanged);
  }

  @override
  void didUpdateWidget(covariant VaultListScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchController != widget.searchController) {
      (oldWidget.searchController ?? _ownedSearchController)
          ?.removeListener(_onSearchControllerChanged);
      _searchController.addListener(_onSearchControllerChanged);
      _searchQuery = _searchController.text.trim().toLowerCase();
    }
    if (oldWidget.searchFocusNode != widget.searchFocusNode) {
      (oldWidget.searchFocusNode ?? _ownedSearchFocusNode)
          ?.removeListener(_onSearchFocusChanged);
      _searchFocusNode.addListener(_onSearchFocusChanged);
      _isSearchFocused = _searchFocusNode.hasFocus;
    }
  }

  void _onSearchControllerChanged() {
    final normalized = _searchController.text.trim().toLowerCase();
    if (_searchQuery != normalized && mounted) {
      setState(() => _searchQuery = normalized);
    }
  }

  void _onSearchFocusChanged() {
    final focused = _searchFocusNode.hasFocus;
    if (_isSearchFocused != focused && mounted) {
      setState(() => _isSearchFocused = focused);
    }
  }

  void _copyToClipboard(String text, String label) {
    HapticFeedback.lightImpact();
    ClipboardUtil.copyTemporary(text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied to clipboard'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _searchQuery = '');
  }

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _selectedTag = null;
      _selectedCategory = 'all';
    });
  }

  void _showSortBottomSheet() {
    HapticFeedback.lightImpact();
    final primaryColor = Theme.of(context).brightness == Brightness.dark
        ? Theme.of(context).colorScheme.primary
        : AppColors.primary;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const Text(
                'Sort Vault Items',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Choose how items are organized in your vault.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),
              _buildSortOptionTile(
                title: 'Alphabetical (A → Z)',
                subtitle: 'Grouped by letter with favorites pinned',
                icon: Icons.sort_by_alpha_rounded,
                isSelected: _sortOption == SortOption.alphabetical,
                onTap: () {
                  setState(() => _sortOption = SortOption.alphabetical);
                  Navigator.pop(ctx);
                },
                primaryColor: primaryColor,
              ),
              const SizedBox(height: 10),
              _buildSortOptionTile(
                title: 'Recently Added',
                subtitle: 'Newest entries shown first',
                icon: Icons.access_time_rounded,
                isSelected: _sortOption == SortOption.recentlyAdded,
                onTap: () {
                  setState(() => _sortOption = SortOption.recentlyAdded);
                  Navigator.pop(ctx);
                },
                primaryColor: primaryColor,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSortOptionTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
    required Color primaryColor,
  }) {
    final accentIcon = AppTheme.selectedNavIconColor(primaryColor);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            color: isSelected
                ? primaryColor.withValues(alpha: 0.16)
                : AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected
                  ? primaryColor.withValues(alpha: 0.7)
                  : AppColors.border,
              width: isSelected ? 1.2 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: isSelected
                      ? primaryColor.withValues(alpha: 0.22)
                      : Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  icon,
                  color: isSelected ? accentIcon : AppColors.textSecondary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: isSelected ? AppColors.textPrimary : Colors.white70,
                        fontSize: 14.5,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (isSelected)
                Icon(Icons.check_circle_rounded, color: accentIcon, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchControllerChanged);
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _ownedSearchController?.dispose();
    _ownedSearchFocusNode?.dispose();
    _shellFocusNode.dispose();
    ClipboardUtil.cancelTimer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final asyncEntries = ref.watch(vaultProvider);
    final syncState = ref.watch(syncProvider);
    final primaryColor = Theme.of(context).brightness == Brightness.dark
        ? Theme.of(context).colorScheme.primary
        : AppColors.primary;
    final accentIcon = AppTheme.selectedNavIconColor(primaryColor);

    final entries = asyncEntries.value ?? [];
    final loginCount = entries.where((e) => e.type == EntryType.login).length;
    final noteCount = entries.where((e) => e.type == EntryType.secureNote).length;
    final cardCount = entries.where((e) => e.type == EntryType.creditCard).length;
    final wifiCount = entries.where((e) => e.type == EntryType.wifi).length;
    final identityCount = entries.where((e) => e.type == EntryType.identity).length;
    final totpCount = entries.where((e) => e.type == EntryType.authenticator).length;
    final passkeyCount = entries
        .where((e) => e.passkeyPrivateKey != null && e.passkeyPrivateKey!.isNotEmpty)
        .length;
    final totalCount = entries.length;

    final counts = {
      'all': totalCount,
      'login': loginCount,
      'note': noteCount,
      'card': cardCount,
      'wifi': wifiCount,
      'identity': identityCount,
      'totp': totpCount,
      'passkey': passkeyCount,
    };

    final effectiveCategory =
        (_selectedCategory != 'all' && (counts[_selectedCategory] ?? 0) == 0)
            ? 'all'
            : _selectedCategory;

    final favorites = entries.where((e) => e.isFavorite).toList();
    final isSearchActive = _isSearchFocused || _searchQuery.isNotEmpty;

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
              _searchFocusNode.requestFocus();
              return null;
            },
          ),
          NewVaultItemIntent: CallbackAction<NewVaultItemIntent>(
            onInvoke: (_) {
              AddItemSheet.show(context);
              return null;
            },
          ),
          LockVaultIntent: CallbackAction<LockVaultIntent>(
            onInvoke: (_) {
              ref.read(authProvider.notifier).lockVault();
              return null;
            },
          ),
          ClearSearchOrSelectionIntent: CallbackAction<ClearSearchOrSelectionIntent>(
            onInvoke: (_) {
              _clearSearch();
              if (widget.onEscapePressed != null) {
                widget.onEscapePressed!();
              } else if (_searchFocusNode.hasFocus) {
                _shellFocusNode.requestFocus();
              } else {
                _searchFocusNode.unfocus();
              }
              return null;
            },
          ),
        },
        child: Focus(
          focusNode: _shellFocusNode,
          autofocus: widget.autofocusShortcuts,
          child: Scaffold(
            backgroundColor: AppColors.canvas,
            appBar: AppBar(
              backgroundColor: AppColors.canvas,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              centerTitle: false,
              titleSpacing: 16,
              title: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          primaryColor.withValues(alpha: 0.28),
                          primaryColor.withValues(alpha: 0.12),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: primaryColor.withValues(alpha: 0.42),
                      ),
                    ),
                    child: Icon(Icons.shield_rounded, color: accentIcon, size: 17),
                  ),
                  const SizedBox(width: 10),
                  const Flexible(
                    child: Text(
                      'My Vault',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 21,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _buildSyncIndicator(syncState, primaryColor),
                ],
              ).animate().fadeIn(duration: 280.ms).slideX(begin: -0.04, end: 0),
              actions: [
                if (widget.showSettingsAction)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _buildHeaderActionButton(
                      icon: Icons.settings_outlined,
                      tooltip: 'Settings',
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const SettingsScreen()),
                        );
                      },
                    ),
                  ),
                if (widget.showLockAction)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: _buildHeaderActionButton(
                      icon: Icons.lock_outline_rounded,
                      tooltip: 'Lock Vault',
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        ref.read(authProvider.notifier).lockVault();
                      },
                    ),
                  ),
                if (!widget.showLockAction && !widget.showSettingsAction)
                  const SizedBox(width: 8),
              ],
            ),
            body: Column(
              children: [
                // ── Search & Filter Bar ──
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        color: isSearchActive
                            ? primaryColor.withValues(alpha: 0.65)
                            : AppColors.border,
                        width: isSearchActive ? 1.3 : 1,
                      ),
                      boxShadow: isSearchActive
                          ? [
                              BoxShadow(
                                color: primaryColor.withValues(alpha: 0.16),
                                blurRadius: 14,
                                spreadRadius: -2,
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: 13, right: 10),
                          child: Icon(
                            Icons.search_rounded,
                            color: isSearchActive ? accentIcon : AppColors.textMuted,
                            size: 20,
                          ),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            focusNode: _searchFocusNode,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 14.5,
                            ),
                            cursorColor: accentIcon,
                            decoration: const InputDecoration(
                              hintText: 'Search logins, cards, notes...',
                              hintStyle: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 14,
                              ),
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(vertical: 12),
                            ),
                            onChanged: (val) =>
                                setState(() => _searchQuery = val.trim().toLowerCase()),
                          ),
                        ),
                        if (_searchQuery.isNotEmpty)
                          IconButton(
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: AppColors.textSecondary,
                            ),
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Clear Search',
                            onPressed: _clearSearch,
                          ),
                        _buildSearchControlButton(
                          icon: _showTags ? Icons.label_rounded : Icons.label_outline_rounded,
                          tooltip: 'Filter by Tag',
                          isActive: _showTags || _selectedTag != null,
                          primaryColor: primaryColor,
                          accentIcon: accentIcon,
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            setState(() => _showTags = !_showTags);
                          },
                        ),
                        _buildSearchControlButton(
                          icon: Icons.swap_vert_rounded,
                          tooltip: 'Sort Items',
                          isActive: _sortOption == SortOption.recentlyAdded,
                          primaryColor: primaryColor,
                          accentIcon: accentIcon,
                          onPressed: _showSortBottomSheet,
                        ),
                        const SizedBox(width: 6),
                      ],
                    ),
                  ),
                ),

                // ── Expandable Tag Bar ──
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeInOut,
                  child: _showTags
                      ? _buildTagsBar(entries, primaryColor, accentIcon)
                      : const SizedBox.shrink(),
                ),

                // ── Main Content with Pull to Refresh ──
                Expanded(
                  child: RefreshIndicator(
                    color: accentIcon,
                    backgroundColor: AppColors.surfaceElevated,
                    onRefresh: () async {
                      await ref.read(syncProvider.notifier).triggerSync();
                    },
                    child: asyncEntries.when(
                      loading: () => Center(
                        child: CircularProgressIndicator(color: accentIcon),
                      ),
                      error: (err, st) => _buildErrorState(primaryColor),
                      data: (allEntries) {
                        if (allEntries.isEmpty) {
                          return _buildEmptyVaultState(primaryColor, accentIcon);
                        }

                        final showFavoritesCarousel = _searchQuery.isEmpty &&
                            effectiveCategory == 'all' &&
                            _selectedTag == null &&
                            favorites.isNotEmpty;

                        return CustomScrollView(
                          physics: const AlwaysScrollableScrollPhysics(
                            parent: BouncingScrollPhysics(),
                          ),
                          slivers: [
                            // 1. Compact Overview & Sort Strip
                            if (_searchQuery.isEmpty)
                              SliverToBoxAdapter(
                                child: VaultOverviewStrip(
                                  totalCount: totalCount,
                                  favoriteCount: favorites.length,
                                  activeTag: _selectedTag,
                                  sortLabel: _sortOption == SortOption.recentlyAdded
                                      ? 'Recent'
                                      : 'A–Z',
                                  isCustomSort: _sortOption == SortOption.recentlyAdded,
                                  onClearTag: () => setState(() => _selectedTag = null),
                                  onSortTap: _showSortBottomSheet,
                                ),
                              ),

                            // 2. Vault Health Banner
                            if (_searchQuery.isEmpty)
                              const SliverToBoxAdapter(child: VaultHealthBanner()),

                            // 3. Favorites Carousel
                            if (showFavoritesCarousel)
                              SliverToBoxAdapter(
                                child: VaultFavoritesCarousel(
                                  favorites: favorites,
                                  onItemTap: _navigateToDetail,
                                  onCopy: _copyToClipboard,
                                ),
                              ),

                            // 4. Category Filter Chips
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: VaultCategoryChips(
                                  selectedCategory: effectiveCategory,
                                  onCategorySelected: (cat) =>
                                      setState(() => _selectedCategory = cat),
                                  counts: counts,
                                ),
                              ),
                            ),

                            // 5. Grouped or Flat Item List
                            _buildItemsSliver(
                              allEntries,
                              primaryColor,
                              accentIcon,
                              effectiveCategory,
                              excludeFavoritesFromGrouping: showFavoritesCarousel,
                            ),

                            // Bottom spacing for FAB
                            const SliverToBoxAdapter(
                              child: SizedBox(height: 96),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
            floatingActionButton: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: primaryColor.withValues(alpha: 0.36),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: FloatingActionButton.extended(
                onPressed: () => AddItemSheet.show(context),
                backgroundColor: primaryColor,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                icon: const Icon(Icons.add_rounded, size: 22),
                label: const Text(
                  'Add Item',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ).animate().scale(delay: 200.ms, duration: 300.ms, curve: Curves.easeOutBack),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderActionButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: IconButton(
        padding: EdgeInsets.zero,
        icon: Icon(icon, color: AppColors.textSecondary, size: 19),
        tooltip: tooltip,
        onPressed: onPressed,
      ),
    );
  }

  Widget _buildSearchControlButton({
    required IconData icon,
    required String tooltip,
    required bool isActive,
    required Color primaryColor,
    required Color accentIcon,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
      icon: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: isActive ? primaryColor.withValues(alpha: 0.2) : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Icon(
          icon,
          color: isActive ? accentIcon : AppColors.textSecondary,
          size: 19,
        ),
      ),
    );
  }

  Widget _buildSyncIndicator(SyncState syncState, Color primaryColor) {
    switch (syncState) {
      case SyncState.synced:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
          decoration: BoxDecoration(
            color: AppColors.success.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.success.withValues(alpha: 0.26)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_done_rounded, color: AppColors.success, size: 13),
              SizedBox(width: 4),
              Text(
                'Synced',
                style: TextStyle(
                  color: AppColors.success,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );
      case SyncState.syncing:
        return SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppTheme.selectedNavIconColor(primaryColor),
          ),
        );
      case SyncState.failed:
        return InkWell(
          onTap: () => ref.read(syncProvider.notifier).triggerSync(),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
            decoration: BoxDecoration(
              color: AppColors.danger.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.sync_problem_rounded, color: AppColors.danger, size: 13),
                SizedBox(width: 4),
                Text(
                  'Retry',
                  style: TextStyle(
                    color: AppColors.danger,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        );
      case SyncState.offline:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
          decoration: BoxDecoration(
            color: AppColors.warning.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, color: AppColors.warning, size: 13),
              SizedBox(width: 4),
              Text(
                'Offline',
                style: TextStyle(
                  color: AppColors.warning,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );
      case SyncState.disabled:
        return const SizedBox.shrink();
    }
  }

  Widget _buildTagsBar(List<VaultEntry> entries, Color primaryColor, Color accentIcon) {
    final allTags = entries.expand((e) => e.tags).toSet().toList()..sort();
    if (allTags.isEmpty) return const SizedBox.shrink();

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: const BoxDecoration(
          color: AppColors.navBar,
          border: Border(
            top: BorderSide(color: AppColors.border),
            bottom: BorderSide(color: AppColors.border),
          ),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.tag_rounded, size: 15, color: AppColors.textMuted),
                    const SizedBox(width: 4),
                    Text(
                      'Tags (${allTags.length}):',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              ...allTags.map((tag) {
                final isSelected = _selectedTag == tag;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(
                      tag,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: isSelected ? AppColors.textPrimary : AppColors.textSecondary,
                      ),
                    ),
                    selected: isSelected,
                    showCheckmark: false,
                    selectedColor: primaryColor.withValues(alpha: 0.28),
                    backgroundColor: AppColors.surfaceElevated,
                    visualDensity: VisualDensity.compact,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                      side: BorderSide(
                        color: isSelected ? accentIcon : AppColors.border,
                      ),
                    ),
                    onSelected: (selected) {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedTag = selected ? tag : null);
                    },
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildItemsSliver(
    List<VaultEntry> allEntries,
    Color primaryColor,
    Color accentIcon,
    String category, {
    bool excludeFavoritesFromGrouping = false,
  }) {
    final filtered = allEntries.where((e) {
      if (category == 'login' && e.type != EntryType.login) return false;
      if (category == 'note' && e.type != EntryType.secureNote) return false;
      if (category == 'card' && e.type != EntryType.creditCard) return false;
      if (category == 'wifi' && e.type != EntryType.wifi) return false;
      if (category == 'identity' && e.type != EntryType.identity) return false;
      if (category == 'totp' && e.type != EntryType.authenticator) return false;
      if (category == 'passkey' &&
          (e.passkeyPrivateKey == null || e.passkeyPrivateKey!.isEmpty)) {
        return false;
      }

      final q = _searchQuery;
      final matchesSearch = q.isEmpty ||
          e.title.toLowerCase().contains(q) ||
          e.username.toLowerCase().contains(q) ||
          (e.wifiSsid?.toLowerCase().contains(q) ?? false) ||
          (e.identityFirstName?.toLowerCase().contains(q) ?? false) ||
          (e.identityLastName?.toLowerCase().contains(q) ?? false) ||
          (e.identityEmail?.toLowerCase().contains(q) ?? false) ||
          (e.identityCompany?.toLowerCase().contains(q) ?? false) ||
          (e.bankName?.toLowerCase().contains(q) ?? false) ||
          (e.cardholderName?.toLowerCase().contains(q) ?? false) ||
          (e.cardNumber?.replaceAll(RegExp(r'\s+'), '').contains(q) ?? false) ||
          (e.notes?.toLowerCase().contains(q) ?? false) ||
          e.tags.any((t) => t.toLowerCase().contains(q));
      final matchesTag = _selectedTag == null || e.tags.contains(_selectedTag);
      return matchesSearch && matchesTag;
    }).toList();

    if (filtered.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: const Icon(
                    Icons.search_off_rounded,
                    size: 28,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  _searchQuery.isNotEmpty
                      ? 'No items found for "$_searchQuery"'
                      : 'No items in this category',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Try adjusting your search terms or active filters.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                ),
                if (_searchQuery.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  FilledButton.tonalIcon(
                    onPressed: _clearSearch,
                    style: FilledButton.styleFrom(
                      backgroundColor: primaryColor.withValues(alpha: 0.18),
                      foregroundColor: accentIcon,
                    ),
                    icon: const Icon(Icons.close_rounded, size: 16),
                    label: const Text('Clear Search'),
                  ),
                ] else if (_selectedTag != null || _selectedCategory != 'all') ...[
                  const SizedBox(height: 16),
                  FilledButton.tonalIcon(
                    onPressed: _resetFilters,
                    style: FilledButton.styleFrom(
                      backgroundColor: primaryColor.withValues(alpha: 0.18),
                      foregroundColor: accentIcon,
                    ),
                    icon: const Icon(Icons.restart_alt_rounded, size: 16),
                    label: const Text('Reset Filters'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    // Sorting
    if (_sortOption == SortOption.recentlyAdded) {
      filtered.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } else {
      filtered.sort((a, b) {
        if (a.isFavorite && !b.isFavorite) return -1;
        if (!a.isFavorite && b.isFavorite) return 1;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    }

    // When searching or when recently-added sorting is active, render flat list with cards
    if (_searchQuery.isNotEmpty || _sortOption == SortOption.recentlyAdded) {
      return SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              final entry = filtered[index];
              return _buildItemCard(entry, primaryColor, accentIcon);
            },
            childCount: filtered.length,
          ),
        ),
      );
    }

    final entriesToGroup = excludeFavoritesFromGrouping
        ? filtered.where((e) => !e.isFavorite).toList()
        : filtered;

    if (entriesToGroup.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }

    // Alphabetical Grouping (A, B, C...)
    final Map<String, List<VaultEntry>> groups = {};
    for (final entry in entriesToGroup) {
      final firstChar =
          entry.title.trim().isNotEmpty ? entry.title.trim()[0].toUpperCase() : '#';
      final groupKey = RegExp(r'[A-Z]').hasMatch(firstChar) ? firstChar : '#';
      groups.putIfAbsent(groupKey, () => []).add(entry);
    }

    final sortedKeys = groups.keys.toList()
      ..sort((a, b) {
        if (a == '#') return 1;
        if (b == '#') return -1;
        return a.compareTo(b);
      });

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final key = sortedKeys[index];
            final groupEntries = groups[key]!;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 4, top: 10, bottom: 7),
                  child: Row(
                    children: [
                      Text(
                        '$key (${groupEntries.length})',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Divider(
                          height: 1,
                          thickness: 0.7,
                          color: AppColors.border,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Column(
                      children: List.generate(groupEntries.length, (i) {
                        final entry = groupEntries[i];
                        return Column(
                          children: [
                            _buildGroupItemRow(entry, primaryColor, accentIcon),
                            if (i < groupEntries.length - 1)
                              const Divider(
                                height: 1,
                                thickness: 0.6,
                                indent: 68,
                                color: AppColors.border,
                              ),
                          ],
                        );
                      }),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
              ],
            );
          },
          childCount: sortedKeys.length,
        ),
      ),
    );
  }

  Widget _buildSwipeBackground({required bool isCopy}) {
    return Container(
      color: isCopy ? const Color(0xFF2563EB) : const Color(0xFFDC2626),
      alignment: isCopy ? Alignment.centerLeft : Alignment.centerRight,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: isCopy
            ? const [
                Icon(Icons.copy_rounded, color: Colors.white, size: 19),
                SizedBox(width: 6),
                Text(
                  'Copy',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ]
            : const [
                Text(
                  'Delete',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(width: 6),
                Icon(Icons.delete_outline_rounded, color: Colors.white, size: 19),
              ],
      ),
    );
  }

  Widget _buildGroupItemRow(VaultEntry entry, Color primaryColor, Color accentIcon) {
    final isSelected = widget.selectedEntryId == entry.id;

    return Dismissible(
      key: Key(entry.id),
      direction: DismissDirection.horizontal,
      background: _buildSwipeBackground(isCopy: true),
      secondaryBackground: _buildSwipeBackground(isCopy: false),
      confirmDismiss: (direction) => _handleDismiss(direction, entry),
      child: Material(
        color: isSelected ? primaryColor.withValues(alpha: 0.16) : Colors.transparent,
        child: InkWell(
          onTap: () => _navigateToDetail(entry),
          onLongPress: () => _toggleFavorite(entry),
          child: Stack(
            children: [
              if (isSelected)
                Positioned(
                  left: 0,
                  top: 8,
                  bottom: 8,
                  child: Container(
                    width: 3,
                    decoration: BoxDecoration(
                      color: accentIcon,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    EntryAvatarWidget(entry: entry, size: 42),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  entry.type == EntryType.creditCard &&
                                          entry.bankName != null &&
                                          entry.bankName!.isNotEmpty
                                      ? '${entry.bankName} - ${entry.title}'
                                      : entry.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.textPrimary,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                    letterSpacing: -0.1,
                                  ),
                                ),
                              ),
                              if (entry.isFavorite) ...[
                                const SizedBox(width: 6),
                                const Icon(
                                  Icons.star_rounded,
                                  size: 15,
                                  color: AppColors.favorite,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 3),
                          _buildSubtitle(entry),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    _buildTrailingAction(entry),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildItemCard(VaultEntry entry, Color primaryColor, Color accentIcon) {
    final isSelected = widget.selectedEntryId == entry.id;

    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Dismissible(
          key: Key(entry.id),
          direction: DismissDirection.horizontal,
          background: _buildSwipeBackground(isCopy: true),
          secondaryBackground: _buildSwipeBackground(isCopy: false),
          confirmDismiss: (direction) => _handleDismiss(direction, entry),
          child: Container(
            decoration: BoxDecoration(
              color: isSelected
                  ? primaryColor.withValues(alpha: 0.18)
                  : (entry.isFavorite
                      ? primaryColor.withValues(alpha: 0.09)
                      : AppColors.surface),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isSelected
                    ? accentIcon.withValues(alpha: 0.72)
                    : (entry.isFavorite
                        ? primaryColor.withValues(alpha: 0.32)
                        : AppColors.border),
                width: isSelected ? 1.3 : 1,
              ),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _navigateToDetail(entry),
                onLongPress: () => _toggleFavorite(entry),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      EntryAvatarWidget(entry: entry, size: 42),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    entry.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                      color: AppColors.textPrimary,
                                      letterSpacing: -0.1,
                                    ),
                                  ),
                                ),
                                if (entry.isFavorite) ...[
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.star_rounded,
                                    size: 15,
                                    color: AppColors.favorite,
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 3),
                            _buildSubtitle(entry),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      _buildTrailingAction(entry),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<bool?> _handleDismiss(DismissDirection direction, VaultEntry entry) async {
    if (direction == DismissDirection.startToEnd) {
      if (entry.type == EntryType.login && entry.password.isNotEmpty) {
        _copyToClipboard(entry.password, 'Password');
      } else if (entry.type == EntryType.authenticator && entry.totpSecret != null) {
        final code = TotpUtil.generateCode(entry.totpSecret!);
        _copyToClipboard(code, '2FA Code');
      } else if (entry.type == EntryType.creditCard && entry.cardNumber != null) {
        _copyToClipboard(entry.cardNumber!, 'Card Number');
      } else if (entry.type == EntryType.wifi) {
        _copyToClipboard(entry.wifiPassword ?? entry.password, 'Wi-Fi Password');
      } else if (entry.type == EntryType.secureNote && entry.notes != null) {
        _copyToClipboard(entry.notes!, 'Note');
      } else {
        _copyToClipboard(entry.username, 'Username');
      }
      return false;
    } else {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surfaceElevated,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: AppColors.border),
          ),
          title: const Text(
            'Delete Entry?',
            style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Are you sure you want to delete "${entry.title}"?',
                style: const TextStyle(color: AppColors.textPrimary),
              ),
              const SizedBox(height: 10),
              const Text(
                'It can be restored from Settings > Recently Deleted within 30 days.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel', style: TextStyle(color: AppColors.textSecondary)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text(
                'Delete',
                style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      );

      if (confirm == true) {
        await ref.read(vaultProvider.notifier).deleteEntry(entry.id);
        return true;
      }
      return false;
    }
  }

  void _navigateToDetail(VaultEntry entry) {
    if (widget.onEntrySelected != null) {
      widget.onEntrySelected!(entry);
      return;
    }
    Navigator.push(
      context,
      PageRouteBuilder<void>(
        pageBuilder: (context, animation, secondaryAnimation) {
          switch (entry.type) {
            case EntryType.creditCard:
              return AddCreditCardScreen(entry: entry);
            case EntryType.login:
            case EntryType.authenticator:
              return ViewEntryScreen(entry: entry);
            case EntryType.secureNote:
              return ViewSecureNoteScreen(entry: entry);
            case EntryType.wifi:
              return ViewWifiScreen(entry: entry);
            case EntryType.identity:
              return ViewIdentityScreen(entry: entry);
            case EntryType.passkey:
              return AddEditEntryScreen(entry: entry);
          }
        },
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  Future<void> _toggleFavorite(VaultEntry entry) async {
    HapticFeedback.lightImpact();
    await ref.read(vaultProvider.notifier).toggleFavorite(entry);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(entry.isFavorite ? 'Removed from favorites' : 'Added to favorites'),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Widget _buildSubtitle(VaultEntry entry) {
    switch (entry.type) {
      case EntryType.authenticator:
        return entry.totpSecret != null
            ? TotpLiveSubtitle(secret: entry.totpSecret!)
            : const Text(
                'Authenticator',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              );
      case EntryType.creditCard:
        final clean = (entry.cardNumber ?? '').replaceAll(RegExp(r'\s+'), '');
        return Text(
          clean.length >= 4 ? '•••• ${clean.substring(clean.length - 4)}' : 'Credit Card',
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 13,
            fontFamily: 'monospace',
          ),
        );
      case EntryType.secureNote:
        final noteFirstLine = (entry.notes ?? '')
            .split('\n')
            .firstWhere((l) => l.trim().isNotEmpty, orElse: () => 'Secure Note');
        return Text(
          noteFirstLine,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
        );
      case EntryType.wifi:
        return Text(
          entry.wifiSecurityType ?? 'Wi-Fi Network',
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
        );
      case EntryType.identity:
        final detail = [entry.identityOccupation, entry.identityCompany]
            .where((s) => s != null && s.isNotEmpty)
            .join(' • ');
        return Text(
          detail.isNotEmpty ? detail : (entry.identityEmail ?? 'Identity Profile'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
        );
      case EntryType.login:
      case EntryType.passkey:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                entry.username,
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (entry.passkeyPrivateKey != null && entry.passkeyPrivateKey!.isNotEmpty) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: Colors.blueAccent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: Colors.blueAccent.withValues(alpha: 0.35)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.key_rounded, size: 10, color: Color(0xFF93C5FD)),
                    SizedBox(width: 3),
                    Text(
                      'Passkey',
                      style: TextStyle(
                        fontSize: 10,
                        color: Color(0xFF93C5FD),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
    }
  }

  Widget _buildQuickCopyIconButton({
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
      icon: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: AppColors.border),
        ),
        child: const Icon(Icons.copy_rounded, color: AppColors.textSecondary, size: 15),
      ),
    );
  }

  Widget _buildTrailingAction(VaultEntry entry) {
    if (entry.type == EntryType.login && entry.password.isNotEmpty) {
      return _buildQuickCopyIconButton(
        tooltip: 'Copy Password',
        onPressed: () => _copyToClipboard(entry.password, 'Password'),
      );
    } else if (entry.type == EntryType.wifi &&
        (entry.wifiPassword != null || entry.password.isNotEmpty)) {
      final p = entry.wifiPassword ?? entry.password;
      return _buildQuickCopyIconButton(
        tooltip: 'Copy Wi-Fi Password',
        onPressed: () => _copyToClipboard(p, 'Wi-Fi Password'),
      );
    } else if (entry.type == EntryType.secureNote &&
        entry.notes != null &&
        entry.notes!.isNotEmpty) {
      return _buildQuickCopyIconButton(
        tooltip: 'Copy Note',
        onPressed: () => _copyToClipboard(entry.notes!, 'Note content'),
      );
    } else if (entry.type == EntryType.authenticator && entry.totpSecret != null) {
      return _buildQuickCopyIconButton(
        tooltip: 'Copy 2FA Code',
        onPressed: () {
          final code = TotpUtil.generateCode(entry.totpSecret!);
          _copyToClipboard(code, '2FA Code');
        },
      );
    }
    return const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted, size: 20);
  }

  Widget _buildErrorState(Color primaryColor) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(height: MediaQuery.of(context).size.height * 0.16),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Container(
              padding: const EdgeInsets.all(26),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: AppColors.danger.withValues(alpha: 0.34),
                  width: 1,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: AppColors.danger.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
                    ),
                    child: const Icon(
                      Icons.error_outline_rounded,
                      size: 32,
                      color: AppColors.danger,
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Unable to Load Vault',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Something went wrong while loading your vault entries. Please try again.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 22),
                  ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      ref.invalidate(vaultProvider);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text(
                      'Retry',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyVaultState(Color primaryColor, Color accentIcon) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(height: MediaQuery.of(context).size.height * 0.14),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          primaryColor.withValues(alpha: 0.24),
                          primaryColor.withValues(alpha: 0.08),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: primaryColor.withValues(alpha: 0.36),
                        width: 1.2,
                      ),
                    ),
                    child: Icon(Icons.shield_outlined, size: 42, color: accentIcon)
                        .animate(onPlay: (controller) => controller.repeat(reverse: true))
                        .moveY(begin: -3, end: 3, duration: 2.seconds),
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'Your Vault is Empty',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Securely store passwords, notes, credit cards, Wi-Fi keys, and 2FA codes with zero-knowledge encryption.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13.5,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      _TrustPill(icon: Icons.enhanced_encryption_outlined, label: 'AES-256'),
                      _TrustPill(icon: Icons.visibility_off_outlined, label: 'Zero-Knowledge'),
                      _TrustPill(icon: Icons.phonelink_lock_outlined, label: 'On-Device'),
                    ],
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: () => AddItemSheet.show(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text(
                      'Add Your First Item',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TrustPill extends StatelessWidget {
  final IconData icon;
  final String label;

  const _TrustPill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: AppColors.primaryLight),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
