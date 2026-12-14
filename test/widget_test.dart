import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:eighthpage/licensing/license_service.dart';
import 'package:eighthpage/models/screenplay_document.dart';
import 'package:eighthpage/models/title_page_metadata.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Blank screenplay starts strictly with FADE IN: and strips frontmatter', () {
    final doc = ScreenplayDocument.blank(
      id: 'doc_1',
      title: 'Midnight Signal',
    );
    expect(doc.elements.length, 1);
    expect(doc.elements.first.text, 'FADE IN:');
    expect(
      doc.titlePage.toFountainFrontmatter(),
      contains('Title: Midnight Signal'),
    );
  });

  test('Empty TitlePageMetadata emits empty frontmatter', () {
    const meta = TitlePageMetadata();
    expect(meta.hasAnyContent, isFalse);
    expect(meta.toFountainFrontmatter(), isEmpty);
  });

  test('Offline Ed25519 license verification succeeds for valid key and rejects tampered key', () async {
    final ed = Ed25519();
    final keyPair = await ed.newKeyPair();
    final pubKey = await keyPair.extractPublicKey();

    final payloadBytes = utf8.encode(
      jsonEncode({
        'app': LicenseService.expectedAppId,
        'tier': 'pro',
        'licensee': 'Bravin Evans',
      }),
    );
    final sig = await ed.sign(payloadBytes, keyPair: keyPair);
    final token =
        '${base64UrlEncode(payloadBytes)}.${base64UrlEncode(sig.bytes)}';

    final service = LicenseService();
    final validRes = await service.verifyOfflineKey(
      token,
      overridePublicKeyBytes: pubKey.bytes,
    );
    expect(validRes.isPro, isTrue);
    expect(validRes.licensee, 'Bravin Evans');

    final tamperedRes = await service.verifyOfflineKey(
      '${token}x',
      overridePublicKeyBytes: pubKey.bytes,
    );
    expect(tamperedRes.isPro, isFalse);
  });
}
