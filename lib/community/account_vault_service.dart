import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'community_categories.dart';
import 'community_profile_service.dart';
import 'arena_live_service.dart';

class AccountVaultInvalidPinException implements Exception {
  final String message;
  AccountVaultInvalidPinException(this.message);
  @override
  String toString() => message;
}

class AccountVaultCorruptedException implements Exception {
  final String message;
  AccountVaultCorruptedException(this.message);
  @override
  String toString() => message;
}

/// Manages DayAura's "File-as-Account" encrypted backup bundle and
/// 6-digit PIN protection so exported files act as portable login credentials.
class AccountVaultService {
  AccountVaultService._();
  static final AccountVaultService instance = AccountVaultService._();

  static const String vaultFormat = 'DayAuraAccountVault';
  static const int currentVersion = 3;
  static const int _kdfIterations = 2500;

  bool isEncryptedVaultMap(dynamic decoded) {
    return decoded is Map<String, dynamic> &&
        decoded['format'] == vaultFormat &&
        decoded['encrypted'] == true;
  }

  // ---------------------------------------------------------------------------
  // Cryptographic primitives (SHA-256 stretched KDF + CTR stream + HMAC-SHA256)
  // ---------------------------------------------------------------------------

  List<int> _randomBytes(int length) {
    final rng = math.Random.secure();
    return List<int>.generate(length, (_) => rng.nextInt(256));
  }

  ({List<int> encKey, List<int> macKey}) _deriveKeys(
    String pin,
    List<int> salt,
  ) {
    final pinBytes = utf8.encode(pin);
    List<int> state = sha256.convert([...pinBytes, ...salt]).bytes;
    for (int i = 1; i < _kdfIterations; i++) {
      state = sha256.convert([...state, ...pinBytes, ...salt]).bytes;
    }
    final encKey = sha256.convert([...state, 0x01]).bytes;
    final macKey = sha256.convert([...state, 0x02]).bytes;
    return (encKey: encKey, macKey: macKey);
  }

  List<int> _applyKeystream(
    List<int> input,
    List<int> encKey,
    List<int> nonce,
  ) {
    final output = Uint8List(input.length);
    final totalBlocks = (input.length + 31) ~/ 32;
    for (int block = 0; block < totalBlocks; block++) {
      final counterBytes = [
        (block >> 24) & 0xFF,
        (block >> 16) & 0xFF,
        (block >> 8) & 0xFF,
        block & 0xFF,
      ];
      final keystreamBlock =
          sha256.convert([...encKey, ...nonce, ...counterBytes]).bytes;
      final start = block * 32;
      final end = math.min(start + 32, input.length);
      for (int i = start; i < end; i++) {
        output[i] = input[i] ^ keystreamBlock[i - start];
      }
    }
    return output;
  }

  bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  String encryptBundleToJson(Map<String, dynamic> bundleData, String pin) {
    final salt = _randomBytes(16);
    final nonce = _randomBytes(16);
    final keys = _deriveKeys(pin, salt);

    final plainBytes = utf8.encode(jsonEncode(bundleData));
    final cipherBytes = _applyKeystream(plainBytes, keys.encKey, nonce);

    final hmac = Hmac(sha256, keys.macKey);
    final mac = hmac.convert([...salt, ...nonce, ...cipherBytes]).bytes;

    return jsonEncode({
      'app': 'DayAura',
      'format': vaultFormat,
      'exportVersion': currentVersion,
      'encrypted': true,
      'exportedAt': DateTime.now().toIso8601String(),
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'mac': base64Encode(mac),
      'payload': base64Encode(cipherBytes),
    });
  }

