import 'package:flutter/material.dart';

/// Theme-aware color palette for DayAura Arena, Inbox, Chat, and AI Counselor.
///
/// Strict guarantee: when [isDark] is true, every getter returns the exact
/// original Dark Mode color so Dark Mode appearance remains 100% unchanged.
class ArenaColors {
  final bool isDark;

  const ArenaColors._(this.isDark);

  factory ArenaColors.of(BuildContext context) {
    return ArenaColors._(Theme.of(context).brightness == Brightness.dark);
  }

  // Primary & Accent Text / Border / Icon Colors
  Color get green => isDark ? Colors.greenAccent : const Color(0xFF0E7A45);
  Color get greenStrong => Colors.greenAccent.shade700;
  Color get greenSubtleNote =>
      isDark ? Colors.greenAccent.shade100.withValues(alpha: 0.8) : const Color(0xFF0E6B3D);
  Color get amber => isDark ? Colors.amberAccent : const Color(0xFFB45309);
  Color get candlestickAmber =>
      isDark ? Colors.amberAccent : const Color(0xFFF2C94C);
  Color get candlestickAmberText =>
      isDark ? Colors.amberAccent : const Color(0xFFB7791F);
  Color get cyan => isDark ? Colors.cyanAccent : const Color(0xFF0E7490);
  Color get cyanFilled =>
      isDark ? Colors.cyanAccent.shade700 : const Color(0xFF0E7490);
  Color get cyanFilledForeground => isDark ? Colors.black : Colors.white;
  Color get lightBlue =>
      isDark ? Colors.lightBlueAccent : const Color(0xFF0369A1);

  // Ranks (#1 Gold, #2 Silver, #3 Bronze, #4+ Normal)
  Color rankColor(int rank) {
    if (rank == 1) return isDark ? Colors.amberAccent : const Color(0xFFB45309);
    if (rank == 2) return isDark ? Colors.grey.shade300 : const Color(0xFF475569);
    if (rank == 3) return isDark ? Colors.brown.shade300 : const Color(0xFF854D0E);
    return isDark ? Colors.white60 : const Color(0xFF334155);
  }

  // Text Colors inside Special Banners & Cards
  Color get titleOnBanner =>
      isDark ? Colors.white : const Color(0xFF0D2818);
  Color get bodySubtle =>
      isDark ? Colors.white70 : const Color(0xFF334155);
  Color get captionSubtle =>
      isDark ? Colors.white60 : const Color(0xFF475569);
  Color get hintMuted =>
      isDark ? Colors.grey.shade400 : const Color(0xFF475569);

  // Borders & Hairlines
  Color get borderSubtle =>
      isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.12);
  Color get borderVerySubtle =>
      isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.08);
  Color get cardBorderNormal => isDark
      ? Colors.white.withValues(alpha: 0.08)
      : Colors.black.withValues(alpha: 0.10);

  // Option A Clean Light Mode Surfaces vs Exact Original Dark Surfaces
  List<Color> get pinnedHeaderGradient => isDark
      ? [
          Colors.green.shade900.withValues(alpha: 0.6),
          const Color(0xFF0F1E16),
        ]
      : [
          const Color(0xFFE7F6ED),
          const Color(0xFFD8EEE0),
        ];

  List<Color> get peerHeaderGradient => isDark
      ? const [Color(0xFF14241B), Color(0xFF0D1712)]
      : const [Color(0xFFE8F7EE), Color(0xFFD9EFE2)];

  Color get youCardBg =>
      isDark ? const Color(0xFF132A1C) : const Color(0xFFE6F6EC);
  Color get youBadgeText => isDark ? Colors.black : Colors.white;

  Color get bannerSurface =>
      isDark ? const Color(0xFF0F261C) : const Color(0xFFE8F6EE);

  Color get candlestickBg =>
      isDark ? const Color(0xFF141A17) : Colors.white;
  Color get candlestickInnerBox =>
      isDark ? Colors.black38 : const Color(0xFFF2F7F4);
  Color get candlestickSelectedTile => isDark
      ? Colors.white.withValues(alpha: 0.08)
      : const Color(0xFF0E7A45).withValues(alpha: 0.10);
  Color get candlestickTodayOutline =>
      isDark ? Colors.white : const Color(0xFF0D2818);
  Color get candlestickSelectedOutline =>
      isDark ? Colors.white70 : const Color(0xFF1E3A2A);
  Color get candlestickDayTextSelected =>
      isDark ? Colors.white : const Color(0xFF0D2818);
  Color get candlestickDayTextIdle =>
      isDark ? Colors.white60 : const Color(0xFF475569);

  Color get subtleContainerBg =>
      isDark ? Colors.black26 : const Color(0xFFEBF0ED);
  Color get darkContainerBg =>
      isDark ? Colors.black38 : const Color(0xFFEAEFEA);
  Color get codeContainerBg =>
      isDark ? Colors.black45 : const Color(0xFFE6EEE9);
  Color get pinnedCatPillBg =>
      isDark ? Colors.black45 : const Color(0xFF0E7A45).withValues(alpha: 0.14);

  Color get emptyStateSurface => isDark
      ? Colors.white.withValues(alpha: 0.03)
      : Colors.black.withValues(alpha: 0.03);
  Color get avatarTrackBg => isDark
      ? Colors.white10
      : const Color(0xFF0E7A45).withValues(alpha: 0.10);
  Color get avatarOnlineBorder =>
      isDark ? Colors.black : Colors.white;

  // P2P Chat & Pinned Banner
  Color get chatPinnedBannerBg =>
      isDark ? const Color(0xFF14241B) : const Color(0xFFE8F6EE);
  Color get chatQuoteIncomingBg =>
      isDark ? Colors.black26 : Colors.black.withValues(alpha: 0.06);
  Color get chatReactionIncomingBg =>
      isDark ? Colors.black45 : Colors.black.withValues(alpha: 0.07);
  Color get chatGroupLinkCardBg =>
      isDark ? const Color(0xFF0F3822) : const Color(0xFFE4F4EA);
  Color get chatUrlCardBg =>
      isDark ? const Color(0xFF0D2561) : const Color(0xFFE0ECFF);

  // AI Onboarding Banner & Confirm Chip
  Color get aiConfirmChipBg =>
      isDark ? const Color(0xFF0F2B1D) : const Color(0xFFE4F5EB);
  Color get aiConfirmBannerBg =>
      isDark ? const Color(0xFF0C1F15) : const Color(0xFFE8F6EE);
}
