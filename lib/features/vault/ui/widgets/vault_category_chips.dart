import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_theme.dart';

class VaultCategoryPill {
  final String key;
  final String label;
  final IconData icon;

  const VaultCategoryPill({
    required this.key,
    required this.label,
    required this.icon,
  });
}

class VaultCategoryChips extends StatelessWidget {
  final String selectedCategory;
  final ValueChanged<String> onCategorySelected;
  final Map<String, int> counts;

  static const List<VaultCategoryPill> categories = [
    VaultCategoryPill(key: 'all', label: 'All', icon: Icons.grid_view_rounded),
    VaultCategoryPill(key: 'login', label: 'Logins', icon: Icons.lock_outline_rounded),
    VaultCategoryPill(key: 'note', label: 'Notes', icon: Icons.description_outlined),
    VaultCategoryPill(key: 'card', label: 'Cards', icon: Icons.credit_card_rounded),
    VaultCategoryPill(key: 'wifi', label: 'Wi-Fi', icon: Icons.wifi_rounded),
    VaultCategoryPill(key: 'identity', label: 'Identities', icon: Icons.badge_outlined),
    VaultCategoryPill(key: 'totp', label: '2FA', icon: Icons.access_time_rounded),
    VaultCategoryPill(key: 'passkey', label: 'Passkeys', icon: Icons.key_rounded),
  ];

  const VaultCategoryChips({
    super.key,
    required this.selectedCategory,
    required this.onCategorySelected,
    required this.counts,
  });

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).brightness == Brightness.dark
        ? Theme.of(context).colorScheme.primary
        : AppColors.primary;
    final selectedAccent = AppTheme.selectedNavIconColor(primaryColor);

    final visibleCategories = categories.where((cat) {
      if (cat.key == 'all') return true;
      final count = counts[cat.key] ?? 0;
      return count > 0;
    }).toList();

    if (visibleCategories.length <= 1) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      height: 40,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: visibleCategories.length,
        itemBuilder: (context, index) {
          final cat = visibleCategories[index];
          final isSelected = selectedCategory == cat.key;
          final count = counts[cat.key] ?? 0;

          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  HapticFeedback.selectionClick();
                  onCategorySelected(cat.key);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? primaryColor.withValues(alpha: 0.22)
                        : AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isSelected
                          ? primaryColor.withValues(alpha: 0.72)
                          : AppColors.border,
                      width: isSelected ? 1.2 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        cat.icon,
                        size: 14,
                        color: isSelected ? selectedAccent : AppColors.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        cat.label,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected ? AppColors.textPrimary : AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? primaryColor
                              : Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '$count',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: isSelected ? Colors.white : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
