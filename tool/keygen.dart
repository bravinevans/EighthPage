import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';

const String appId = 'io.github.bravinevans.eighthpage';

String _b64Url(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

File _seedFile() {
  final home = Platform.environment['HOME'] ?? '.';
  return File('$home/.config/eighthpage-keygen/ed25519_seed.b64');
}

Future<void> main(List<String> args) async {
  final ed25519 = Ed25519();
  final seedFile = _seedFile();

  if (args.contains('--init')) {
    if (await seedFile.exists() && !args.contains('--force')) {
      stderr.writeln(
        'Seed already exists at ${seedFile.path}. Pass --force to overwrite.',
      );
      exit(1);
    }
    await seedFile.parent.create(recursive: true);
    final keyPair = await ed25519.newKeyPair();
    final seedBytes = await keyPair.extractPrivateKeyBytes();
    final pubKey = await keyPair.extractPublicKey();

    await seedFile.writeAsString('${_b64Url(seedBytes)}\n');
    if (!Platform.isWindows) {
      await Process.run('chmod', ['600', seedFile.path]);
    }

    stdout.writeln('PRIVATE_SEED_PATH=${seedFile.path}');
    stdout.writeln('PUBLIC_KEY_B64URL=${_b64Url(pubKey.bytes)}');
    return;
  }

  final licensee = args.where((a) => !a.startsWith('--')).join(' ').trim();
  if (licensee.isEmpty) {
    stderr.writeln('Usage:');
    stderr.writeln('  eighthpage-keygen --init');
    stderr.writeln('  eighthpage-keygen "Licensee Name"');
    exit(1);
  }

  if (!await seedFile.exists()) {
    stderr.writeln('Missing private seed at ${seedFile.path}. Run --init first.');
    exit(1);
  }

  final seedB64 = (await seedFile.readAsString()).trim();
  final seedBytes = base64Url.decode(base64Url.normalize(seedB64));
  final keyPair = await ed25519.newKeyPairFromSeed(seedBytes);

  final payload = <String, dynamic>{
    'app': appId,
    'tier': 'pro',
    'licensee': licensee,
    'issuedAt': DateTime.now().toUtc().toIso8601String(),
  };

  final payloadBytes = utf8.encode(jsonEncode(payload));
  final signature = await ed25519.sign(payloadBytes, keyPair: keyPair);
  final licenseKey = '${_b64Url(payloadBytes)}.${_b64Url(signature.bytes)}';

  stdout.writeln(licenseKey);
}
