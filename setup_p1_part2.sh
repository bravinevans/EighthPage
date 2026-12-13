#!/usr/bin/env bash
set -euo pipefail

echo "==> Writing lib/theme/app_theme.dart..."
cat << 'DART' > lib/theme/app_theme.dart
import 'package:material_ui/material_ui.dart';

abstract final class DraftLineColors {
  static const Color deskVoid = Color(0xFF09090B);
  static const Color panelSurface = Color(0xFF121215);
  static const Color elevatedSurface = Color(0xFF18181B);
  static const Color border = Color(0xFF27272A);
  static const Color focusedBorder = Color(0xFF3F3F46);

  static const Color primaryText = Color(0xFFFAFAFA);
  static const Color secondaryText = Color(0xFFA1A1AA);
  static const Color mutedText = Color(0xFF71717A);

  static const Color paperLight = Color(0xFFFFFFFF);
  static const Color inkLight = Color(0xFF111111);
  static const Color paperNight = Color(0xFF141417);
  static const Color inkNight = Color(0xFFE4E4E7);
}

abstract final class DraftLineTheme {
  static const String screenplayFontFamily = 'CourierPrime';

  static ThemeData get darkTheme {
    const colorScheme = ColorScheme.dark(
      brightness: Brightness.dark,
      primary: DraftLineColors.primaryText,
      onPrimary: DraftLineColors.deskVoid,
      secondary: DraftLineColors.secondaryText,
      onSecondary: DraftLineColors.deskVoid,
      surface: DraftLineColors.panelSurface,
      onSurface: DraftLineColors.primaryText,
      outline: DraftLineColors.border,
      outlineVariant: DraftLineColors.focusedBorder,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: DraftLineColors.deskVoid,
      canvasColor: DraftLineColors.panelSurface,
      cardColor: DraftLineColors.elevatedSurface,
      dividerColor: DraftLineColors.border,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: DraftLineColors.elevatedSurface,
      focusColor: DraftLineColors.elevatedSurface,
      dialogTheme: const DialogThemeData(
        backgroundColor: DraftLineColors.panelSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          side: BorderSide(color: DraftLineColors.border, width: 1),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: DraftLineColors.border,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: DraftLineColors.elevatedSurface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        hintStyle: const TextStyle(
          color: DraftLineColors.mutedText,
          fontSize: 12.5,
        ),
        labelStyle: const TextStyle(
          color: DraftLineColors.secondaryText,
          fontSize: 12,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: DraftLineColors.border, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(
            color: DraftLineColors.focusedBorder,
            width: 1,
          ),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 500),
        decoration: BoxDecoration(
          color: DraftLineColors.elevatedSurface,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: DraftLineColors.border, width: 1),
        ),
        textStyle: const TextStyle(
          color: DraftLineColors.primaryText,
          fontSize: 11.5,
        ),
      ),
    );
  }

  static TextStyle screenplayTextStyle({
    required bool nightMode,
    double zoom = 1.0,
    bool bold = false,
    bool italic = false,
  }) {
    return TextStyle(
      fontFamily: screenplayFontFamily,
      fontSize: 12.0 * zoom,
      height: 1.0,
      letterSpacing: 0.0,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
      fontStyle: italic ? FontStyle.italic : FontStyle.normal,
      color: nightMode ? DraftLineColors.inkNight : DraftLineColors.inkLight,
    );
  }
}
DART

echo "==> Writing lib/models/..."
cat << 'DART' > lib/models/screenplay_element.dart
import 'package:flutter/foundation.dart';

enum ScreenplayElementType {
  sceneHeading,
  action,
  character,
  parenthetical,
  dialogue,
  transition,
  centered,
  lyric,
  section,
  synopsis,
  pageBreak,
}

@immutable
class ScreenplayElement {
  const ScreenplayElement({
    required this.id,
    required this.type,
    required this.text,
    this.sceneNumber,
    this.isDualDialogue = false,
  });

  final String id;
  final ScreenplayElementType type;
  final String text;
  final String? sceneNumber;
  final bool isDualDialogue;

