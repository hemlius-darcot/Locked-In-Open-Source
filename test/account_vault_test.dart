import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:routine_app/community/account_vault_service.dart';
import 'package:routine_app/community/community_profile_service.dart';
import 'package:routine_app/routine_history.dart';

void main() {
  group('AccountVaultService Security & Portable Account Tests', () {
    test('Encrypts and decrypts complete account bundle with 6-digit PIN', () {
      final vault = AccountVaultService.instance;
      const pin = '482910';

      final profile = CommunityProfile(
        peerId: 'peer_abc123xyz789',
        nickname: 'FocusWarrior_668',
        avatar: '🔥',
        categoryId: 'Online-Marketing',
        onboardingDone: true,
        friends: ['peer_friend_1', 'peer_friend_2'],
        sentFriendRequests: ['peer_req_1'],
        createdAt: DateTime.utc(2026, 11, 20, 10, 30),
        ownerToken: 'a1b2c3d4e5f60718293a4b5c6d7e8f90',
      );

      final bundle = {
        'app': 'DayAura',
        'exportVersion': 3,
        'records': [
          RoutineDayRecord(
            date: DateTime(2026, 11, 24),
            progress: 72.5,
            mode: 'Auto',
          ).toJson(),
        ],
        'communityProfile': profile.toJson(),
        'p2pChats': {
          'chat_peer_friend_1.json': [
            {
              'id': 'm1',
              'senderId': 'peer_friend_1',
              'isMe': false,
              'text': 'Ajke study start korbo!',
              'timestamp': '2026-11-24T12:00:00.000Z',
            }
          ],
        },
        'joinedGroups': [
          {'gid': 'group_1', 'name': 'Focus Group', 'cat': 'Online-Marketing'}
        ],
        'customCategories': [
          {
            'id': 'Online-Marketing',
            'name': 'Online Marketing',
            'group': 'Custom Community',
            'icon': '🎯',
            'description': 'Marketing focus group',
          }
        ],
      };

      final encryptedJson = vault.encryptBundleToJson(bundle, pin);
      final envelope = jsonDecode(encryptedJson) as Map<String, dynamic>;

      expect(vault.isEncryptedVaultMap(envelope), isTrue);
      // Plaintext fields must NOT be exposed in top-level envelope
      expect(envelope.containsKey('communityProfile'), isFalse);
      expect(envelope.containsKey('p2pChats'), isFalse);
      expect(envelope.containsKey('records'), isFalse);
      expect(encryptedJson.contains('FocusWarrior_668'), isFalse);
      expect(encryptedJson.contains('Ajke study start korbo!'), isFalse);
      expect(encryptedJson.contains('a1b2c3d4e5f60718293a4b5c6d7e8f90'), isFalse);

      // Correct PIN restores exact account identity and chats
      final decrypted = vault.decryptEnvelope(envelope, pin);
      final restoredProfile = CommunityProfile.fromJson(
        Map<String, dynamic>.from(decrypted['communityProfile'] as Map),
      );
      expect(restoredProfile.peerId, equals('peer_abc123xyz789'));
      expect(restoredProfile.ownerToken, equals('a1b2c3d4e5f60718293a4b5c6d7e8f90'));
      expect(restoredProfile.nickname, equals('FocusWarrior_668'));
      expect(restoredProfile.categoryId, equals('Online-Marketing'));
      expect(restoredProfile.onboardingDone, isTrue);
      expect(restoredProfile.friends, equals(['peer_friend_1', 'peer_friend_2']));
      expect(vault.countChatsInVault(decrypted), equals(1));

      final validatedRecords =
          RoutineHistoryStore().validateDecodedImportData(decrypted);
      expect(validatedRecords, isNotNull);
      expect(validatedRecords!.length, equals(1));
      expect(validatedRecords.first.progress, equals(72.5));
    });

    test('Rejects incorrect 6-digit PIN and tampered payloads', () {
      final vault = AccountVaultService.instance;
      const correctPin = '123456';
      const wrongPin = '654321';

      final encryptedJson = vault.encryptBundleToJson({'test': 'secret'}, correctPin);
      final envelope = jsonDecode(encryptedJson) as Map<String, dynamic>;

      expect(
        () => vault.decryptEnvelope(envelope, wrongPin),
        throwsA(isA<AccountVaultInvalidPinException>()),
      );

      // Tamper with payload
      final tampered = Map<String, dynamic>.from(envelope);
      final payloadStr = tampered['payload'] as String;
      tampered['payload'] = payloadStr.replaceFirst(
        payloadStr[0],
        payloadStr[0] == 'A' ? 'B' : 'A',
      );

      expect(
        () => vault.decryptEnvelope(tampered, correctPin),
        throwsA(isA<AccountVaultInvalidPinException>()),
      );
    });
  });
}
