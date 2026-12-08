/// WPS 表单快报的数据模型。
///
/// 只描述「页面里识别到的表单结构」与「一次定时提交任务的状态」，
/// 真正取题、构造答案与发送都由 assets/js/wps_form_bridge.js 在页面内完成。
library;

/// 题目类型（与桥接脚本归一化后的 type 一致）。
enum WpsQuestionType {
  /// 文本 / 联系电话。
  simple,

  /// 单选（含下拉）。
  single,

  /// 多选。
  multi,

  /// 不支持的题型（附件、签名、矩阵等）。
  unsupported;

  static WpsQuestionType parse(String raw) {
    switch (raw) {
      case 'SIMPLE':
        return WpsQuestionType.simple;
      case 'SELECT':
      case 'RADIO':
        return WpsQuestionType.single;
      case 'CHECKBOX':
        return WpsQuestionType.multi;
      default:
        return WpsQuestionType.unsupported;
    }
  }
}

/// 一个选项。
class WpsOption {
  const WpsOption({required this.id, required this.title});

  final String id;
  final String title;

  factory WpsOption.fromJson(Map<String, dynamic> json) => WpsOption(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
      );
}

/// 一道题目。
class WpsQuestion {
  const WpsQuestion({
    required this.id,
    required this.title,
    required this.wpsType,
    required this.type,
    required this.required,
    required this.options,
    this.least = 0,
    this.most = 0,
  });

  final String id;
  final String title;

  /// WPS 原始题型（input / telphone / select …），仅用于提示文案。
  final String wpsType;
  final WpsQuestionType type;
  final bool required;
  final List<WpsOption> options;

  /// 多选的最少 / 最多可选数量（0 表示不限制）。
  final int least;
  final int most;

  bool get supported => type != WpsQuestionType.unsupported;

  /// 输入框占位提示。
  String get placeholder {
    if (wpsType == 'telphone') return '请填写联系电话，例如 13800138000';
    return '在这里预填写';
  }

  factory WpsQuestion.fromJson(Map<String, dynamic> json) => WpsQuestion(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        wpsType: (json['wpsType'] ?? '').toString(),
        type: WpsQuestionType.parse((json['type'] ?? '').toString()),
        required: json['required'] == true,
        least: (json['least'] as num?)?.toInt() ?? 0,
        most: (json['most'] as num?)?.toInt() ?? 0,
        options: [
          for (final o in (json['options'] as List?) ?? const [])
            if (o is Map) WpsOption.fromJson(Map<String, dynamic>.from(o)),
        ],
      );
}

/// 识别到的表单结构。
class WpsFormSchema {
  const WpsFormSchema({
    required this.formId,
    required this.title,
    required this.questions,
    this.startTime = 0,
    this.detectedOpening = '',
    this.checkLogin = false,
    this.fillLimit = '',
    this.hasToken = false,
    this.commitOptionCount = 0,
  });

  final String formId;
  final String title;
  final List<WpsQuestion> questions;

  /// 表单开放时间（毫秒时间戳，0 表示未提供）。
  final int startTime;

  /// 页面上「开始时间」提示解析出的北京时间（`yyyy-MM-ddTHH:mm:ss`），可能为空。
  final String detectedOpening;

  final bool checkLogin;
  final String fillLimit;
  final bool hasToken;
  final int commitOptionCount;

  bool get hasUnsupported => questions.any((q) => !q.supported);

  WpsFormSchema copyWith({
    String? detectedOpening,
    int? startTime,
  }) =>
      WpsFormSchema(
        formId: formId,
        title: title,
        questions: questions,
        startTime: startTime ?? this.startTime,
        detectedOpening: detectedOpening ?? this.detectedOpening,
        checkLogin: checkLogin,
        fillLimit: fillLimit,
        hasToken: hasToken,
        commitOptionCount: commitOptionCount,
      );

  factory WpsFormSchema.fromJson(Map<String, dynamic> json) => WpsFormSchema(
        formId: (json['formId'] ?? '').toString(),
        title: (json['title'] ?? 'WPS表单').toString(),
        startTime: (json['startTime'] as num?)?.toInt() ?? 0,
        detectedOpening: (json['detectedOpening'] ?? '').toString(),
        checkLogin: json['checkLogin'] == true,
        fillLimit: (json['fillLimit'] ?? '').toString(),
        hasToken: json['hasToken'] == true,
        commitOptionCount: (json['commitOptionCount'] as num?)?.toInt() ?? 0,
        questions: [
          for (final q in (json['questions'] as List?) ?? const [])
            if (q is Map) WpsQuestion.fromJson(Map<String, dynamic>.from(q)),
        ],
      );
}

