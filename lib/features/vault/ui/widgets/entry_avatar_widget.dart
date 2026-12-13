import 'package:flutter/material.dart';
import '../../models/entry_type.dart';
import '../../models/vault_entry.dart';

class EntryAvatarWidget extends StatelessWidget {
  final VaultEntry entry;
  final double size;

  const EntryAvatarWidget({
    super.key,
    required this.entry,
    this.size = 44.0,
  });

  @override
  Widget build(BuildContext context) {
    final entryColor = entry.type.color;
    final radius = BorderRadius.circular(size * 0.30);
    final fallbackWidget = _buildFallback(entryColor, radius);

    if (entry.type == EntryType.login && entry.url != null && entry.url!.trim().isNotEmpty) {
      final host = _extractHost(entry.url!);
      if (host != null) {
        final faviconUrl = 'https://www.google.com/s2/favicons?domain=$host&sz=64';

        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: radius,
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Padding(
              padding: EdgeInsets.all(size * 0.12),
              child: Image.network(
                faviconUrl,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => fallbackWidget,
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return fallbackWidget;
                },
              ),
            ),
          ),
        );
      }
    }

    return fallbackWidget;
  }

  Widget _buildFallback(Color entryColor, BorderRadius radius) {
    final iconSize = size * 0.48;
    final accentIcon = Color.lerp(entryColor, Colors.white, 0.25) ?? entryColor;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            entryColor.withValues(alpha: 0.24),
            entryColor.withValues(alpha: 0.10),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: radius,
        border: Border.all(color: entryColor.withValues(alpha: 0.34), width: 1),
      ),
      child: Center(
        child: entry.type == EntryType.authenticator
            ? Icon(Icons.access_time_rounded, color: accentIcon, size: iconSize)
            : entry.type == EntryType.creditCard
                ? Icon(Icons.credit_card_rounded, color: accentIcon, size: iconSize)
                : entry.type == EntryType.secureNote
                    ? Icon(Icons.description_outlined, color: accentIcon, size: iconSize)
                    : entry.type == EntryType.wifi
                        ? Icon(Icons.wifi_rounded, color: accentIcon, size: iconSize)
                        : entry.type == EntryType.identity
                            ? Icon(Icons.badge_outlined, color: accentIcon, size: iconSize)
                            : entry.type == EntryType.passkey
                                ? Icon(Icons.key_rounded, color: accentIcon, size: iconSize)
                                : Text(
                                    entry.title.isNotEmpty ? entry.title[0].toUpperCase() : '?',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: accentIcon,
                                      fontSize: iconSize * 0.86,
                                    ),
                                  ),
      ),
    );
  }

  String? _extractHost(String urlString) {
    try {
      var uriStr = urlString.trim();
      if (!uriStr.startsWith('http://') && !uriStr.startsWith('https://')) {
        uriStr = 'https://$uriStr';
      }
      final uri = Uri.parse(uriStr);
      return uri.host.isNotEmpty ? uri.host : null;
    } catch (_) {
      return null;
    }
  }
}
