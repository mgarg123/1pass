import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/entry_type.dart';
import '../../models/vault_entry.dart';
import '../../utils/totp_util.dart';
import 'entry_avatar_widget.dart';

class VaultFavoritesCarousel extends StatelessWidget {
  final List<VaultEntry> favorites;
  final ValueChanged<VaultEntry> onItemTap;
  final void Function(String text, String label) onCopy;

  const VaultFavoritesCarousel({
    super.key,
    required this.favorites,
    required this.onItemTap,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    if (favorites.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppColors.favorite.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: const Icon(
                  Icons.star_rounded,
                  color: AppColors.favorite,
                  size: 13,
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                'FAVORITES',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                decoration: BoxDecoration(
                  color: AppColors.favorite.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${favorites.length}',
                  style: const TextStyle(
                    color: AppColors.favorite,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 118,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: favorites.length,
            itemBuilder: (context, index) {
              final entry = favorites[index];
              final typeColor = entry.type.color;

              return Container(
                width: 156,
                margin: const EdgeInsets.only(right: 10, bottom: 4),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      typeColor.withValues(alpha: 0.12),
                      AppColors.surface,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.09),
                    width: 1,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => onItemTap(entry),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              EntryAvatarWidget(entry: entry, size: 36),
                              _buildQuickCopyButton(entry),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.1,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _getCardSubtitle(entry),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  Widget _buildQuickCopyButton(VaultEntry entry) {
    return Tooltip(
      message: 'Quick Copy',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          HapticFeedback.lightImpact();
          if (entry.type == EntryType.login && entry.password.isNotEmpty) {
            onCopy(entry.password, 'Password');
          } else if (entry.type == EntryType.authenticator && entry.totpSecret != null) {
            final code = TotpUtil.generateCode(entry.totpSecret!);
            onCopy(code, '2FA Code');
          } else if (entry.type == EntryType.creditCard && entry.cardNumber != null) {
            onCopy(entry.cardNumber!, 'Card Number');
          } else if (entry.type == EntryType.wifi) {
            onCopy(entry.wifiPassword ?? entry.password, 'Wi-Fi Password');
          } else if (entry.type == EntryType.secureNote && entry.notes != null) {
            onCopy(entry.notes!, 'Note');
          } else {
            onCopy(entry.username, 'Username');
          }
        },
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: const Icon(Icons.copy, size: 14, color: AppColors.textSecondary),
        ),
      ),
    );
  }

  String _getCardSubtitle(VaultEntry entry) {
    switch (entry.type) {
      case EntryType.creditCard:
        final clean = (entry.cardNumber ?? '').replaceAll(RegExp(r'\s+'), '');
        return clean.length >= 4 ? '•••• ${clean.substring(clean.length - 4)}' : 'Card';
      case EntryType.authenticator:
        return entry.totpSecret != null ? '2FA Token' : 'Authenticator';
      case EntryType.wifi:
        return entry.wifiSsid ?? 'Wi-Fi';
      case EntryType.secureNote:
        return 'Private Note';
      case EntryType.identity:
        return entry.identityEmail ?? 'Profile';
      case EntryType.login:
      case EntryType.passkey:
        return entry.username.isNotEmpty ? entry.username : 'Login';
    }
  }
}
