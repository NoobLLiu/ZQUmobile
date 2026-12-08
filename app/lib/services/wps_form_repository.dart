/// WPS 表单快报的本地存储（SharedPreferences，按表单 id 分别保存）。
///
/// 存三样东西：桥接脚本（内置 asset）、每张表的预填内容、每张表的任务状态与日志。
/// 预填答案只留在本机，不上传。
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/wps_form.dart';

/// WPS 表单快报仓库。
class WpsFormRepository {
  WpsFormRepository._();

  /// 页面内桥接脚本。
  static const String bridgeAsset = 'assets/js/wps_form_bridge.js';

  static const String _prefillPrefix = 'zsy_wps_prefill:';
  static const String _taskPrefix = 'zsy_wps_task:';
  static const String _logPrefix = 'zsy_wps_logs:';

  /// 日志条数上限（与原脚本一致）。
  static const int maxLogs = 240;

  static String? _bridgeCache;

  /// 读取内置桥接脚本。
  static Future<String> loadBridge() async =>
      _bridgeCache ??= await rootBundle.loadString(bridgeAsset);

  // ---------------------------------------------------------------- 预填

  static Future<WpsPrefill> loadPrefill(String formId) async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString('$_prefillPrefix$formId');
    if (raw == null || raw.isEmpty) return const WpsPrefill();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const WpsPrefill();
      return WpsPrefill.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return const WpsPrefill();
    }
  }

  static Future<void> savePrefill(String formId, WpsPrefill prefill) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      '$_prefillPrefix$formId',
      jsonEncode(prefill.toJson()),
    );
  }

  // ---------------------------------------------------------------- 任务状态

  static Future<WpsTaskState> loadTask(String formId) async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString('$_taskPrefix$formId');
    if (raw == null || raw.isEmpty) return const WpsTaskState();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const WpsTaskState();
      return WpsTaskState.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return const WpsTaskState();
    }
  }

  static Future<void> saveTask(String formId, WpsTaskState state) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString('$_taskPrefix$formId', jsonEncode(state.toJson()));
  }

  // ---------------------------------------------------------------- 日志

  static Future<List<WpsLogEntry>> loadLogs(String formId) async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString('$_logPrefix$formId');
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (item is Map) WpsLogEntry.fromJson(Map<String, dynamic>.from(item)),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> saveLogs(String formId, List<WpsLogEntry> logs) async {
    final sp = await SharedPreferences.getInstance();
    final trimmed = logs.length > maxLogs
        ? logs.sublist(logs.length - maxLogs)
        : logs;
    await sp.setString(
      '$_logPrefix$formId',
      jsonEncode([for (final e in trimmed) e.toJson()]),
    );
  }

  // ---------------------------------------------------------------- 清理

  /// 只清任务状态与日志，保留预填（对应原脚本的「核对后重置提交状态」）。
  static Future<void> resetTask(String formId) async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove('$_taskPrefix$formId');
    await sp.remove('$_logPrefix$formId');
  }

  /// 清空该表的预填、任务状态与日志（不会撤销已经提交的报名）。
  static Future<void> clearAll(String formId) async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove('$_prefillPrefix$formId');
    await sp.remove('$_taskPrefix$formId');
    await sp.remove('$_logPrefix$formId');
  }
}