  Map<String, dynamic> decryptEnvelope(
    Map<String, dynamic> envelope,
    String pin,
  ) {
    try {
      final saltB64 = envelope['salt'] as String?;
      final nonceB64 = envelope['nonce'] as String?;
      final macB64 = envelope['mac'] as String?;
      final payloadB64 = envelope['payload'] as String?;
      if (saltB64 == null ||
          nonceB64 == null ||
          macB64 == null ||
          payloadB64 == null) {
        throw AccountVaultCorruptedException(
          'This DayAura account file is incomplete or corrupted.',
        );
      }

      final salt = base64Decode(saltB64);
      final nonce = base64Decode(nonceB64);
      final expectedMac = base64Decode(macB64);
      final cipherBytes = base64Decode(payloadB64);

      final keys = _deriveKeys(pin, salt);
      final actualMac = Hmac(sha256, keys.macKey)
          .convert([...salt, ...nonce, ...cipherBytes])
          .bytes;

      if (!_constantTimeEquals(actualMac, expectedMac)) {
        throw AccountVaultInvalidPinException(
          'Incorrect 6-digit PIN. Unable to unlock this account file.',
        );
      }

      final plainBytes = _applyKeystream(cipherBytes, keys.encKey, nonce);
      final decoded = jsonDecode(utf8.decode(plainBytes));
      if (decoded is! Map<String, dynamic>) {
        throw AccountVaultCorruptedException('Invalid decrypted vault structure.');
      }
      return decoded;
    } on AccountVaultInvalidPinException {
      rethrow;
    } on AccountVaultCorruptedException {
      rethrow;
    } catch (e) {
      throw AccountVaultCorruptedException('Could not read account file: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Collect & Restore Complete Account State
  // ---------------------------------------------------------------------------

  Future<dynamic> _readJsonIfExists(File file) async {
    try {
      if (await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          return jsonDecode(content);
        }
      }
    } catch (e) {
      debugPrint('[AccountVault] Failed reading ${file.path}: $e');
    }
    return null;
  }

  /// Collects Arena identity, friends, groups, P2P chats, custom categories,
  /// routine profile/tasks/settings, and journal media into a portable map.
  Future<Map<String, dynamic>> collectAccountState() async {
    final dir = await getApplicationDocumentsDirectory();

    // Ensure current Arena community profile exists on disk so export captures it.
    final arenaProfile = await CommunityProfileService.instance.loadProfile();

    final routineProfile =
        await _readJsonIfExists(File('${dir.path}/routine_profile.json'));
    final routineTasks =
        await _readJsonIfExists(File('${dir.path}/routine_tasks.json'));
    final routineSettings =
        await _readJsonIfExists(File('${dir.path}/routine_settings.json'));
    final todayJournal =
        await _readJsonIfExists(File('${dir.path}/today_journal.json'));
    final todayDistractions =
        await _readJsonIfExists(File('${dir.path}/today_distractions.json'));
    final joinedGroups =
        await _readJsonIfExists(File('${dir.path}/dayaura_joined_groups.json'));
    final customCategories =
        await _readJsonIfExists(File('${dir.path}/custom_categories.json'));
    final cachedPeers =
        await _readJsonIfExists(File('${dir.path}/arena_peers_cache.json'));
    final cachedProfiles =
        await _readJsonIfExists(File('${dir.path}/profiles_cache.json'));

    String? installTime;
    final installFile = File('${dir.path}/dayaura_install_time.txt');
    if (await installFile.exists()) {
      installTime = (await installFile.readAsString()).trim();
    }

    // Collect all local P2P / Group chat logs
    final p2pChats = <String, dynamic>{};
    final chatDir = Directory('${dir.path}/dayaura_p2p_chats');
    if (await chatDir.exists()) {
      for (final entity in chatDir.listSync().whereType<File>()) {
        final name = entity.uri.pathSegments.last;
        if (name.startsWith('chat_') && name.endsWith('.json')) {
          final parsed = await _readJsonIfExists(entity);
          if (parsed != null) {
            p2pChats[name] = parsed;
          }
        }
      }
    }

    // Collect journal images (if any) so rich notes keep images across installs
    final journalImages = <String, String>{};
    final imgDir = Directory('${dir.path}/journal_images');
    if (await imgDir.exists()) {
      for (final entity in imgDir.listSync().whereType<File>()) {
        try {
          final bytes = await entity.readAsBytes();
          // Guard against single giant files bloating backup abnormally (>10MB)
          if (bytes.length <= 10 * 1024 * 1024) {
            final name = entity.uri.pathSegments.last;
            journalImages[name] = base64Encode(bytes);
          }
        } catch (e) {
          debugPrint('[AccountVault] Skipped image ${entity.path}: $e');
        }
      }
    }

    return {
      'communityProfile': arenaProfile.toJson(),
      'routineProfile': ?routineProfile,
      if (installTime != null && installTime.isNotEmpty)
        'installTime': installTime,
      'joinedGroups': ?joinedGroups,
      'customCategories': ?customCategories,
      'cachedPeers': ?cachedPeers,
      'cachedProfiles': ?cachedProfiles,
      if (p2pChats.isNotEmpty) 'p2pChats': p2pChats,
      'routineTasks': ?routineTasks,
      'routineSettings': ?routineSettings,
      'todayJournal': ?todayJournal,
      'todayDistractions': ?todayDistractions,
      if (journalImages.isNotEmpty) 'journalImages': journalImages,
    };
  }

  /// Restores journal image files and rewrites any cross-device path prefixes.
  Future<void> _restoreJournalImages(
    Directory docDir,
    Map<String, dynamic> vault,
  ) async {
    final imagesRaw = vault['journalImages'];
    if (imagesRaw is! Map) return;
    final imgDir = Directory('${docDir.path}/journal_images');
    if (!await imgDir.exists()) await imgDir.create(recursive: true);

    for (final entry in imagesRaw.entries) {
      try {
        final safeName = entry.key.toString().split('/').last;
        final bytes = base64Decode(entry.value.toString());
        await File('${imgDir.path}/$safeName').writeAsBytes(bytes, flush: true);
      } catch (e) {
        debugPrint('[AccountVault] Error restoring image ${entry.key}: $e');
      }
    }
  }

  /// Restores full account state (identity, chats, groups, tasks, settings)
  /// from a decrypted vault map and refreshes in-memory singletons.
  Future<CommunityProfile?> restoreAccountState(
    Map<String, dynamic> vault,
  ) async {
    final dir = await getApplicationDocumentsDirectory();

    await _restoreJournalImages(dir, vault);

    // 1. Restore Arena Community Identity (`dayaura_community_profile.json`)
    CommunityProfile? restoredProfile;
    final rawCommunity = vault['communityProfile'];
    if (rawCommunity is Map) {
      final profileMap = Map<String, dynamic>.from(rawCommunity);
      restoredProfile = CommunityProfile.fromJson(profileMap);
      final file = File('${dir.path}/dayaura_community_profile.json');
      await file.writeAsString(jsonEncode(restoredProfile.toJson()), flush: true);
      CommunityProfileService.instance.resetMemoryCache();
      ArenaLiveService.instance.resetOwnershipCache();
      await CommunityProfileService.instance.loadProfile();
    }

    // 2. Restore App Installation Profile (`routine_profile.json`)
    final rawRoutineProfile = vault['routineProfile'];
    if (rawRoutineProfile is Map) {
      final profileMap = Map<String, dynamic>.from(rawRoutineProfile);
      await File('${dir.path}/routine_profile.json')
          .writeAsString(jsonEncode(profileMap), flush: true);
    } else if (restoredProfile != null) {
      // Ensure a restored Arena-only user bypasses first-time gate smoothly
      final rpFile = File('${dir.path}/routine_profile.json');
      if (!await rpFile.exists()) {
        final fallback = {
          'schemaVersion': 1,
          'status': 'Student',
          'country': 'Bangladesh',
          'age': 20,
          'goal': restoredProfile.categoryId,
          'createdAt': restoredProfile.createdAt.toIso8601String(),
          'installationId':
              '${restoredProfile.peerId.padRight(32, '0').substring(0, 8)}-'
                  '0000-4000-8000-'
                  '${restoredProfile.peerId.padRight(12, '0').substring(0, 12)}',
          'syncStatus': 'synced',
        };
        await rpFile.writeAsString(jsonEncode(fallback), flush: true);
      }
    }

    // 3. Restore Install Timestamp (`dayaura_install_time.txt`)
    final installTime = vault['installTime'] as String?;
    if (installTime != null && installTime.trim().isNotEmpty) {
      await File('${dir.path}/dayaura_install_time.txt')
          .writeAsString(installTime.trim(), flush: true);
    }

    // 4. Restore Joined Groups, Custom Categories, Offline Caches
    if (vault['joinedGroups'] is List) {
      await File('${dir.path}/dayaura_joined_groups.json')
          .writeAsString(jsonEncode(vault['joinedGroups']), flush: true);
    }
    if (vault['customCategories'] is List) {
      await File('${dir.path}/custom_categories.json')
          .writeAsString(jsonEncode(vault['customCategories']), flush: true);
      await StandardCategories.loadCustomCategories();
    }
    if (vault['cachedPeers'] is List) {
      await File('${dir.path}/arena_peers_cache.json')
          .writeAsString(jsonEncode(vault['cachedPeers']), flush: true);
    }
    if (vault['cachedProfiles'] is Map) {
      await File('${dir.path}/profiles_cache.json')
          .writeAsString(jsonEncode(vault['cachedProfiles']), flush: true);
    }

    // 5. Restore Local P2P & Group Chat Histories
    if (vault['p2pChats'] is Map) {
      final chatDir = Directory('${dir.path}/dayaura_p2p_chats');
      if (!await chatDir.exists()) await chatDir.create(recursive: true);
      final chatsMap = Map<String, dynamic>.from(vault['p2pChats'] as Map);
      for (final entry in chatsMap.entries) {
        final safeName = entry.key.split('/').last;
        if (safeName.startsWith('chat_') && safeName.endsWith('.json')) {
          await File('${chatDir.path}/$safeName')
              .writeAsString(jsonEncode(entry.value), flush: true);
        }
      }
    }

    // 6. Restore Tasks, Settings, Journal & Today Distractions
    if (vault['routineTasks'] is Map) {
      await File('${dir.path}/routine_tasks.json')
          .writeAsString(jsonEncode(vault['routineTasks']), flush: true);
    }
    if (vault['routineSettings'] is Map) {
      await File('${dir.path}/routine_settings.json')
          .writeAsString(jsonEncode(vault['routineSettings']), flush: true);
    }
    if (vault['todayJournal'] is Map) {
      await File('${dir.path}/today_journal.json')
          .writeAsString(jsonEncode(vault['todayJournal']), flush: true);
    }
    if (vault['todayDistractions'] != null) {
      await File('${dir.path}/today_distractions.json')
          .writeAsString(jsonEncode(vault['todayDistractions']), flush: true);
    }

    // 7. Re-register any custom category into memory (live stats will sync via Arena)
    if (restoredProfile != null) {
      StandardCategories.findById(restoredProfile.categoryId);
    }

    return restoredProfile;
  }

  /// Counts total P2P chats stored in a decrypted vault map for summary UI.
  int countChatsInVault(Map<String, dynamic> vault) {
    final chats = vault['p2pChats'];
    if (chats is Map) return chats.length;
    return 0;
  }

  // ---------------------------------------------------------------------------
  // Reusable UI Dialogs (Set 6-digit PIN & Enter 6-digit PIN)
  // ---------------------------------------------------------------------------

  Future<String?> promptSetPinDialog(BuildContext context) async {
    final pinCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? errorText;
    bool obscure = true;

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.lock_outline_rounded, color: Color(0xFF20B77A)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Protect Account File',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'This file is your portable DayAura Account (Identity, Arena chats, friends, groups, and history). Set a 6-digit PIN so nobody else can unlock or steal your account if they get this file.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: pinCtrl,
                  keyboardType: TextInputType.number,
                  obscureText: obscure,
                  maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Enter 6-Digit PIN',
                    border: const OutlineInputBorder(),
                    counterText: '',
                    suffixIcon: IconButton(
                      icon: Icon(
                        obscure ? Icons.visibility_off : Icons.visibility,
                      ),
                      onPressed: () => setModalState(() => obscure = !obscure),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: confirmCtrl,
                  keyboardType: TextInputType.number,
                  obscureText: obscure,
                  maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Confirm 6-Digit PIN',
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                ),
                if (errorText != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    errorText!,
                    style: TextStyle(
                      color: Theme.of(ctx).colorScheme.error,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx, null),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF20B77A),
              ),
              icon: const Icon(Icons.shield_rounded, size: 18),
              label: const Text('Encrypt & Save'),
              onPressed: () {
                final pin = pinCtrl.text.trim();
                final confirm = confirmCtrl.text.trim();
                if (pin.length != 6) {
                  setModalState(
                    () => errorText = 'PIN must be exactly 6 digits.',
                  );
                  return;
                }
                if (pin != confirm) {
                  setModalState(
                    () => errorText = 'PINs do not match. Try again.',
                  );
                  return;
                }
                Navigator.pop(dialogCtx, pin);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> promptEnterPinDialog(
    BuildContext context, {
    String? errorBanner,
  }) async {
    final pinCtrl = TextEditingController();
    String? localError = errorBanner;
    bool obscure = true;

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.key_rounded, color: Color(0xFF20B77A)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Unlock Account File',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Enter your 6-digit backup PIN to decrypt and log in to this DayAura account.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: pinCtrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                obscureText: obscure,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: '6-Digit PIN',
                  border: const OutlineInputBorder(),
                  counterText: '',
                  suffixIcon: IconButton(
                    icon: Icon(
                      obscure ? Icons.visibility_off : Icons.visibility,
                    ),
                    onPressed: () => setModalState(() => obscure = !obscure),
                  ),
                ),
                onSubmitted: (_) {
                  final pin = pinCtrl.text.trim();
                  if (pin.length == 6) {
                    Navigator.pop(dialogCtx, pin);
                  } else {
                    setModalState(
                      () => localError = 'Please enter all 6 digits.',
                    );
                  }
                },
              ),
              if (localError != null) ...[
                const SizedBox(height: 8),
                Text(
                  localError!,
                  style: TextStyle(
                    color: Theme.of(ctx).colorScheme.error,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx, null),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF20B77A),
              ),
              icon: const Icon(Icons.login_rounded, size: 18),
              label: const Text('Unlock & Login'),
              onPressed: () {
                final pin = pinCtrl.text.trim();
                if (pin.length != 6) {
                  setModalState(
                    () => localError = 'PIN must be exactly 6 digits.',
                  );
                  return;
                }
                Navigator.pop(dialogCtx, pin);
              },
            ),
          ],
        ),
      ),
    );
  }
}