/// 一次定时提交任务的阶段。
enum WpsPhase {
  /// 尚未启动。
  idle,

  /// 已启动，等待到点。
  armed,

  /// 请求已发出，等服务器确认。
  sending,

  /// WPS 确认提交成功。
  success,

  /// WPS 明确拒绝。
  rejected,

  /// 结果未知（超时 / 网络异常 / 响应无法确认），不会自动重发。
  unknown,

  /// 已取消。
  cancelled;

  static WpsPhase parse(String raw) {
    for (final p in WpsPhase.values) {
      if (p.name == raw) return p;
    }
    return WpsPhase.idle;
  }

  /// 定时是否仍在进行。
  bool get active => this == WpsPhase.armed || this == WpsPhase.sending;

  /// 是否已有提交记录（不允许直接再次启动）。
  bool get hasRecord =>
      this == WpsPhase.sending ||
      this == WpsPhase.unknown ||
      this == WpsPhase.success;
}

/// 一次任务的状态（可整体落库）。
class WpsTaskState {
  const WpsTaskState({
    this.phase = WpsPhase.idle,
    this.target = 0,
    this.message = '',
    this.seq = '',
    this.timing = const {},
  });

  final WpsPhase phase;

  /// 计划提交时间（毫秒时间戳）。
  final int target;
  final String message;

  /// 成功时 WPS 返回的记录号。
  final String seq;

  /// 触发 / 发出 / 响应时间与耗时等诊断数据。
  final Map<String, dynamic> timing;

  WpsTaskState copyWith({
    WpsPhase? phase,
    int? target,
    String? message,
    String? seq,
    Map<String, dynamic>? timing,
  }) =>
      WpsTaskState(
        phase: phase ?? this.phase,
        target: target ?? this.target,
        message: message ?? this.message,
        seq: seq ?? this.seq,
        timing: timing ?? this.timing,
      );

  Map<String, dynamic> toJson() => {
        'phase': phase.name,
        'target': target,
        'message': message,
        'seq': seq,
        'timing': timing,
      };

  factory WpsTaskState.fromJson(Map<String, dynamic> json) => WpsTaskState(
        phase: WpsPhase.parse((json['phase'] ?? 'idle').toString()),
        target: (json['target'] as num?)?.toInt() ?? 0,
        message: (json['message'] ?? '').toString(),
        seq: (json['seq'] ?? '').toString(),
        timing: json['timing'] is Map
            ? Map<String, dynamic>.from(json['timing'] as Map)
            : const {},
      );
}

/// 预填内容（按表单分别保存）。
class WpsPrefill {
  const WpsPrefill({
    this.values = const {},
    this.time = '',
    this.followOpening = true,
  });

  /// 题目 id → 文本值或选项 id 列表。
  final Map<String, dynamic> values;

  /// 自定义提交时间（北京时间 `yyyy-MM-ddTHH:mm:ss`）。
  final String time;

  /// 是否跟随问卷开放时间。
  final bool followOpening;

  WpsPrefill copyWith({
    Map<String, dynamic>? values,
    String? time,
    bool? followOpening,
  }) =>
      WpsPrefill(
        values: values ?? this.values,
        time: time ?? this.time,
        followOpening: followOpening ?? this.followOpening,
      );

  Map<String, dynamic> toJson() => {
        'values': values,
        'time': time,
        'timeMode': followOpening ? 'auto' : 'manual',
      };

  factory WpsPrefill.fromJson(Map<String, dynamic> json) {
    final raw = json['values'];
    return WpsPrefill(
      values: raw is Map ? Map<String, dynamic>.from(raw) : const {},
      time: (json['time'] ?? '').toString(),
      followOpening: (json['timeMode'] ?? 'auto').toString() != 'manual',
    );
  }
}

/// 一条诊断日志。
class WpsLogEntry {
  const WpsLogEntry({
    required this.at,
    required this.message,
    this.level = 'info',
  });

  final int at;
  final String message;
  final String level;

  Map<String, dynamic> toJson() => {
        'at': at,
        'message': message,
        'level': level,
      };

  factory WpsLogEntry.fromJson(Map<String, dynamic> json) => WpsLogEntry(
        at: (json['at'] as num?)?.toInt() ?? 0,
        message: (json['message'] ?? '').toString(),
        level: (json['level'] ?? 'info').toString(),
      );
}
