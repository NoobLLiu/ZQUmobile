/// WPS 表单快报的纯函数：北京时间换算、定时步进、日志脱敏摘要。
///
/// 全部无副作用，方便单测；页面内的网络请求由桥接脚本完成。
library;

import '../models/wps_form.dart';

/// 北京时间相对 UTC 的偏移（毫秒）。
const int kBeijingOffsetMs = 8 * 3600 * 1000;

/// 把「北京时间墙上时间」文本解析成毫秒时间戳。
///
/// 接受 `yyyy-MM-ddTHH:mm[:ss[.SSS]]`（与原脚本的 datetime-local 一致）。
/// 解析失败返回 null。
int? parseBeijing(String text) {
  final m = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2}))?$',
  ).firstMatch(text.trim());
  if (m == null) return null;
  final year = int.parse(m.group(1)!);
  final month = int.parse(m.group(2)!);
  final day = int.parse(m.group(3)!);
  final hour = int.parse(m.group(4)!);
  final minute = int.parse(m.group(5)!);
  final second = int.parse(m.group(6) ?? '0');
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  if (hour > 23 || minute > 59 || second > 59) return null;
  // 先按 UTC 构造，再减去 8 小时偏移，得到「北京时间对应的瞬时」。
  final asUtc = DateTime.utc(year, month, day, hour, minute, second);
  return asUtc.millisecondsSinceEpoch - kBeijingOffsetMs;
}

/// 把毫秒时间戳格式化成北京时间 `yyyy-MM-ddTHH:mm:ss`（可直接喂回 [parseBeijing]）。
String formatBeijingInput(int ms) {
  if (ms <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms + kBeijingOffsetMs, isUtc: true);
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}T'
      '${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}:'
      '${d.second.toString().padLeft(2, '0')}';
}

/// 把毫秒时间戳格式化成北京时间 `yyyy-MM-dd HH:mm:ss +08:00`（日志用）。
String formatBeijingFull(int ms) {
  if (ms <= 0) return '未提供';
  return '${formatBeijingInput(ms).replaceFirst('T', ' ')} +08:00';
}

/// 把毫秒时间戳格式化成北京时间 `HH:mm:ss.SSS`（日志时间列）。
String formatBeijingClock(int ms) {
  if (ms <= 0) return '—';
  final d = DateTime.fromMillisecondsSinceEpoch(ms + kBeijingOffsetMs, isUtc: true);
  return '${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}:'
      '${d.second.toString().padLeft(2, '0')}.'
      '${d.millisecond.toString().padLeft(3, '0')}';
}

/// 倒计时文本：`[N天 ]HH:mm:ss`。
String _pad2(int v) => v.toString().padLeft(2, '0');

String formatCountdown(int remainingMs) {
  final seconds = remainingMs <= 0 ? 0 : (remainingMs / 1000).ceil();
  final days = seconds ~/ 86400;
  return '${days > 0 ? '$days天 ' : ''}'
      '${_pad2((seconds ~/ 3600) % 24)}:'
      '${_pad2((seconds ~/ 60) % 60)}:'
      '${_pad2(seconds % 60)}';
}

/// 下一次定时器等待多久（毫秒）。
///
/// 逐步逼近目标时间：远时粗、近时细，最后 100ms 内按剩余时间精确对齐，
/// 不忙等、不靠界面刷新轮询发请求（与原脚本 nextDelay 一致）。
int nextDelay(int remainingMs) {
  if (remainingMs <= 0) return 0;
  if (remainingMs > 60000) return _min(30000, remainingMs - 60000);
  if (remainingMs > 5000) return _min(1000, remainingMs - 5000);
  if (remainingMs > 1000) return 100;
  if (remainingMs > 100) return 20;
  return remainingMs < 1 ? 1 : remainingMs;
}

int _min(int a, int b) => a < b ? a : b;

/// 计划时间是否早于表单开放时间。
///
/// [startTime] 为 0 表示表单未提供开放时间，此时不校验。
bool isBeforeOpening(int target, int startTime) =>
    startTime > 0 && target < startTime;

/// 超过预定时间太久就不该再发（避免页面被挂起后补发）。
const int kMaxLateMs = 90000;

/// 是否已经错过太多时间。
bool isTooLate(int now, int target) => now - target > kMaxLateMs;

/// 从表单结构与预填内容算出「可提交」的答案，供界面提示用。
///
/// 只做与脚本一致的校验，返回 null 表示通过，否则返回错误文案。
String? validatePrefill(WpsFormSchema schema, Map<String, dynamic> values) {
  if (schema.hasUnsupported) return '包含暂不支持的题型，请在原网页完成。';
  var any = false;
  for (final q in schema.questions) {
    final v = values[q.id];
    final empty = v == null ||
        (v is String && v.trim().isEmpty) ||
        (v is List && v.isEmpty);
    if (empty) {
      if (q.required) return '请预填必填项：${q.title}';
      continue;
    }
    any = true;
    if (q.type == WpsQuestionType.simple) continue;
    final selected = v is List ? v.map((e) => e.toString()).toList() : [v.toString()];
    if (q.type != WpsQuestionType.multi && selected.length != 1) {
      return '${q.title}只能选一项。';
    }
    if (selected.toSet().length != selected.length) {
      return '${q.title}存在重复选项。';
    }
    for (final id in selected) {
      if (!q.options.any((o) => o.id == id)) {
        return '${q.title}选项已变化，请重新选择。';
      }
    }
    if (q.least > 0 && selected.length < q.least) {
      return '${q.title}至少要选 ${q.least} 项。';
    }
    if (q.most > 0 && selected.length > q.most) {
      return '${q.title}最多只能选 ${q.most} 项。';
    }
  }
  if (!any) return '没有可提交的答案。';
  return null;
}

/// 生成「复制日志」的纯文本摘要（不含填写内容与凭据）。
String buildLogReport({
  required String formUrl,
  required WpsFormSchema? schema,
  required WpsTaskState state,
  required List<WpsLogEntry> logs,
}) {
  final t = state.timing;
  String text(String key) => (t[key] as num?)?.toString() ?? '—';
  final buffer = StringBuffer()
    ..writeln('WPS表单快报（掌上砚园）')
    ..writeln('表单：$formUrl')
    ..writeln('时区：北京时间 UTC+08:00')
    ..writeln('开放：${formatBeijingFull(schema?.startTime ?? 0)}')
    ..writeln(
      '要求登录：${(schema?.checkLogin ?? false) ? '是，当前登录状态需在原页确认' : '否'}',
    )
    ..writeln('计划：${formatBeijingFull(state.target)}')
    ..writeln('触发：${formatBeijingFull((t['triggerAt'] as num?)?.toInt() ?? 0)}')
    ..writeln('发出：${formatBeijingFull((t['requestAt'] as num?)?.toInt() ?? 0)}')
    ..writeln('响应：${formatBeijingFull((t['responseAt'] as num?)?.toInt() ?? 0)}')
    ..writeln('HTTP：${t['httpStatus'] ?? '未发出或未收到响应'}')
    ..writeln('响应类型：${t['responseType'] ?? '未记录'}')
    ..writeln('服务器摘要：${t['serverSummary'] ?? '未记录'}')
    ..writeln('往返：${text('duration')} ms')
    ..writeln('提交次数：${text('attempts')}')
    ..writeln('状态：${state.phase.name}')
    ..writeln('校验值、Cookie和答案内容不包含在诊断中。')
    ..writeln();
  for (final e in logs) {
    buffer.writeln('${formatBeijingFull(e.at)} [${e.level}] ${e.message}');
  }
  return buffer.toString();
}
