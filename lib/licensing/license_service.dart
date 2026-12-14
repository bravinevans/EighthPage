import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef JsonMap = Map<String, dynamic>;

@immutable
class LicenseStatus {
  const LicenseStatus({
    required this.isPro,
    required this.daysRemaining,
    required this.isExpired,
    this.isFirstLaunch = false,
    this.shouldPromptOnStartup = false,
    this.clockRollbackDetected = false,
    this.licensee,
    this.errorMessage,
  });

  final bool isPro;
  final int daysRemaining;
  final bool isExpired;
  final bool isFirstLaunch;
  final bool shouldPromptOnStartup;
  final bool clockRollbackDetected;
  final String? licensee;
  final String? errorMessage;

  String get badgeLabel {
    if (isPro) return 'Pro Unlocked';
    if (clockRollbackDetected) return 'Evaluation: Clock check failed';
    if (isExpired) return 'Evaluation: Expired';
    return 'Evaluation: $daysRemaining ${daysRemaining == 1 ? 'day' : 'days'} remaining';
  }
}

class LicenseService {
  static const int evaluationDurationDays = 30;
  static const String _stateFileName = 'license_state.json';
  static const String expectedAppId = 'io.github.bravinevans.eighthpage';
  static const String pinnedPublicKeyBase64Url =
      'm8n2X4p9Q7vR1kL5wZ8tB3yC6fH0jM4sP9dG2xV7aN0=';

  final Ed25519 _ed25519 = Ed25519();