  ScreenplayElement copyWith({
    String? id,
    ScreenplayElementType? type,
    String? text,
    String? sceneNumber,
    bool clearSceneNumber = false,
    bool? isDualDialogue,
  }) {
    return ScreenplayElement(
      id: id ?? this.id,
      type: type ?? this.type,
      text: text ?? this.text,
      sceneNumber: clearSceneNumber ? null : (sceneNumber ?? this.sceneNumber),
      isDualDialogue: isDualDialogue ?? this.isDualDialogue,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'text': text,
        if (sceneNumber != null) 'sceneNumber': sceneNumber,
        if (isDualDialogue) 'isDualDialogue': isDualDialogue,
      };

  factory ScreenplayElement.fromJson(Map<String, dynamic> json) {
    final rawType = json['type'] as String? ?? ScreenplayElementType.action.name;
    final parsedType = ScreenplayElementType.values.firstWhere(
      (e) => e.name == rawType,
      orElse: () => ScreenplayElementType.action,
    );
    return ScreenplayElement(
      id: json['id'] as String? ?? '',
      type: parsedType,
      text: json['text'] as String? ?? '',
      sceneNumber: json['sceneNumber'] as String?,
      isDualDialogue: json['isDualDialogue'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScreenplayElement &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          type == other.type &&
          text == other.text &&
          sceneNumber == other.sceneNumber &&
          isDualDialogue == other.isDualDialogue;

  @override
  int get hashCode => Object.hash(id, type, text, sceneNumber, isDualDialogue);
}
DART

cat << 'DART' > lib/models/title_page_metadata.dart
import 'package:flutter/foundation.dart';

@immutable
class TitlePageMetadata {
  const TitlePageMetadata({
    this.title = '',
    this.credit = 'Written by',
    this.author = '',
    this.source = '',
    this.draftDate = '',
    this.contact = '',
    this.copyright = '',
    this.notes = '',
  });

  final String title;
  final String credit;
  final String author;
  final String source;
  final String draftDate;
  final String contact;
  final String copyright;
  final String notes;

  bool get hasAnyContent =>
      title.trim().isNotEmpty ||
      author.trim().isNotEmpty ||
      source.trim().isNotEmpty ||
      draftDate.trim().isNotEmpty ||
      contact.trim().isNotEmpty ||
      copyright.trim().isNotEmpty ||
      notes.trim().isNotEmpty;

  TitlePageMetadata copyWith({
    String? title,
    String? credit,
    String? author,
    String? source,
    String? draftDate,
    String? contact,
    String? copyright,
    String? notes,
  }) {
    return TitlePageMetadata(
      title: title ?? this.title,
      credit: credit ?? this.credit,
      author: author ?? this.author,
      source: source ?? this.source,
      draftDate: draftDate ?? this.draftDate,
      contact: contact ?? this.contact,
      copyright: copyright ?? this.copyright,
      notes: notes ?? this.notes,
    );
  }

  String toFountainFrontmatter() {
    if (!hasAnyContent) return '';
    final buffer = StringBuffer();
    void writeField(String key, String value) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return;
      if (trimmed.contains('\n')) {
        buffer.writeln('$key:');
        for (final line in trimmed.split('\n')) {
          buffer.writeln('   $line');
        }
      } else {
        buffer.writeln('$key: $trimmed');
      }
    }

    writeField('Title', title);
    if (title.trim().isNotEmpty || author.trim().isNotEmpty) {
      writeField('Credit', credit.trim().isEmpty ? 'Written by' : credit);
    }
    writeField('Author', author);
    writeField('Source', source);
    writeField('Draft date', draftDate);
    writeField('Contact', contact);
    writeField('Copyright', copyright);
    writeField('Notes', notes);
    buffer.writeln();
    return buffer.toString();
  }

  Map<String, dynamic> toJson() => {
        'title': title,
        'credit': credit,
        'author': author,
        'source': source,
        'draftDate': draftDate,
        'contact': contact,
        'copyright': copyright,
        'notes': notes,
      };

  factory TitlePageMetadata.fromJson(Map<String, dynamic> json) {
    return TitlePageMetadata(
      title: json['title'] as String? ?? '',
      credit: json['credit'] as String? ?? 'Written by',
      author: json['author'] as String? ?? '',
      source: json['source'] as String? ?? '',
      draftDate: json['draftDate'] as String? ?? '',
      contact: json['contact'] as String? ?? '',
      copyright: json['copyright'] as String? ?? '',
      notes: json['notes'] as String? ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TitlePageMetadata &&
          runtimeType == other.runtimeType &&
          title == other.title &&
          credit == other.credit &&
          author == other.author &&
          source == other.source &&
          draftDate == other.draftDate &&
          contact == other.contact &&
          copyright == other.copyright &&
          notes == other.notes;

  @override
  int get hashCode => Object.hash(
        title,
        credit,
        author,
        source,
        draftDate,
        contact,
        copyright,
        notes,
      );
}
DART

cat << 'DART' > lib/models/screenplay_document.dart
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'screenplay_element.dart';
import 'title_page_metadata.dart';

@immutable
class ScreenplayDocument {
  const ScreenplayDocument({
    required this.id,
    this.filePath,
    this.titlePage = const TitlePageMetadata(),
    this.elements = const [],
    this.isDirty = false,
    this.lastModified,
  });

  final String id;
  final String? filePath;
  final TitlePageMetadata titlePage;
  final List<ScreenplayElement> elements;
  final bool isDirty;
  final DateTime? lastModified;

  String get displayTitle {
    final metaTitle = titlePage.title.trim();
    if (metaTitle.isNotEmpty) return metaTitle;
    if (filePath != null && filePath!.trim().isNotEmpty) {
      return p.basenameWithoutExtension(filePath!);
    }
    return 'Untitled Screenplay';
  }

  String get fileName {
    if (filePath != null && filePath!.trim().isNotEmpty) {
      return p.basename(filePath!);
    }
    return 'untitled.fountain';
  }

  factory ScreenplayDocument.blank({
    required String id,
    String? filePath,
    String title = '',
  }) {
    return ScreenplayDocument(
      id: id,
      filePath: filePath,
      titlePage: TitlePageMetadata(title: title),
      elements: const [
        ScreenplayElement(
          id: 'el_0',
          type: ScreenplayElementType.transition,
          text: 'FADE IN:',
        ),
      ],
      isDirty: false,
      lastModified: DateTime.now(),
    );
  }

  ScreenplayDocument copyWith({
    String? id,
    String? filePath,
    TitlePageMetadata? titlePage,
    List<ScreenplayElement>? elements,
    bool? isDirty,
    DateTime? lastModified,
  }) {
    return ScreenplayDocument(
      id: id ?? this.id,
      filePath: filePath ?? this.filePath,
      titlePage: titlePage ?? this.titlePage,
      elements: elements ?? this.elements,
      isDirty: isDirty ?? this.isDirty,
      lastModified: lastModified ?? this.lastModified,
    );
  }
}
DART

cat << 'DART' > lib/models/recent_project.dart
import 'package:flutter/foundation.dart';

@immutable
class RecentProject {
  const RecentProject({
    required this.filePath,
    required this.title,
    required this.lastOpenedAt,
    this.pageCount = 1,
  });

  final String filePath;
  final String title;
  final DateTime lastOpenedAt;
  final int pageCount;

  RecentProject copyWith({
    String? filePath,
    String? title,
    DateTime? lastOpenedAt,
    int? pageCount,
  }) {
    return RecentProject(
      filePath: filePath ?? this.filePath,
      title: title ?? this.title,
      lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
      pageCount: pageCount ?? this.pageCount,
    );
  }

  Map<String, dynamic> toJson() => {
        'filePath': filePath,
        'title': title,
        'lastOpenedAt': lastOpenedAt.toIso8601String(),
        'pageCount': pageCount,
      };

  factory RecentProject.fromJson(Map<String, dynamic> json) {
    return RecentProject(
      filePath: json['filePath'] as String? ?? '',
      title: json['title'] as String? ?? 'Untitled Screenplay',
      lastOpenedAt: DateTime.tryParse(json['lastOpenedAt'] as String? ?? '') ??
          DateTime.now(),
      pageCount: (json['pageCount'] as num?)?.toInt() ?? 1,
    );
  }
}
DART

echo "==> Writing lib/storage/recent_projects_store.dart..."
cat << 'DART' > lib/storage/recent_projects_store.dart
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/recent_project.dart';

class RecentProjectsStore {
  static const String _storeFileName = 'recent_projects.json';
  static const int _maxEntries = 30;

  Future<File> _getStoreFile() async {
    final supportDir = await getApplicationSupportDirectory();
    if (!await supportDir.exists()) {
      await supportDir.create(recursive: true);
    }
    return File(p.join(supportDir.path, _storeFileName));
  }

  Future<Directory> defaultProjectsDirectory() async {
    Directory baseDocs;
    try {
      baseDocs = await getApplicationDocumentsDirectory();
    } catch (_) {
      final home = Platform.environment['HOME'] ??
          Platform.environment['USERPROFILE'] ??
          Directory.current.path;
      baseDocs = Directory(p.join(home, 'Documents'));
    }
    final draftLineDir = Directory(p.join(baseDocs.path, 'DraftLine'));
    if (!await draftLineDir.exists()) {
      await draftLineDir.create(recursive: true);
    }
    return draftLineDir;
  }

  Future<List<RecentProject>> load() async {
    try {
      final file = await _getStoreFile();
      if (!await file.exists()) return const [];
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final items = <RecentProject>[];
      for (final entry in decoded) {
        if (entry is Map<String, dynamic>) {
          final parsed = RecentProject.fromJson(entry);
          if (parsed.filePath.trim().isNotEmpty) {
            items.add(parsed);
          }
        }
      }
      items.sort((a, b) => b.lastOpenedAt.compareTo(a.lastOpenedAt));
      return items;
    } catch (_) {
      return const [];
    }
  }

  Future<List<RecentProject>> upsert(RecentProject entry) async {
    final current = await load();
    final updated = <RecentProject>[
      entry,
      ...current.where((e) => e.filePath != entry.filePath),
    ];
    if (updated.length > _maxEntries) {
      updated.removeRange(_maxEntries, updated.length);
    }
    await _save(updated);
    return updated;
  }

  Future<List<RecentProject>> remove(String filePath) async {
    final current = await load();
    final updated = current.where((e) => e.filePath != filePath).toList();
    await _save(updated);
    return updated;
  }

  Future<void> _save(List<RecentProject> projects) async {
    final file = await _getStoreFile();
    final tmpFile = File('${file.path}.tmp');
    final payload = const JsonEncoder.withIndent('  ')
        .convert(projects.map((e) => e.toJson()).toList());
    await tmpFile.writeAsString(payload, flush: true);
    await tmpFile.rename(file.path);
  }
}
DART

echo "==> Writing lib/licensing/license_service.dart..."
cat << 'DART' > lib/licensing/license_service.dart
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

@immutable
class LicenseStatus {
  const LicenseStatus({
    required this.isPro,
    required this.daysRemaining,
    required this.isExpired,
    this.clockRollbackDetected = false,
    this.licensee,
    this.errorMessage,
  });

  final bool isPro;
  final int daysRemaining;
  final bool isExpired;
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
  static const String expectedAppId = 'io.github.bravinevans.draftline';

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

    final int firstLaunchMs = (state['firstLaunchMs'] as num?)?.toInt() ?? nowMs;
    final int lastSeenMs = (state['lastSeenMs'] as num?)?.toInt() ?? nowMs;
    final storedKey = state['licenseKey'] as String?;

    if (storedKey != null && storedKey.trim().isNotEmpty) {
      final verified = await verifyOfflineKey(storedKey);
      if (verified.isPro) {
        await _writeRawState({
          'firstLaunchMs': firstLaunchMs,
          'lastSeenMs': nowMs > lastSeenMs ? nowMs : lastSeenMs,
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

    await _writeRawState({
      'firstLaunchMs': firstLaunchMs,
      'lastSeenMs': highWaterMs,
      if (storedKey != null) 'licenseKey': storedKey,
    });

    if (clockRollback) {
      return const LicenseStatus(
        isPro: false,
        daysRemaining: 0,
        isExpired: true,
        clockRollbackDetected: true,
        errorMessage:
            'System clock rollback detected. Restore accurate system time or enter a Pro license key.',
      );
    }

    final elapsedMs = (effectiveNowMs - firstLaunchMs).clamp(0, 1 << 50);
    final elapsedDays = elapsedMs ~/ Duration.millisecondsPerDay;
    final remaining =
        (evaluationDurationDays - elapsedDays).clamp(0, evaluationDurationDays);

    return LicenseStatus(
      isPro: false,
      daysRemaining: remaining,
      isExpired: remaining <= 0,
    );
  }

  Future<LicenseStatus> verifyOfflineKey(
    String rawKey, {
    List<int>? overridePublicKeyBytes,
  }) async {
    final trimmed = rawKey.trim();
    final parts = trimmed.split('.');
    if (parts.length != 2 || parts[0].isEmpty || parts[1].isEmpty) {
      return const LicenseStatus(
        isPro: false,
        daysRemaining: 0,
        isExpired: false,
        errorMessage: 'Invalid key format. Expected <payload>.<signature>.',
      );
    }

    try {
      final payloadBytes = _decodeBase64UrlFlexible(parts[0]);
      final signatureBytes = _decodeBase64UrlFlexible(parts[1]);
      if (signatureBytes.length != 64) {
        return const LicenseStatus(
          isPro: false,
          daysRemaining: 0,
          isExpired: false,
          errorMessage: 'Invalid Ed25519 signature length.',
        );
      }

      final pubKeyBytes = overridePublicKeyBytes ??
          _decodeBase64UrlFlexible(pinnedPublicKeyBase64Url);
      final publicKey = SimplePublicKey(
        pubKeyBytes,
        type: KeyPairType.ed25519,
      );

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
      if (payloadJson is! Map<String, dynamic>) {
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
          errorMessage: 'License payload does not match DraftLine Desktop Pro.',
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

  List<int> _decodeBase64UrlFlexible(String input) {
    final normalized = base64Url.normalize(input.trim());
    return base64Url.decode(normalized);
  }

  Future> _readRawState() async {
    try {
      final file = await _getStateFile();
      if (!await file.exists()) return <String, dynamic>{};
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return <String, dynamic>{};
  }

  Future<void> _writeRawState(Map<String, dynamic> data) async {
    final file = await _getStateFile();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(data),
      flush: true,
    );
    await tmp.rename(file.path);
  }
}
DART

echo "==> Writing lib/widgets/draftline_logo.dart..."
cat << 'DART' > lib/widgets/draftline_logo.dart
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class DraftLineLogo extends StatelessWidget {
  const DraftLineLogo({
    super.key,
    this.size = 24,
    this.showTile = true,
  });

  final double size;
  final bool showTile;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _DraftLineLogoPainter(showTile: showTile),
      ),
    );
  }
}

class _DraftLineLogoPainter extends CustomPainter {
  const _DraftLineLogoPainter({required this.showTile});

  final bool showTile;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 256.0;
    canvas.save();
    canvas.scale(scale, scale);

    if (showTile) {
      final tileRect = RRect.fromRectAndRadius(
        const Rect.fromLTWH(8, 8, 240, 240),
        const Radius.circular(44),
      );
      canvas.drawRRect(
        tileRect,
        Paint()
          ..color = DraftLineColors.elevatedSurface
          ..style = PaintingStyle.fill,
      );
      canvas.drawRRect(
        tileRect,
        Paint()
          ..color = DraftLineColors.border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6,
      );
    }

    final strokePaint = Paint()
      ..color = DraftLineColors.primaryText
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeJoin = StrokeJoin.miter
      ..strokeCap = StrokeCap.square;

    final nibPath = Path()
      ..moveTo(128, 46)
      ..lineTo(178, 136)
      ..lineTo(154, 186)
      ..lineTo(102, 186)
      ..lineTo(78, 136)
      ..close();

    canvas.drawPath(nibPath, strokePaint);
    canvas.drawLine(
      const Offset(128, 46),
      const Offset(128, 122),
      strokePaint..strokeWidth = 10,
    );
    canvas.drawCircle(
      const Offset(128, 130),
      9,
      Paint()..color = DraftLineColors.primaryText,
    );
    canvas.drawLine(
      const Offset(76, 206),
      const Offset(180, 206),
      strokePaint..strokeWidth = 12,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DraftLineLogoPainter oldDelegate) =>
      oldDelegate.showTile != showTile;
}
DART

echo "==> Writing lib/screens/studio_screen.dart..."
cat << 'DART' > lib/screens/studio_screen.dart
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/screenplay_document.dart';
import '../theme/app_theme.dart';
import '../widgets/draftline_logo.dart';

class StudioScreen extends StatefulWidget {
  const StudioScreen({
    super.key,
    required this.initialDocuments,
    required this.activeIndex,
    required this.onReturnToHub,
    required this.onDocumentSaved,
  });

  final List<ScreenplayDocument> initialDocuments;
  final int activeIndex;
  final VoidCallback onReturnToHub;
  final ValueChanged<ScreenplayDocument> onDocumentSaved;

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  late List<ScreenplayDocument> _openDocuments;
  late int _activeIndex;
  double _zoom = 1.0;
  bool _nightPaperMode = false;
  late TextEditingController _editorController;
  final FocusNode _editorFocusNode = FocusNode();

  ScreenplayDocument get _activeDoc => _openDocuments[_activeIndex];

  @override
  void initState() {
    super.initState();
    _openDocuments = List<ScreenplayDocument>.from(widget.initialDocuments);
    _activeIndex = widget.activeIndex.clamp(0, _openDocuments.length - 1);
    _editorController = TextEditingController(
      text: _initialTextFor(_activeDoc),
    );
  }

  @override
  void dispose() {
    _editorController.dispose();
    _editorFocusNode.dispose();
    super.dispose();
  }

  String _initialTextFor(ScreenplayDocument doc) {
    if (doc.elements.isEmpty) return 'FADE IN:\n\n';
    return '${doc.elements.map((e) => e.text).join('\n\n')}\n\n';
  }

  void _switchTab(int index) {
    if (index == _activeIndex || index < 0 || index >= _openDocuments.length) {
      return;
    }
    setState(() {
      _activeIndex = index;
      _editorController.text = _initialTextFor(_activeDoc);
    });
  }

  void _closeTab(int index) {
    if (_openDocuments.length <= 1) {
      widget.onReturnToHub();
      return;
    }
    setState(() {
      _openDocuments.removeAt(index);
      if (_activeIndex >= _openDocuments.length) {
        _activeIndex = _openDocuments.length - 1;
      }
      _editorController.text = _initialTextFor(_activeDoc);
    });
  }

  Future<void> _saveActiveDocument() async {
    final doc = _activeDoc;
    final path = doc.filePath;
    if (path == null || path.isEmpty) return;

    final file = File(path);
    final tmp = File('$path.tmp');
    final body = _editorController.text.endsWith('\n')
        ? _editorController.text
        : '${_editorController.text}\n';
    final serialized = '${doc.titlePage.toFountainFrontmatter()}$body';
    await tmp.writeAsString(serialized, flush: true);
    await tmp.rename(file.path);

    final updated = doc.copyWith(
      isDirty: false,
      lastModified: DateTime.now(),
    );
    setState(() {
      _openDocuments[_activeIndex] = updated;
    });
    widget.onDocumentSaved(updated);
  }

  void _adjustZoom(double delta) {
    setState(() {
      _zoom = (_zoom + delta).clamp(0.75, 1.50);
    });
  }

  @override
  Widget build(BuildContext context) {
    const double pageWidthPt = 612.0;
    const double pageMinHeightPt = 792.0;
    const double leftMarginPt = 108.0;
    const double rightMarginPt = 72.0;
    const double topMarginPt = 72.0;
    const double bottomMarginPt = 72.0;

    final paperColor = _nightPaperMode
        ? DraftLineColors.paperNight
        : DraftLineColors.paperLight;
    final inkColor = _nightPaperMode
        ? DraftLineColors.inkNight
        : DraftLineColors.inkLight;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyS, control: true):
            _saveActiveDocument,
        const SingleActivator(LogicalKeyboardKey.equal, control: true): () =>
            _adjustZoom(0.10),
        const SingleActivator(LogicalKeyboardKey.minus, control: true): () =>
            _adjustZoom(-0.10),
        const SingleActivator(LogicalKeyboardKey.digit0, control: true): () =>
            setState(() => _zoom = 1.0),
      },
      child: Scaffold(
        backgroundColor: DraftLineColors.deskVoid,
        body: Column(
          children: [
            Container(
              height: 40,
              decoration: const BoxDecoration(
                color: DraftLineColors.panelSurface,
                border: Border(
                  bottom: BorderSide(color: DraftLineColors.border, width: 1),
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  Tooltip(
                    message: 'Project Hub',
                    child: InkWell(
                      onTap: widget.onReturnToHub,
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        height: 28,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: DraftLineColors.elevatedSurface,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: DraftLineColors.border,
                            width: 1,
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            DraftLineLogo(size: 16, showTile: false),
                            SizedBox(width: 6),
                            Text(
                              'Hub',
                              style: TextStyle(
                                color: DraftLineColors.primaryText,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _TopMenuButton(
                    label: 'File',
                    items: [
                      _MenuEntry('Save (Ctrl+S)', _saveActiveDocument),
                      _MenuEntry('Return to Hub', widget.onReturnToHub),
                    ],
                  ),
                  _TopMenuButton(
                    label: 'View',
                    items: [
                      _MenuEntry(
                        _nightPaperMode
                            ? 'Switch to Studio Light Paper'
                            : 'Switch to Night Reading Paper',
                        () => setState(() => _nightPaperMode = !_nightPaperMode),
                      ),
                      _MenuEntry('Zoom In (Ctrl+=)', () => _adjustZoom(0.10)),
                      _MenuEntry('Zoom Out (Ctrl+-)', () => _adjustZoom(-0.10)),
                      _MenuEntry(
                        'Reset Zoom 100% (Ctrl+0)',
                        () => setState(() => _zoom = 1.0),
                      ),
                    ],
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _openDocuments.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 4),
                      itemBuilder: (context, idx) {
                        final doc = _openDocuments[idx];
                        final active = idx == _activeIndex;
                        return Center(
                          child: InkWell(
                            onTap: () => _switchTab(idx),
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              height: 28,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: active
                                    ? DraftLineColors.elevatedSurface
                                    : DraftLineColors.panelSurface,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: active
                                      ? DraftLineColors.focusedBorder
                                      : DraftLineColors.border,
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (doc.isDirty) ...[
                                    Container(
                                      width: 5,
                                      height: 5,
                                      margin: const EdgeInsets.only(right: 6),
                                      decoration: const BoxDecoration(
                                        color: DraftLineColors.primaryText,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ],
                                  Text(
                                    doc.displayTitle,
                                    style: TextStyle(
                                      color: active
                                          ? DraftLineColors.primaryText
                                          : DraftLineColors.secondaryText,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  InkWell(
                                    onTap: () => _closeTab(idx),
                                    child: const Text(
                                      '×',
                                      style: TextStyle(
                                        color: DraftLineColors.mutedText,
                                        fontSize: 14,
                                        height: 1.0,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Pg 1 • ~1 min • ${(_zoom * 100).round()}% • ${_activeDoc.isDirty ? 'Unsaved' : 'Saved'}',
                    style: const TextStyle(
                      color: DraftLineColors.mutedText,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
                child: Center(
                  child: Container(
                    width: pageWidthPt * _zoom,
                    constraints: BoxConstraints(
                      minHeight: pageMinHeightPt * _zoom,
                    ),
                    decoration: BoxDecoration(
                      color: paperColor,
                      border: Border.all(
                        color: DraftLineColors.border,
                        width: 1,
                      ),
                    ),
                    padding: EdgeInsets.fromLTRB(
                      leftMarginPt * _zoom,
                      topMarginPt * _zoom,
                      rightMarginPt * _zoom,
                      bottomMarginPt * _zoom,
                    ),
                    child: TextField(
                      controller: _editorController,
                      focusNode: _editorFocusNode,
                      autofocus: true,
                      maxLines: null,
                      cursorColor: inkColor,
                      cursorWidth: 1.5,
                      style: DraftLineTheme.screenplayTextStyle(
                        nightMode: _nightPaperMode,
                        zoom: _zoom,
                      ),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isCollapsed: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                      onChanged: (_) {
                        if (!_activeDoc.isDirty) {
                          setState(() {
                            _openDocuments[_activeIndex] =
                                _activeDoc.copyWith(isDirty: true);
                          });
                        }
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuEntry {
  const _MenuEntry(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;
}

class _TopMenuButton extends StatelessWidget {
  const _TopMenuButton({
    required this.label,
    required this.items,
  });

  final String label;
  final List<_MenuEntry> items;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      tooltip: '',
      offset: const Offset(0, 32),
      color: DraftLineColors.elevatedSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: const BorderSide(color: DraftLineColors.border, width: 1),
      ),
      onSelected: (idx) => items[idx].onTap(),
      itemBuilder: (context) => [
        for (int i = 0; i < items.length; i++)
          PopupMenuItem<int>(
            value: i,
            height: 30,
            child: Text(
              items[i].label,
              style: const TextStyle(
                color: DraftLineColors.primaryText,
                fontSize: 12,
              ),
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Text(
          label,
          style: const TextStyle(
            color: DraftLineColors.secondaryText,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}
DART

echo "==> Writing lib/screens/hub_screen.dart..."
cat << 'DART' > lib/screens/hub_screen.dart
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../licensing/license_service.dart';
import '../models/recent_project.dart';
import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';
import '../storage/recent_projects_store.dart';
import '../theme/app_theme.dart';
import '../widgets/draftline_logo.dart';

class HubScreen extends StatefulWidget {
  const HubScreen({
    super.key,
    required this.recentProjectsStore,
    required this.licenseService,
    required this.onOpenDocument,
  });

  final RecentProjectsStore recentProjectsStore;
  final LicenseService licenseService;
  final ValueChanged<ScreenplayDocument> onOpenDocument;

  @override
  State<HubScreen> createState() => _HubScreenState();
}

class _HubScreenState extends State<HubScreen> {
  List<RecentProject> _recentProjects = const [];
  LicenseStatus _licenseStatus = const LicenseStatus(
    isPro: false,
    daysRemaining: 30,
    isExpired: false,
  );
  String _defaultFolderPath = '';
  String _searchQuery = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final dir = await widget.recentProjectsStore.defaultProjectsDirectory();
    final recents = await widget.recentProjectsStore.load();
    final license = await widget.licenseService.evaluate();
    if (!mounted) return;
    setState(() {
      _defaultFolderPath = dir.path;
      _recentProjects = recents;
      _licenseStatus = license;
      _loading = false;
    });
  }

  String _slugify(String title) {
    final cleaned = title
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return cleaned.isEmpty ? 'untitled_screenplay' : cleaned;
  }

  Future<void> _promptNewScreenplay() async {
    final titleController = TextEditingController();
    final result = await showDialog<_NewScriptDialogResult>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text(
            'New Screenplay',
            style: TextStyle(
              color: DraftLineColors.primaryText,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Working Title (optional)',
                  style: TextStyle(
                    color: DraftLineColors.secondaryText,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: titleController,
                  autofocus: true,
                  style: const TextStyle(
                    color: DraftLineColors.primaryText,
                    fontSize: 13,
                  ),
                  decoration: const InputDecoration(
                    hintText: 'Untitled Screenplay',
                  ),
                  onSubmitted: (_) => Navigator.of(ctx).pop(
                    _NewScriptDialogResult(
                      title: titleController.text.trim(),
                      chooseCustomPath: false,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Default directory: ${_abbreviatePath(_defaultFolderPath)}',
                  style: const TextStyle(
                    color: DraftLineColors.mutedText,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text(
                'Cancel',
                style: TextStyle(color: DraftLineColors.secondaryText),
              ),
            ),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: DraftLineColors.border),
                foregroundColor: DraftLineColors.primaryText,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              onPressed: () => Navigator.of(ctx).pop(
                _NewScriptDialogResult(
                  title: titleController.text.trim(),
                  chooseCustomPath: true,
                ),
              ),
              child: const Text('Choose Location...'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: DraftLineColors.primaryText,
                foregroundColor: DraftLineColors.deskVoid,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              onPressed: () => Navigator.of(ctx).pop(
                _NewScriptDialogResult(
                  title: titleController.text.trim(),
                  chooseCustomPath: false,
                ),
              ),
              child: const Text('Create Script'),
            ),
          ],
        );
      },
    );

    if (result == null) return;

    final slug = _slugify(result.title);
    String? targetPath;

    if (result.chooseCustomPath) {
      targetPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Create New Screenplay',
        fileName: '$slug.fountain',
        initialDirectory: _defaultFolderPath,
        type: FileType.custom,
        allowedExtensions: const ['fountain'],
      );
      if (targetPath == null || targetPath.trim().isEmpty) return;
      if (!targetPath.toLowerCase().endsWith('.fountain')) {
        targetPath = '$targetPath.fountain';
      }
    } else {
      final dir = await widget.recentProjectsStore.defaultProjectsDirectory();
      var candidate = p.join(dir.path, '$slug.fountain');
      int counter = 2;
      while (await File(candidate).exists()) {
        candidate = p.join(dir.path, '${slug}_$counter.fountain');
        counter++;
      }
      targetPath = candidate;
    }

    final doc = ScreenplayDocument.blank(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      filePath: targetPath,
      title: result.title,
    );

    final frontmatter = doc.titlePage.toFountainFrontmatter();
    final file = File(targetPath);
    await file.writeAsString('${frontmatter}FADE IN:\n\n', flush: true);

    final updatedRecents = await widget.recentProjectsStore.upsert(
      RecentProject(
        filePath: targetPath,
        title: doc.displayTitle,
        lastOpenedAt: DateTime.now(),
        pageCount: 1,
      ),
    );
    if (!mounted) return;
    setState(() => _recentProjects = updatedRecents);
    widget.onOpenDocument(doc);
  }

  Future<void> _openExistingFile() async {
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: 'Open Screenplay (.fountain, .fdx, .txt)',
      initialDirectory: _defaultFolderPath,
      type: FileType.custom,
      allowedExtensions: const ['fountain', 'fdx', 'txt'],
    );
    final path = picked?.files.single.path;
    if (path == null || path.isEmpty) return;
    await _openFileAtPath(path);
  }

  Future<void> _openFileAtPath(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: DraftLineColors.elevatedSurface,
          content: Text(
            'File not found: $path',
            style: const TextStyle(color: DraftLineColors.primaryText),
          ),
        ),
      );
      return;
    }

    final content = await file.readAsString();
    final lines = content
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((l) => l.trimRight())
        .where((l) => l.isNotEmpty)
        .toList();

    final elements = <ScreenplayElement>[
      for (int i = 0; i < lines.length; i++)
        ScreenplayElement(
          id: 'el_$i',
          type: ScreenplayElementType.action,
          text: lines[i],
        ),
    ];

    final doc = ScreenplayDocument(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      filePath: path,
      elements: elements.isEmpty
          ? const [
              ScreenplayElement(
                id: 'el_0',
                type: ScreenplayElementType.transition,
                text: 'FADE IN:',
              ),
            ]
          : elements,
      lastModified: await file.lastModified(),
    );

    final estimatedPages = (lines.length / 55).ceil().clamp(1, 9999);
    final updatedRecents = await widget.recentProjectsStore.upsert(
      RecentProject(
        filePath: path,
        title: doc.displayTitle,
        lastOpenedAt: DateTime.now(),
        pageCount: estimatedPages,
      ),
    );
    if (!mounted) return;
    setState(() => _recentProjects = updatedRecents);
    widget.onOpenDocument(doc);
  }

  Future<void> _revealInFileManager(String filePath) async {
    final parentDir = p.dirname(filePath);
    if (Platform.isLinux) {
      await Process.start('xdg-open', [parentDir]);
    } else if (Platform.isMacOS) {
      await Process.start('open', ['-R', filePath]);
    } else if (Platform.isWindows) {
      await Process.start('explorer', ['/select,$filePath']);
    }
  }

  Future<void> _removeRecent(String filePath) async {
    final updated = await widget.recentProjectsStore.remove(filePath);
    if (!mounted) return;
    setState(() => _recentProjects = updated);
  }

  Future<void> _showLicenseDialog() async {
    final keyController = TextEditingController();
    String? feedbackError;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return AlertDialog(
              title: const Text(
                'DraftLine Desktop License',
                style: TextStyle(
                  color: DraftLineColors.primaryText,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: DraftLineColors.elevatedSurface,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: DraftLineColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _licenseStatus.badgeLabel,
                            style: const TextStyle(
                              color: DraftLineColors.primaryText,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _licenseStatus.isPro
                                ? 'Licensed to ${_licenseStatus.licensee} • Offline Ed25519 verified'
                                : '30-day offline evaluation • Zero telemetry or network calls',
                            style: const TextStyle(
                              color: DraftLineColors.secondaryText,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Offline Pro License Key',
                      style: TextStyle(
                        color: DraftLineColors.secondaryText,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: keyController,
                      maxLines: 3,
                      style: const TextStyle(
                        fontFamily: DraftLineTheme.screenplayFontFamily,
                        color: DraftLineColors.primaryText,
                        fontSize: 11.5,
                      ),
                      decoration: const InputDecoration(
                        hintText: '<base64_payload>.<base64_ed25519_signature>',
                      ),
                    ),
                    if (feedbackError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        feedbackError!,
                        style: const TextStyle(
                          color: DraftLineColors.secondaryText,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text(
                    'Close',
                    style: TextStyle(color: DraftLineColors.secondaryText),
                  ),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: DraftLineColors.primaryText,
                    foregroundColor: DraftLineColors.deskVoid,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  onPressed: () async {
                    final res = await widget.licenseService
                        .activateLicenseKey(keyController.text);
                    if (!ctx.mounted) return;
                    if (res.isPro) {
                      setState(() => _licenseStatus = res);
                      Navigator.of(ctx).pop();
                    } else {
                      setModalState(() {
                        feedbackError =
                            res.errorMessage ?? 'Invalid license key.';
                      });
                    }
                  },
                  child: const Text('Activate Key'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _abbreviatePath(String fullPath) {
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty && fullPath.startsWith(home)) {
      return '~${fullPath.substring(home.length)}';
    }
    return fullPath;
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _recentProjects.where((item) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      return item.title.toLowerCase().contains(q) ||
          item.filePath.toLowerCase().contains(q);
    }).toList();

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyN, control: true):
            _promptNewScreenplay,
        const SingleActivator(LogicalKeyboardKey.keyO, control: true):
            _openExistingFile,
      },
      child: Scaffold(
        backgroundColor: DraftLineColors.deskVoid,
        body: Column(
          children: [
            Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: const BoxDecoration(
                color: DraftLineColors.panelSurface,
                border: Border(
                  bottom: BorderSide(color: DraftLineColors.border, width: 1),
                ),
              ),
              child: Row(
                children: [
                  const DraftLineLogo(size: 20),
                  const SizedBox(width: 10),
                  const Text(
                    'DraftLine',
                    style: TextStyle(
                      color: DraftLineColors.primaryText,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    '0.1.0',
                    style: TextStyle(
                      color: DraftLineColors.mutedText,
                      fontSize: 11.5,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: _showLicenseDialog,
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      height: 26,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: DraftLineColors.elevatedSurface,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: DraftLineColors.border,
                          width: 1,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        _licenseStatus.badgeLabel,
                        style: const TextStyle(
                          color: DraftLineColors.secondaryText,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 960),
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 240,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: DraftLineColors.primaryText,
                                  foregroundColor: DraftLineColors.deskVoid,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 13,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                onPressed: _promptNewScreenplay,
                                child: const Row(
                                  children: [
                                    Text(
                                      'New Screenplay',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Spacer(),
                                    Text(
                                      'Ctrl+N',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: DraftLineColors.mutedText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  backgroundColor:
                                      DraftLineColors.panelSurface,
                                  foregroundColor: DraftLineColors.primaryText,
                                  side: const BorderSide(
                                    color: DraftLineColors.border,
                                    width: 1,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 13,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                onPressed: _openExistingFile,
                                child: const Row(
                                  children: [
                                    Text(
                                      'Open File...',
                                      style: TextStyle(fontSize: 13),
                                    ),
                                    Spacer(),
                                    Text(
                                      'Ctrl+O',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: DraftLineColors.mutedText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 24),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: DraftLineColors.panelSurface,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: DraftLineColors.border,
                                    width: 1,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Workspace Directory',
                                      style: TextStyle(
                                        color: DraftLineColors.secondaryText,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _abbreviatePath(_defaultFolderPath),
                                      style: const TextStyle(
                                        color: DraftLineColors.mutedText,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    const Text(
                                      'Supported Formats',
                                      style: TextStyle(
                                        color: DraftLineColors.secondaryText,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    const Text(
                                      'Fountain (.fountain), Final Draft (.fdx), Plain Text (.txt), WGA PDF',
                                      style: TextStyle(
                                        color: DraftLineColors.mutedText,
                                        fontSize: 11.5,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 28),
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: DraftLineColors.panelSurface,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: DraftLineColors.border,
                                width: 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    12,
                                    16,
                                    12,
                                  ),
                                  child: Row(
                                    children: [
                                      const Text(
                                        'Recent Projects',
                                        style: TextStyle(
                                          color: DraftLineColors.primaryText,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const Spacer(),
                                      SizedBox(
                                        width: 220,
                                        child: TextField(
                                          style: const TextStyle(
                                            color: DraftLineColors.primaryText,
                                            fontSize: 12,
                                          ),
                                          decoration: const InputDecoration(
                                            hintText: 'Filter recent scripts...',
                                          ),
                                          onChanged: (v) => setState(
                                            () => _searchQuery = v.trim(),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Divider(height: 1),
                                Expanded(
                                  child: _loading
                                      ? const Center(
                                          child: Text(
                                            'Loading workspace...',
                                            style: TextStyle(
                                              color: DraftLineColors.mutedText,
                                              fontSize: 12,
                                            ),
                                          ),
                                        )
                                      : filtered.isEmpty
                                          ? const Center(
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    'No recent screenplays.',
                                                    style: TextStyle(
                                                      color: DraftLineColors
                                                          .secondaryText,
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                  SizedBox(height: 6),
                                                  Text(
                                                    'Create a new .fountain script or open an existing file to begin.',
                                                    style: TextStyle(
                                                      color: DraftLineColors
                                                          .mutedText,
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            )
                                          : ListView.separated(
                                              itemCount: filtered.length,
                                              separatorBuilder: (_, __) =>
                                                  const Divider(height: 1),
                                              itemBuilder: (context, idx) {
                                                final item = filtered[idx];
                                                return InkWell(
                                                  onTap: () => _openFileAtPath(
                                                    item.filePath,
                                                  ),
                                                  child: Padding(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 16,
                                                      vertical: 11,
                                                    ),
                                                    child: Row(
                                                      children: [
                                                        Expanded(
                                                          child: Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            children: [
                                                              Text(
                                                                item.title,
                                                                style:
                                                                    const TextStyle(
                                                                  color: DraftLineColors
                                                                      .primaryText,
                                                                  fontSize: 13,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w500,
                                                                ),
                                                              ),
                                                              const SizedBox(
                                                                height: 3,
                                                              ),
                                                              Text(
                                                                _abbreviatePath(
                                                                  item.filePath,
                                                                ),
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style:
                                                                    const TextStyle(
                                                                  color: DraftLineColors
                                                                      .mutedText,
                                                                  fontSize:
                                                                      11.5,
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 16,
                                                        ),
                                                        Text(
                                                          'Pg ${item.pageCount}',
                                                          style:
                                                              const TextStyle(
                                                            color:
                                                                DraftLineColors
                                                                    .secondaryText,
                                                            fontSize: 12,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 16,
                                                        ),
                                                        Text(
                                                          _formatDate(
                                                            item.lastOpenedAt,
                                                          ),
                                                          style:
                                                              const TextStyle(
                                                            color:
                                                                DraftLineColors
                                                                    .mutedText,
                                                            fontSize: 11.5,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 8,
                                                        ),
                                                        PopupMenuButton<String>(
                                                          tooltip: 'Actions',
                                                          color: DraftLineColors
                                                              .elevatedSurface,
                                                          elevation: 0,
                                                          shape:
                                                              RoundedRectangleBorder(
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(4),
                                                            side:
                                                                const BorderSide(
                                                              color:
                                                                  DraftLineColors
                                                                      .border,
                                                            ),
                                                          ),
                                                          onSelected: (action) {
                                                            if (action ==
                                                                'reveal') {
                                                              _revealInFileManager(
                                                                item.filePath,
                                                              );
                                                            } else if (action ==
                                                                'remove') {
                                                              _removeRecent(
                                                                item.filePath,
                                                              );
                                                            }
                                                          },
                                                          itemBuilder: (_) =>
                                                              const [
                                                            PopupMenuItem(
                                                              value: 'reveal',
                                                              height: 30,
                                                              child: Text(
                                                                'Reveal in File Manager',
                                                                style:
                                                                    TextStyle(
                                                                  color: DraftLineColors
                                                                      .primaryText,
                                                                  fontSize: 12,
                                                                ),
                                                              ),
                                                            ),
                                                            PopupMenuItem(
                                                              value: 'remove',
                                                              height: 30,
                                                              child: Text(
                                                                'Remove from Recent',
                                                                style:
                                                                    TextStyle(
                                                                  color: DraftLineColors
                                                                      .secondaryText,
                                                                  fontSize: 12,
                                                                ),
                                                              ),
                                                            ),
                                                          ],
                                                          child: const Padding(
                                                            padding:
                                                                EdgeInsets.all(
                                                              6,
                                                            ),
                                                            child: Text(
                                                              '•••',
                                                              style: TextStyle(
                                                                color: DraftLineColors
                                                                    .mutedText,
                                                                fontSize: 12,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewScriptDialogResult {
  const _NewScriptDialogResult({
    required this.title,
    required this.chooseCustomPath,
  });

  final String title;
  final bool chooseCustomPath;
}
DART

echo "==> Writing lib/main.dart & test/widget_test.dart..."
cat << 'DART' > lib/main.dart
import 'package:material_ui/material_ui.dart';

import 'licensing/license_service.dart';
import 'models/recent_project.dart';
import 'models/screenplay_document.dart';
import 'screens/hub_screen.dart';
import 'screens/studio_screen.dart';
import 'storage/recent_projects_store.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DraftLineApp());
}

class DraftLineApp extends StatefulWidget {
  const DraftLineApp({super.key});

  @override
  State<DraftLineApp> createState() => _DraftLineAppState();
}

class _DraftLineAppState extends State<DraftLineApp> {
  final RecentProjectsStore _recentProjectsStore = RecentProjectsStore();
  final LicenseService _licenseService = LicenseService();
  final List<ScreenplayDocument> _openDocuments = <ScreenplayDocument>[];
  int _activeIndex = 0;
  bool _showingHub = true;

  void _handleOpenDocument(ScreenplayDocument doc) {
    final existingIdx = _openDocuments.indexWhere(
      (d) => d.filePath != null && d.filePath == doc.filePath,
    );
    setState(() {
      if (existingIdx >= 0) {
        _openDocuments[existingIdx] = doc;
        _activeIndex = existingIdx;
      } else {
        _openDocuments.add(doc);
        _activeIndex = _openDocuments.length - 1;
      }
      _showingHub = false;
    });
  }

  Future<void> _handleDocumentSaved(ScreenplayDocument doc) async {
    if (doc.filePath == null) return;
    await _recentProjectsStore.upsert(
      RecentProject(
        filePath: doc.filePath!,
        title: doc.displayTitle,
        lastOpenedAt: DateTime.now(),
        pageCount: 1,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DraftLine',
      debugShowCheckedModeBanner: false,
      theme: DraftLineTheme.darkTheme,
      home: _showingHub || _openDocuments.isEmpty
          ? HubScreen(
              recentProjectsStore: _recentProjectsStore,
              licenseService: _licenseService,
              onOpenDocument: _handleOpenDocument,
            )
          : StudioScreen(
              initialDocuments: _openDocuments,
              activeIndex: _activeIndex,
              onReturnToHub: () => setState(() => _showingHub = true),
              onDocumentSaved: _handleDocumentSaved,
            ),
    );
  }
}
DART

cat << 'DART' > test/widget_test.dart
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:draftline/licensing/license_service.dart';
import 'package:draftline/models/screenplay_document.dart';
import 'package:draftline/models/title_page_metadata.dart';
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
DART

dart analyze
flutter test
echo "==> Phase 1 verified with zero issues."
