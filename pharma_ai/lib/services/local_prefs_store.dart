import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Tiny zero-dependency JSON preferences store backed by `path_provider`
/// (persists language, theme mode, and first-launch onboarding flag across restarts).
class LocalPrefsStore {
  const LocalPrefsStore._();

  static const String _fileName = 'pharma_ai_prefs.json';

  static Future<File?> _file() async {
    if (kIsWeb) return null;
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/$_fileName');
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>> readAll() async {
    try {
      final f = await _file();
      if (f == null || !await f.exists()) return const {};
      final raw = await f.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      return const {};
    } catch (_) {
      return const {};
    }
  }

  static Future<void> writeAll(Map<String, dynamic> data) async {
    try {
      final f = await _file();
      if (f == null) return;
      await f.writeAsString(jsonEncode(data), flush: true);
    } catch (_) {
      // Non-fatal; in-memory state still works.
    }
  }
}