  Future<File> _getStateFile() async {
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, _stateFileName));
  }

  Future<LicenseStatus> evaluate() async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final state = await _readRawState();
    final bool isFirstLaunch = state['firstLaunchMs'] == null;
    final int firstLaunchMs = (state['firstLaunchMs'] as num?)?.toInt() ?? nowMs;
    final int lastSeenMs = (state['lastSeenMs'] as num?)?.toInt() ?? nowMs;
    final int? lastPromptMs = (state['lastPromptMs'] as num?)?.toInt();
    final storedKey = state['licenseKey'] as String?;

    if (storedKey != null && storedKey.trim().isNotEmpty) {
      final verified = await verifyOfflineKey(storedKey);
      if (verified.isPro) {
        await _writeRawState({
          'firstLaunchMs': firstLaunchMs,
          'lastSeenMs': nowMs > lastSeenMs ? nowMs : lastSeenMs,
          'lastPromptMs': ?lastPromptMs,
          'licenseKey': storedKey.trim(),
        });
        return verified;
      }
    }

    const int rollbackToleranceMs = 3600 * 1000;
    final bool clockRollback = nowMs + rollbackToleranceMs < lastSeenMs;
    final int effectiveNowMs = clockRollback ? lastSeenMs : nowMs;
    final int highWaterMs =
        effectiveNowMs > lastSeenMs ? effectiveNowMs : lastSeenMs;

    final elapsedMs = (effectiveNowMs - firstLaunchMs).clamp(0, 1 << 50);
    final elapsedDays = elapsedMs ~/ Duration.millisecondsPerDay;
    final remaining = clockRollback
        ? 0
        : (evaluationDurationDays - elapsedDays)
            .clamp(0, evaluationDurationDays);
    final bool isExpired = clockRollback || remaining <= 0;
    final bool dailyReminderDue = isExpired &&
        (lastPromptMs == null ||
            (effectiveNowMs - lastPromptMs) >= Duration.millisecondsPerDay);
    final bool shouldPromptOnStartup = isFirstLaunch || dailyReminderDue;
    final int? nextLastPromptMs =
        shouldPromptOnStartup ? effectiveNowMs : lastPromptMs;

    await _writeRawState({
      'firstLaunchMs': firstLaunchMs,
      'lastSeenMs': highWaterMs,
      'lastPromptMs': ?nextLastPromptMs,
      'licenseKey': ?storedKey,
    });

    if (clockRollback) {
      return const LicenseStatus(
        isPro: false,
        daysRemaining: 0,
        isExpired: true,
        shouldPromptOnStartup: true,
        clockRollbackDetected: true,
        errorMessage:
            'System clock rollback detected. Restore accurate time or enter a Pro key.',
      );
    }

    return LicenseStatus(
      isPro: false,
      daysRemaining: remaining,
      isExpired: isExpired,
      isFirstLaunch: isFirstLaunch,
      shouldPromptOnStartup: shouldPromptOnStartup,
    );
  }

  Future<LicenseStatus> verifyOfflineKey(
    String rawKey, {
    List<int>? overridePublicKeyBytes,
  }) async {
    final parts = rawKey.trim().split('.');
    if (parts.length != 2 || parts[0].isEmpty || parts[1].isEmpty) {
      return const LicenseStatus(
        isPro: false,
        daysRemaining: 0,
        isExpired: false,
        errorMessage: 'Invalid key format. Expected <payload>.<signature>.',
      );
    }

    try {
      final payloadBytes = base64Url.decode(base64Url.normalize(parts[0]));
      final signatureBytes = base64Url.decode(base64Url.normalize(parts[1]));
      if (signatureBytes.length != 64) {
        return const LicenseStatus(
          isPro: false,
          daysRemaining: 0,
          isExpired: false,
          errorMessage: 'Invalid Ed25519 signature length.',
        );
      }

      final pubKeyBytes = overridePublicKeyBytes ??
          base64Url.decode(base64Url.normalize(pinnedPublicKeyBase64Url));
      final publicKey = SimplePublicKey(pubKeyBytes, type: KeyPairType.ed25519);

      final isValid = await _ed25519.verify(
        payloadBytes,
        signature: Signature(signatureBytes, publicKey: publicKey),
      );
      if (!isValid) {
        return const LicenseStatus(
          isPro: false,
          daysRemaining: 0,
          isExpired: false,
          errorMessage: 'Cryptographic signature verification failed.',
        );
      }

      final payloadJson = jsonDecode(utf8.decode(payloadBytes));
      if (payloadJson is! JsonMap) {
        return const LicenseStatus(
          isPro: false,
          daysRemaining: 0,
          isExpired: false,
          errorMessage: 'Malformed license payload.',
        );
      }

      final appId = payloadJson['app'] as String? ?? '';
      final tier = payloadJson['tier'] as String? ?? '';
      final licensee = (payloadJson['licensee'] as String? ?? '').trim();

      if (appId != expectedAppId || tier != 'pro' || licensee.isEmpty) {
        return const LicenseStatus(
          isPro: false,
          daysRemaining: 0,
          isExpired: false,
          errorMessage: 'License payload does not match EighthPage Pro.',
        );
      }

      return LicenseStatus(
        isPro: true,
        daysRemaining: evaluationDurationDays,
        isExpired: false,
        licensee: licensee,
      );
    } catch (_) {
      return const LicenseStatus(
        isPro: false,
        daysRemaining: 0,
        isExpired: false,
        errorMessage: 'Unable to decode license key.',
      );
    }
  }

  Future<LicenseStatus> activateLicenseKey(
    String rawKey, {
    List<int>? overridePublicKeyBytes,
  }) async {
    final result = await verifyOfflineKey(
      rawKey,
      overridePublicKeyBytes: overridePublicKeyBytes,
    );
    if (!result.isPro) return result;

    final state = await _readRawState();
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    state['firstLaunchMs'] ??= nowMs;
    state['lastSeenMs'] = nowMs;
    state['licenseKey'] = rawKey.trim();
    await _writeRawState(state);
    return result;
  }

  Future<JsonMap> _readRawState() async {
    try {
      final file = await _getStateFile();
      if (!await file.exists()) return <String, dynamic>{};
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is JsonMap) return decoded;
    } catch (_) {}
    return <String, dynamic>{};
  }

  Future<void> _writeRawState(JsonMap data) async {
    final file = await _getStateFile();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(data),
      flush: true,
    );
    await tmp.rename(file.path);
  }
}
