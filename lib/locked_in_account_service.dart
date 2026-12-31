import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'community/arena_live_service.dart';
import 'community/community_profile_service.dart';

/// DayAura Arena identity extracted from the user's portable encrypted backup file.
class LockedInAccount {
  final String peerId;
  final String nickname;
  final String categoryId;
  final String avatar;
  final String ownerToken;
  final DateTime linkedAt;

  const LockedInAccount({
    required this.peerId,
    required this.nickname,
    required this.categoryId,
    required this.avatar,
    required this.ownerToken,
    required this.linkedAt,
  });

  String get displayId => 'DA-${peerId.toUpperCase()}';

  Map<String, dynamic> toJson() => {
        'peerId': peerId,
        'nickname': nickname,
        'categoryId': categoryId,
        'avatar': avatar,
        'ownerToken': ownerToken,
        'linkedAt': linkedAt.toIso8601String(),
      };

  factory LockedInAccount.fromJson(Map<String, dynamic> json) {
    return LockedInAccount(
      peerId: (json['peerId'] as String? ?? '').trim(),
      nickname: (json['nickname'] as String? ?? '').trim(),
      categoryId: (json['categoryId'] as String? ?? 'general').trim(),
      avatar: (json['avatar'] as String? ?? '🦉').trim(),
      ownerToken: (json['ownerToken'] as String? ?? '').trim(),
      linkedAt: DateTime.tryParse(json['linkedAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

/// Manages local DayAura backup login session & Arena Locked In status sync
/// for the standalone Locked In app (`com.dayaura.lock`).
class LockedInAccountService {
  LockedInAccountService._();
  static final LockedInAccountService instance = LockedInAccountService._();

  static const String _accountFileName = 'locked_in_vault_account.json';
  static const String _themeFileName = 'locked_in_theme_mode.txt';

  /// Shared live ThemeMode across the entire Locked In app and Locked In Paper.
  /// Defaults to [ThemeMode.system] unless the user selects a custom theme.
  final ValueNotifier<ThemeMode> themeModeNotifier =
      ValueNotifier<ThemeMode>(ThemeMode.system);

  LockedInAccount? _cachedAccount;

  static bool resolveIsDark(ThemeMode mode, Brightness platformBrightness) {
    if (mode == ThemeMode.system) {
      return platformBrightness == Brightness.dark;
    }
    return mode == ThemeMode.dark;
  }

  Future<Directory> _resolveDir(Directory? overrideDocsDir) async {
    return overrideDocsDir ?? await getApplicationDocumentsDirectory();
  }

  /// Extracts a [LockedInAccount] from a decrypted DayAura backup vault map.
  LockedInAccount parseAccountFromBackupMap(Map<String, dynamic> vault) {
    final rawCommunity = vault['communityProfile'];
    if (rawCommunity is! Map) {
      throw const FormatException(
        'No DayAura Arena profile found inside this backup file. Please open DayAura → Arena once, then export a fresh backup.',
      );
    }
    final profile = CommunityProfile.fromJson(
      Map<String, dynamic>.from(rawCommunity),
    );
    if (profile.peerId.trim().isEmpty) {
      throw const FormatException(
        'This DayAura backup file does not contain a valid Arena user ID.',
      );
    }
    if (profile.ownerToken.trim().length < 16) {
      throw const FormatException(
        'This DayAura backup file is missing security credentials. Export a new backup from the latest DayAura app.',
      );
    }
    return LockedInAccount(
      peerId: profile.peerId.trim(),
      nickname: profile.nickname.trim().isNotEmpty
          ? profile.nickname.trim()
          : 'DayAura Student',
      categoryId: profile.categoryId.trim().isNotEmpty
          ? profile.categoryId.trim()
          : 'general',
      avatar: profile.avatar.trim().isNotEmpty ? profile.avatar.trim() : '🦉',
      ownerToken: profile.ownerToken.trim(),
      linkedAt: DateTime.now(),
    );
  }

  Future<LockedInAccount?> loadAccount({Directory? overrideDocsDir}) async {
    if (overrideDocsDir == null && _cachedAccount != null) {
      return _cachedAccount;
    }
    try {
      final dir = await _resolveDir(overrideDocsDir);
      final file = File('${dir.path}/$_accountFileName');
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final account =
          LockedInAccount.fromJson(Map<String, dynamic>.from(decoded));
      if (account.peerId.isEmpty) return null;
      if (overrideDocsDir == null) {
        _cachedAccount = account;
      }
      return account;
    } catch (e) {
      debugPrint('[LockedInAccount] Failed loading account: $e');
      return null;
    }
  }

  Future<void> saveAccount(
    LockedInAccount account, {
    Directory? overrideDocsDir,
  }) async {
    final dir = await _resolveDir(overrideDocsDir);
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File('${dir.path}/$_accountFileName');
    await file.writeAsString(jsonEncode(account.toJson()), flush: true);
    if (overrideDocsDir == null) {
      _cachedAccount = account;
    }
  }

  Future<void> clearAccount({Directory? overrideDocsDir}) async {
    if (overrideDocsDir == null) {
      _cachedAccount = null;
    }
    try {
      final dir = await _resolveDir(overrideDocsDir);
      final file = File('${dir.path}/$_accountFileName');
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  /// Syncs ONLY the Locked In boolean badge to DayAura Arena on Supabase
  /// without altering `auth_uid` owned by DayAura (`com.dayaura.app`).
  Future<bool> syncLockedInStatus(bool isLockedIn) async {
    try {
      final account = await loadAccount();
      if (account == null ||
          account.peerId.isEmpty ||
          account.ownerToken.length < 16) {
        return false;
      }
      return await ArenaLiveService.instance.syncLockedInFlagViaToken(
        peerId: account.peerId,
        ownerToken: account.ownerToken,
        isLockedIn: isLockedIn,
      );
    } catch (e) {
      debugPrint('[LockedInAccount] Error syncing locked-in status: $e');
      return false;
    }
  }

  Future<ThemeMode> loadThemeMode({Directory? overrideDocsDir}) async {
    try {
      final dir = await _resolveDir(overrideDocsDir);
      final file = File('${dir.path}/$_themeFileName');
      if (!await file.exists()) {
        themeModeNotifier.value = ThemeMode.system;
        return ThemeMode.system;
      }
      final val = (await file.readAsString()).trim().toLowerCase();
      final ThemeMode resolved = switch (val) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      themeModeNotifier.value = resolved;
      return resolved;
    } catch (_) {
      themeModeNotifier.value = ThemeMode.system;
      return ThemeMode.system;
    }
  }

  Future<void> saveThemeMode(
    ThemeMode mode, {
    Directory? overrideDocsDir,
  }) async {
    themeModeNotifier.value = mode;
    try {
      final dir = await _resolveDir(overrideDocsDir);
      if (!await dir.exists()) await dir.create(recursive: true);
      final file = File('${dir.path}/$_themeFileName');
      final encoded = switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };
      await file.writeAsString(encoded, flush: true);
    } catch (_) {}
  }
}

/// Shared AppBar theme selector allowing System Default (Auto), Light, or Dark
/// and keeping both Locked In and Locked In Paper synchronized.
class LockedInThemeMenuButton extends StatelessWidget {
  final Color? iconColor;
  final double iconSize;
  final ValueChanged<ThemeMode>? onThemeChanged;

  const LockedInThemeMenuButton({
    super.key,
    this.iconColor,
    this.iconSize = 20,
    this.onThemeChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: LockedInAccountService.instance.themeModeNotifier,
      builder: (context, activeMode, _) {
        final (icon, label) = switch (activeMode) {
          ThemeMode.system => (
              Icons.brightness_auto_rounded,
              'Theme: System Default (Auto)'
            ),
          ThemeMode.light => (Icons.light_mode_rounded, 'Theme: Light'),
          ThemeMode.dark => (Icons.dark_mode_rounded, 'Theme: Dark'),
        };
        return PopupMenuButton<ThemeMode>(
          tooltip: label,
          icon: Icon(icon, size: iconSize, color: iconColor),
          onSelected: (selected) {
            LockedInAccountService.instance.saveThemeMode(selected);
            onThemeChanged?.call(selected);
          },
          itemBuilder: (_) => [
            _buildItem(
              context,
              mode: ThemeMode.system,
              activeMode: activeMode,
              icon: Icons.brightness_auto_rounded,
              title: 'System Default (Auto)',
            ),
            _buildItem(
              context,
              mode: ThemeMode.light,
              activeMode: activeMode,
              icon: Icons.light_mode_rounded,
              title: 'Light Mode',
            ),
            _buildItem(
              context,
              mode: ThemeMode.dark,
              activeMode: activeMode,
              icon: Icons.dark_mode_rounded,
              title: 'Dark Mode',
            ),
          ],
        );
      },
    );
  }

  PopupMenuItem<ThemeMode> _buildItem(
    BuildContext context, {
    required ThemeMode mode,
    required ThemeMode activeMode,
    required IconData icon,
    required String title,
  }) {
    final isSelected = mode == activeMode;
    return PopupMenuItem<ThemeMode>(
      value: mode,
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: isSelected ? const Color(0xFF20B77A) : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
          if (isSelected)
            const Icon(
              Icons.check_rounded,
              size: 18,
              color: Color(0xFF20B77A),
            ),
        ],
      ),
    );
  }
}
