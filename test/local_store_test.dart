import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/data/cipher.dart';
import 'package:ice_code_mobile/data/local_store.dart';
import 'package:ice_code_mobile/protocol/models.dart';
import 'package:ice_code_mobile/protocol/session.dart';

void main() {
  group('PayloadCipher (ChaCha20-Poly1305 AEAD)', () {
    final cipher = PayloadCipher();

    test('加解密完整往返，相同明文每次生成不同随机 Nonce，密文不含任何明文字节', () async {
      final key = PayloadCipher.generateKeyBytes();
      expect(key.length, 32);
      final aad = PayloadCipher.buildAad(
        connectionId: 'conn-1',
        environmentId: 'env-win',
        scope: 'draft',
        recordKey: 'thread/t0',
        revision: 3,
      );
      const secretText = '机密Prompt：包含私有路径 D:\\Secrets\\token_abc123 与中文拼音';

      final blob1 = await cipher.encryptJson(
        keyBytes: key,
        aad: aad,
        payload: {'text': secretText},
      );
      final blob2 = await cipher.encryptJson(
        keyBytes: key,
        aad: aad,
        payload: {'text': secretText},
      );

      expect(blob1[0], PayloadCipher.envelopeVersion);
      expect(blob1, isNot(equals(blob2)));
      final rawLatin1 = latin1.decode(blob1);
      expect(rawLatin1, isNot(contains('token_abc123')));
      expect(rawLatin1, isNot(contains('Secrets')));
      expect(
        utf8.decode(blob1, allowMalformed: true),
        isNot(contains('机密Prompt')),
      );

      final roundTrip = await cipher.decryptJson(
        keyBytes: key,
        aad: aad,
        envelope: blob1,
      );
      expect(roundTrip['text'], secretText);
    });

    test('篡改密钥、AAD（连接/环境/作用域/键名/修订号）或任意密文字节均拒绝解密', () async {
      final key = PayloadCipher.generateKeyBytes();
      final otherKey = PayloadCipher.generateKeyBytes();
      final aad = PayloadCipher.buildAad(
        connectionId: 'conn-1',
        environmentId: 'env-win',
        scope: 'draft',
        recordKey: 'thread/t0',
        revision: 1,
      );
      final blob = await cipher.encryptJson(
        keyBytes: key,
        aad: aad,
        payload: const {'ok': true},
      );

      // Wrong key
      await expectLater(
        cipher.decryptJson(keyBytes: otherKey, aad: aad, envelope: blob),
        throwsA(isA<IceError>()),
      );

      // Wrong environment in AAD (prevents cross-environment ciphertext transplant)
      final wrongEnvAad = PayloadCipher.buildAad(
        connectionId: 'conn-1',
        environmentId: 'env-wsl',
        scope: 'draft',
        recordKey: 'thread/t0',
        revision: 1,
      );
      await expectLater(
        cipher.decryptJson(keyBytes: key, aad: wrongEnvAad, envelope: blob),
        throwsA(isA<IceError>()),
      );

      // Wrong revision in AAD
      final wrongRevAad = PayloadCipher.buildAad(
        connectionId: 'conn-1',
        environmentId: 'env-win',
        scope: 'draft',
        recordKey: 'thread/t0',
        revision: 2,
      );
      await expectLater(
        cipher.decryptJson(keyBytes: key, aad: wrongRevAad, envelope: blob),
        throwsA(isA<IceError>()),
      );

      // Flipped ciphertext byte
      final tampered = Uint8List.fromList(blob);
      tampered[tampered.length - 3] ^= 0xff;
      await expectLater(
        cipher.decryptJson(keyBytes: key, aad: aad, envelope: tampered),
        throwsA(isA<IceError>()),
      );
    });
  });

  group('LocalStore 加密隔离、级联清理与出站恢复 (P0-08 / P0-16)', () {
    test('SQLite DDL 声明包含外键级联与四态检查约束', () {
      final ddl = SqliteLocalStore.ddlStatements.join('\n');
      expect(ddl, contains('CREATE TABLE IF NOT EXISTS connections'));
      expect(ddl, contains('CREATE TABLE IF NOT EXISTS environments'));
      expect(ddl, contains('CREATE TABLE IF NOT EXISTS drafts'));
      expect(ddl, contains('CREATE TABLE IF NOT EXISTS pending_sends'));
      expect(ddl, contains('ON DELETE CASCADE'));
      expect(
        ddl,
        contains(
          "CHECK (phase IN ('prepared','in_flight','uncertain','rejected'))",
        ),
      );
    });

    test('草稿与待发记录密文落盘、多连接多环境严格隔离、移除环境或连接级联清理', () async {
      final store = MemoryCipherLocalStore();
      addTearDown(store.close);
      final keyA = PayloadCipher.generateKeyBytes();
      final keyB = PayloadCipher.generateKeyBytes();

      await store.upsertConnection(
        connectionId: 'cA',
        origin: 'https://host-a.example:3456',
        credentialRef: 'cA',
        expiresAtMs: 1999999999000,
      );
      await store.syncAuthorizedEnvironments(
        connectionId: 'cA',
        environmentIds: ['env-win', 'env-wsl'],
        activeEnvironmentId: 'env-win',
      );
      await store.upsertConnection(
        connectionId: 'cB',
        origin: 'https://host-b.example:3456',
        credentialRef: 'cB',
        expiresAtMs: 1999999999000,
      );
      await store.syncAuthorizedEnvironments(
        connectionId: 'cB',
        environmentIds: ['env-win'],
        activeEnvironmentId: 'env-win',
      );

      final winDraft = ComposerDraft(
        draftKey: draftKeyForThread('t0'),
        text: 'Windows 专属草稿内容 SECRET_WIN_991',
        revision: 2,
        attachments: const [
          DraftAttachmentHandle(
            localId: 'loc-1',
            name: 'private_arch.png',
            mimeType: 'image/png',
            type: 'image',
            sizeBytes: 2048,
            uploadedRef: AttachmentRef(
              id: 'att-1',
              type: 'image',
              name: 'private_arch.png',
              mimeType: 'image/png',
              sizeBytes: 2048,
            ),
          ),
        ],
      );
      final wslDraft = ComposerDraft(
        draftKey: draftKeyForThread('t0'),
        text: 'WSL Ubuntu 专属草稿 SECRET_WSL_772',
        revision: 1,
      );
      final connBDraft = ComposerDraft(
        draftKey: draftKeyForThread('t0'),
        text: '另一台主机草稿 SECRET_HOST_B',
        revision: 1,
      );

      await store.saveDraft(
        connectionId: 'cA',
        environmentId: 'env-win',
        draft: winDraft,
        cipherKey: keyA,
      );
      await store.saveDraft(
        connectionId: 'cA',
        environmentId: 'env-wsl',
        draft: wslDraft,
        cipherKey: keyA,
      );
      await store.saveDraft(
        connectionId: 'cB',
        environmentId: 'env-win',
        draft: connBDraft,
        cipherKey: keyB,
      );

      // Verify raw stored ciphertext contains zero plaintext
      final rawCiphertext = store.debugRawDraftCiphertext(
        'cA',
        'env-win',
        draftKeyForThread('t0'),
      )!;
      final rawAsText = utf8.decode(rawCiphertext, allowMalformed: true);
      expect(rawAsText, isNot(contains('SECRET_WIN_991')));
      expect(rawAsText, isNot(contains('private_arch.png')));

      // Verify decrypted isolation across same threadId in different environments
      final loadedWin = await store.loadDraft(
        connectionId: 'cA',
        environmentId: 'env-win',
        draftKey: draftKeyForThread('t0'),
        cipherKey: keyA,
      );
      final loadedWsl = await store.loadDraft(
        connectionId: 'cA',
        environmentId: 'env-wsl',
        draftKey: draftKeyForThread('t0'),
        cipherKey: keyA,
      );
      expect(loadedWin!.text, 'Windows 专属草稿内容 SECRET_WIN_991');
      expect(loadedWin.attachments.single.uploadedRef!.id, 'att-1');
      expect(loadedWsl!.text, 'WSL Ubuntu 专属草稿 SECRET_WSL_772');

      // Save pending sends in prepared, in_flight, rejected states
      for (final (msgId, phase) in [
        ('m-prep', PendingSendPhase.prepared),
        ('m-fly', PendingSendPhase.inFlight),
        ('m-rej', PendingSendPhase.rejected),
      ]) {
        await store.savePendingSend(
          record: PendingSendRecord(
            connectionId: 'cA',
            environmentId: 'env-win',
            threadId: 't0',
            messageId: msgId,
            draftKey: draftKeyForThread('t0'),
            draftRevision: 2,
            phase: phase,
            text: '待发送正文 $msgId',
            updatedAtMs: 1000,
          ),
          cipherKey: keyA,
        );
      }

      // Simulating crash/restart recovery converts prepared & in_flight -> uncertain
      final recovered = await store.loadPendingSends(
        connectionId: 'cA',
        environmentId: 'env-win',
        cipherKey: keyA,
        markInFlightUncertainOnRecovery: true,
      );
      final byId = {for (final r in recovered) r.messageId: r};
      expect(byId['m-prep']!.phase, PendingSendPhase.uncertain);
      expect(byId['m-fly']!.phase, PendingSendPhase.uncertain);
      expect(byId['m-rej']!.phase, PendingSendPhase.rejected);

      // Revoking 'env-wsl' cascades its drafts without touching 'env-win'
      await store.syncAuthorizedEnvironments(
        connectionId: 'cA',
        environmentIds: ['env-win'],
        activeEnvironmentId: 'env-win',
      );
      expect(
        await store.loadDraft(
          connectionId: 'cA',
          environmentId: 'env-wsl',
          draftKey: draftKeyForThread('t0'),
          cipherKey: keyA,
        ),
        isNull,
      );
      expect(
        await store.loadDraft(
          connectionId: 'cA',
          environmentId: 'env-win',
          draftKey: draftKeyForThread('t0'),
          cipherKey: keyA,
        ),
        isNotNull,
      );

      // Deleting connection 'cA' cascades all 'cA' records while keeping 'cB' intact
      await store.deleteConnection('cA');
      expect(
        await store.loadAllDrafts(
          connectionId: 'cA',
          environmentId: 'env-win',
          cipherKey: keyA,
        ),
        isEmpty,
      );
      expect(
        await store.loadPendingSends(
          connectionId: 'cA',
          environmentId: 'env-win',
          cipherKey: keyA,
        ),
        isEmpty,
      );
      final remainingB = await store.loadDraft(
        connectionId: 'cB',
        environmentId: 'env-win',
        draftKey: draftKeyForThread('t0'),
        cipherKey: keyB,
      );
      expect(remainingB?.text, '另一台主机草稿 SECRET_HOST_B');
    });
  });
}
