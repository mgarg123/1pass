import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../providers/password_health_provider.dart';
import '../password_health_screen.dart';

class VaultHealthBanner extends ConsumerStatefulWidget {
  const VaultHealthBanner({super.key});

  @override
  ConsumerState<VaultHealthBanner> createState() => _VaultHealthBannerState();
}

class _VaultHealthBannerState extends ConsumerState<VaultHealthBanner> {
  bool _isDismissed = false;

  @override
  Widget build(BuildContext context) {
    if (_isDismissed) return const SizedBox.shrink();

    final healthAsync = ref.watch(passwordHealthProvider);

    return healthAsync.maybeWhen(
      data: (healthState) {
        final warningItems = healthState.items.where((i) => i.hasWarnings).toList();
        if (warningItems.isEmpty) return const SizedBox.shrink();

        final pwnedCount = warningItems.where((i) => i.warnings.contains('pwned')).length;
        final weakCount = warningItems.where((i) => i.warnings.contains('weak')).length;
        final reusedCount = warningItems.where((i) => i.warnings.contains('reused')).length;

        final isUrgent = pwnedCount > 0;
        final accentColor = isUrgent ? AppColors.danger : AppColors.warning;

        final String subtitle;
        if (pwnedCount > 0) {
          subtitle = '$pwnedCount compromised password${pwnedCount > 1 ? 's' : ''}';
        } else if (weakCount > 0 && reusedCount > 0) {
          subtitle = '$weakCount weak, $reusedCount reused passwords';
        } else if (weakCount > 0) {
          subtitle = '$weakCount weak password${weakCount > 1 ? 's' : ''}';
        } else {
          subtitle = '${warningItems.length} items need attention';
        }

        return Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                accentColor.withValues(alpha: 0.16),
                AppColors.surface,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: accentColor.withValues(alpha: 0.34), width: 1),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PasswordHealthScreen()),
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: accentColor.withValues(alpha: 0.32)),
                      ),
                      child: Icon(
                        isUrgent ? Icons.warning_amber_rounded : Icons.health_and_safety_outlined,
                        color: accentColor,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isUrgent ? 'Security Breach Alert' : 'Vault Health Recommendation',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: accentColor.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Review',
                            style: TextStyle(
                              color: accentColor,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(Icons.chevron_right_rounded, size: 14, color: accentColor),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 16, color: AppColors.textMuted),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      onPressed: () => setState(() => _isDismissed = true),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ).animate().fadeIn(duration: 240.ms).slideY(begin: -0.08, end: 0);
      },
      orElse: () => const SizedBox.shrink(),
    );
  }
}
