import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Minimal Supabase badge-sync client for the standalone Locked In app.
/// Syncs ONLY the boolean `is_locked_in` flag when linked to a DayAura Arena
/// account—no blocklists, screen text, chats, or usage stats are uploaded.
class ArenaLiveService {
  static ArenaLiveService? _instance;
  static ArenaLiveService get instance => _instance ??= ArenaLiveService._();

  ArenaLiveService._();

  static const String _url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://your-project.supabase.co',
  );
  static const String _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  late final SupabaseClient client = SupabaseClient(_url, _anonKey);

  Future<String?>? _authInFlight;

  void resetOwnershipCache() {}

  Future<String?> ensureAuthenticated() async {
    final existing = client.auth.currentUser;
    if (existing != null) return existing.id;
    if (_authInFlight != null) return _authInFlight;

    final completer = Completer<String?>();
    _authInFlight = completer.future;
    try {
      final res = await client.auth.signInAnonymously();
      completer.complete(res.user?.id);
    } catch (e) {
      debugPrint('[Arena Live] Auth error: $e');
      completer.complete(null);
    } finally {
      _authInFlight = null;
    }
    return completer.future;
  }

  /// Syncs ONLY the boolean `is_locked_in` badge to DayAura Arena.
  Future<bool> syncLockedInFlagViaToken({
    required String peerId,
    required String ownerToken,
    required bool isLockedIn,
  }) async {
    if (peerId.isEmpty || ownerToken.trim().length < 16) return false;
    try {
      await ensureAuthenticated();
      final res = await client.rpc(
        'set_arena_locked_in_flag',
        params: {
          'p_peer_id': peerId,
          'p_owner_token': ownerToken.trim(),
          'p_is_locked_in': isLockedIn,
        },
      );
      return res == true;
    } catch (e) {
      debugPrint('[Arena Live] Token locked-in flag sync error: $e');
      return false;
    }
  }
}
