/// WPS 表单快报：识别 WPS / 金山文档普通表单、预填、按北京时间定时提交一次。
///
/// 结构：
///   - 上半区是内嵌 WebView：表单填写页要在这里打开（登录 Cookie、csrf Cookie
///     都必须在页面上下文里才有），用户也在网页里完成登录；
///   - 下半区是 Flutter 面板：常规（预填 + 定时）/ 日志（诊断 + 本地记录）；
///   - 页面内注入 assets/js/wps_form_bridge.js，把「取题 / 构造答案 / 发一次请求」
///     交给页面，Flutter 只负责界面、预填落库与定时调度。
///
/// 定时在 Dart 侧（[nextDelay] 逐步逼近），到点调用脚本的 fire；
/// WPS 明确返回 13018「表单尚未开始填写」时按 10ms 间隔重试直到成功一次
/// （该响应不会产生提交记录），其他结果不确定时标记 unknown，**不会自动重发**。
///
/// 目前需要保持应用在前台：切到后台或锁屏时系统会冻结定时器，
/// 回到前台会自动补一次检查（超过预定时间 90 秒则停止，不补发）。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../models/wps_form.dart';
import '../services/wps_form_repository.dart';
import '../services/wps_form_scheduler.dart';

/// WPS 表单快报页。
class WpsFormPage extends StatefulWidget {
  const WpsFormPage({super.key, this.initialUrl = ''});

  /// 打开页面时直接加载的表单地址（可为空，由用户粘贴）。
  final String initialUrl;

  @override
  State<WpsFormPage> createState() => _WpsFormPageState();
}

class _WpsFormPageState extends State<WpsFormPage> with WidgetsBindingObserver {
  WebViewController? _controller;
  String? _bridgeJs;

  /// 当前表单的存储键（填写页路径里的 id）。
  String _formKey = '';

  String _pageTitle = 'WPS表单快报';
  double _progress = 0;
  bool _loadingPage = false;
  bool _pageReady = false;
  String? _unsupportedReason;
  String? _error;

  /// 是否已经打开过表单地址（打开后不再显示引导浮层，避免挡住登录页）。
  bool _opened = false;

  WpsFormSchema? _schema;
  WpsPrefill _prefill = const WpsPrefill();
  WpsTaskState _task = const WpsTaskState();
  List<WpsLogEntry> _logs = const [];

  /// 文本题控制器（题目 id → 控制器），随识别结果重建。
  final Map<String, TextEditingController> _textControllers = {};

  bool _scanning = false;
  bool _arming = false;
  bool _firing = false;
  int _tab = 0;

  /// 网页区占比：true = 网页优先，false = 快报优先（网页始终保留在屏，避免后台节流）。
  bool _webFirst = false;

  Timer? _submitTimer;
  Timer? _countTimer;
  final ValueNotifier<String> _countdown = ValueNotifier('等待启动');

  /// 等待脚本回传的请求（reqId → Completer）。
  final Map<String, Completer<Map<String, dynamic>>> _pending = {};

  /// 等待 fire 结果。
  Completer<Map<String, dynamic>>? _fireCompleter;

  /// fire 期间的消息看门狗：任何回传都会续期；超过 [kFireIdleTimeout] 没有任何
  /// 消息才判定脚本卡死。重试期间每次尝试都有回传，所以不会被误判超时。
  Timer? _fireWatchdog;
  static const Duration kFireIdleTimeout = Duration(seconds: 40);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _submitTimer?.cancel();
    _countTimer?.cancel();
    _fireWatchdog?.cancel();
    for (final c in _textControllers.values) {
      c.dispose();
    }
    _countdown.dispose();
    // 离开页面：定时还在等就取消（预填保留），已经发出的请求不撤销
    if (_task.phase == WpsPhase.armed) {
      unawaited(_persistTask(_task.copyWith(
        phase: WpsPhase.cancelled,
        message: '已离开页面，定时已取消。预填保留，请重新核对并启动。',
      )));
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_task.phase.active) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _addLog('应用退到后台或屏幕熄灭，系统可能冻结定时器；请保持应用在前台。', 'error');
    } else if (state == AppLifecycleState.resumed) {
      _addLog('应用回到前台，重新检查定时');
      unawaited(_tick());
      _scheduleNext();
    }
  }

  // ------------------------------------------------------------------ 初始化

  Future<void> _init() async {
    final js = await WpsFormRepository.loadBridge();
    if (!mounted) return;
    setState(() => _bridgeJs = js);

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFFFFFFF))
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (!mounted) return;
            setState(() {
              _progress = p / 100;
              _loadingPage = p < 100;
            });
          },
          onPageStarted: (url) {
            if (!mounted) return;
            setState(() {
              _loadingPage = true;
              _error = null;
              _pageReady = false;
            });
          },
          onPageFinished: (url) {
            if (!mounted) return;
            setState(() => _loadingPage = false);
            _controller?.getTitle().then((t) {
              if (!mounted || t == null || t.isEmpty) return;
              setState(() => _pageTitle = t);
            });
            unawaited(_injectBridge());
          },
          onWebResourceError: (err) {
            if (!mounted) return;
            if (err.isForMainFrame ?? false) {
              setState(() => _error = '页面打开失败：${err.description}');
            }
          },
        ),
      )
      // 通道名必须与桥接脚本里的 window.zsyWpsBridge 一致
      ..addJavaScriptChannel(
        'zsyWpsBridge',
        onMessageReceived: (m) => _onBridgeMessage(m.message),
      );

    if (!mounted) return;
    setState(() => _controller = controller);

    // WPS 的接口在 f-api.wps.cn / f-api.kdocs.cn（与页面同父域但不同子域），
    // Android WebView 默认会拦第三方 Cookie，这里放开以保证登录态能带上。
    final platform = controller.platform;
    final cookieManager = WebViewCookieManager().platform;
    if (platform is AndroidWebViewController &&
        cookieManager is AndroidWebViewCookieManager) {
      try {
        await cookieManager.setAcceptThirdPartyCookies(platform, true);
      } catch (_) {
        /* 个别 ROM 上不支持时忽略 */
      }
    }

    final url = widget.initialUrl.trim();
    if (url.isNotEmpty) {
      await _load(url);
    }
  }

  Future<void> _load(String url) async {
    final c = _controller;
    if (c == null) return;
    final full = url.startsWith('http') ? url : 'https://$url';
    setState(() {
      _opened = true;
      _error = null;
      _unsupportedReason = null;
      _pageReady = false;
      _schema = null;
    });
    try {
      await c.loadRequest(Uri.parse(full));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '无法打开该地址：$e');
    }
  }

  /// 每次页面加载完成后注入桥接脚本（脚本自带同址幂等判断）。
  Future<void> _injectBridge() async {
    final c = _controller;
    final js = _bridgeJs;
    if (c == null || js == null) return;
    try {
      await c.runJavaScript(js);
    } catch (_) {
      /* 页面尚未就绪时忽略，下次加载会再试 */
    }
  }

  // ------------------------------------------------------------------ 回传处理

  void _onBridgeMessage(String raw) {
    if (!mounted) return;
    Map<String, dynamic>? j;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) j = decoded;
    } on FormatException {
      return;
    }
    if (j == null) return;

    // fire 等待期间，脚本的任何回传都说明它还活着，重置看门狗；
    // 这样 13018 重试（每次尝试都有日志）不会被误判成超时。
    if (_fireCompleter != null &&
        !_fireCompleter!.isCompleted &&
        ['log', 'retrying'].contains((j['type'] ?? '').toString())) {
      _armFireWatchdog();
    }

    switch ((j['type'] ?? '').toString()) {
      case 'ready':
        final urlId = (j['urlId'] ?? '').toString();
        setState(() {
          _formKey = urlId;
          _pageReady = true;
          _unsupportedReason = null;
        });
        // 先把本机预填读回来，再识别题目（识别时会按预填回填输入框）
        unawaited(_restoreLocal().then((_) {
          if (mounted) unawaited(_scan());
        }));
        return;

      case 'unsupported':
        final reason = (j['reason'] ?? '当前页面不是可用的表单填写页').toString();
        setState(() {
          _pageReady = false;
          _unsupportedReason = reason;
        });
        return;

      case 'schema':
        _resolvePending((j['reqId'] ?? '').toString(), j);
        return;

      case 'armResult':
        _resolvePending((j['reqId'] ?? '').toString(), j);
        return;

      case 'opening':
        final detected = (j['detected'] ?? '').toString();
        final schema = _schema;
        if (schema != null &&
            detected.isNotEmpty &&
            schema.detectedOpening.isEmpty) {
          setState(() => _schema = schema.copyWith(detectedOpening: detected));
        }
        return;

      case 'log':
        _addLog(
          (j['message'] ?? '').toString(),
          (j['level'] ?? 'info').toString(),
          (j['at'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
        );
        return;

      case 'retrying':
        // WPS 返回 13018「表单尚未开始填写」后，脚本正在按间隔重试。
        final interval = (j['interval'] as num?)?.toInt() ?? 10;
        final attempt = (j['attempt'] as num?)?.toInt() ?? 0;
        _addLog('表单尚未开始填写，正在每 $interval ms 重试（已尝试 $attempt 次）。');
        if (mounted && _task.phase == WpsPhase.sending) {
          setState(() => _task = _task.copyWith(
                message: '表单尚未开放填写，正在每 $interval ms 重试直到成功一次；可点「取消」停止重试。',
              ));
          unawaited(_persistTask(_task));
        }
        return;

      case 'result':
        final completer = _fireCompleter;
        _fireCompleter = null;
        if (completer != null && !completer.isCompleted) completer.complete(j);
        return;
    }
  }

  void _resolvePending(String reqId, Map<String, dynamic> payload) {
    final completer = _pending.remove(reqId);
    if (completer != null && !completer.isCompleted) completer.complete(payload);
  }

  /// 向脚本发一个带 reqId 的调用，等它回传。
  Future<Map<String, dynamic>> _call(String method, [Map<String, dynamic>? args]) {
    final completer = Completer<Map<String, dynamic>>();
    final reqId = '${DateTime.now().microsecondsSinceEpoch}';
    _pending[reqId] = completer;
    final argJson = args == null ? '' : ', ${jsonEncode(args)}';
    final controller = _controller;
    if (controller == null) {
      _pending.remove(reqId);
      return Future.value(<String, dynamic>{
        'ok': false,
        'error': '页面尚未打开，请先打开表单填写页。',
      });
    }
    // 脚本未注入或页面已跳走时 runJavaScript 会抛错，这里吞掉并按失败处理
    controller
        .runJavaScript(
          'window.__zsyWps && window.__zsyWps.$method(${jsonEncode(reqId)}$argJson);',
        )
        .catchError((Object _) {
          _pending.remove(reqId);
          if (!completer.isCompleted) {
            completer.complete(<String, dynamic>{
              'ok': false,
              'error': '无法调用页面脚本，请确认页面仍停留在表单填写页。',
            });
          }
        });
    // 兜底：30 秒没有任何回传就当失败，避免一直转圈
    return completer.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        _pending.remove(reqId);
        return <String, dynamic>{
          'ok': false,
          'error': '脚本没有响应，请确认页面仍停留在表单填写页。',
        };
      },
    );
  }

  // ------------------------------------------------------------------ 本地记录

  Future<void> _restoreLocal() async {
    final key = _formKey;
    if (key.isEmpty) return;
    final prefill = await WpsFormRepository.loadPrefill(key);
    final task = await WpsFormRepository.loadTask(key);
    final logs = await WpsFormRepository.loadLogs(key);
    if (!mounted || _formKey != key) return;
    setState(() {
      _prefill = prefill;
      _task = task;
      _logs = logs;
    });
    // 上次离开时任务停在 armed/sending：不能直接继续，交给用户核对
    if (task.phase == WpsPhase.armed || task.phase == WpsPhase.sending) {
      final fixed = task.copyWith(
        phase: WpsPhase.cancelled,
        message: '上次定时未完成（页面已刷新或离开）。预填保留，请核对后重新启动。',
      );
      setState(() => _task = fixed);
      await _persistTask(fixed);
    }
  }

  Future<void> _persistTask(WpsTaskState state) async {
    final key = _formKey;
    if (key.isEmpty) return;
    await WpsFormRepository.saveTask(key, state);
  }

  void _addLog(String message, [String level = 'info', int? at]) {
    if (message.isEmpty) return;
    final entry = WpsLogEntry(
      at: at ?? DateTime.now().millisecondsSinceEpoch,
      message: message,
      level: level,
    );
    final next = [..._logs, entry];
    final trimmed = next.length > WpsFormRepository.maxLogs
        ? next.sublist(next.length - WpsFormRepository.maxLogs)
        : next;
    if (mounted) setState(() => _logs = trimmed);
    final key = _formKey;
    if (key.isNotEmpty) {
      unawaited(WpsFormRepository.saveLogs(key, trimmed));
    }
  }

  // ------------------------------------------------------------------ 识别题目

  Future<void> _scan() async {
    if (_scanning || !_pageReady) return;
    setState(() {
      _scanning = true;
      _error = null;
    });
    _addLog('正在读取WPS正式题目与选项……');
    final res = await _call('scan');
    if (!mounted) return;
    if (res['ok'] != true) {
      setState(() {
        _scanning = false;
        _error = (res['error'] ?? '识别失败').toString();
      });
      _addLog('识别失败：${(res['error'] ?? '').toString()}', 'error');
      return;
    }
    final schemaJson = res['schema'];
    final schema = WpsFormSchema.fromJson(
      schemaJson is Map ? Map<String, dynamic>.from(schemaJson) : const {},
    );
    _rebuildControllers(schema);
    setState(() {
      _schema = schema;
      _scanning = false;
    });
    _addLog('已识别 ${schema.questions.length} 项，预填后启动。');
    _refreshOpeningHint();
  }

  /// 按题目重建文本控制器，并把已保存的预填回填进去。
  ///
  /// 同 id 的控制器复用（避免正在输入时被重建）；被移除的题目等下一帧再释放。
  void _rebuildControllers(WpsFormSchema schema) {
    final next = <String, TextEditingController>{};
    for (final q in schema.questions) {
      if (q.type != WpsQuestionType.simple) continue;
      final saved = _prefill.values[q.id];
      final text = saved is String ? saved : '';
      final existing = _textControllers[q.id];
      if (existing != null) {
        if (existing.text != text) existing.text = text;
        next[q.id] = existing;
      } else {
        next[q.id] = TextEditingController(text: text);
      }
    }
    final removed = _textControllers.entries
        .where((e) => !next.containsKey(e.key))
        .map((e) => e.value)
        .toList();
    _textControllers
      ..clear()
      ..addAll(next);
    if (removed.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final c in removed) {
          c.dispose();
        }
      });
    }
  }

  /// 页面上的「开始时间」提示可能在识别之后才渲染出来，让脚本再读一次。
  void _refreshOpeningHint() {
    final controller = _controller;
    if (controller == null) return;
    unawaited(controller
        .runJavaScript('window.__zsyWps && window.__zsyWps.detectOpening();')
        .catchError((Object _) {}));
  }

  /// 当前面板里的预填内容。
  Map<String, dynamic> _collectValues() {
    final schema = _schema;
    if (schema == null) return const {};
    final values = <String, dynamic>{};
    for (final q in schema.questions) {
      if (q.type == WpsQuestionType.simple) {
        values[q.id] = _textControllers[q.id]?.text ?? '';
      } else {
        final v = _prefill.values[q.id];
        if (v is List) {
          values[q.id] = v.map((e) => e.toString()).toList();
        } else if (v is String && v.isNotEmpty) {
          values[q.id] = v;
        } else {
          values[q.id] = const <String>[];
        }
      }
    }
    return values;
  }

  void _setChoice(String questionId, String optionId, bool checked) {
    final next = Map<String, dynamic>.from(_prefill.values);
    final current = (next[questionId] is List)
        ? (next[questionId] as List).map((e) => e.toString()).toList()
        : <String>[];
    if (checked) {
      if (!current.contains(optionId)) current.add(optionId);
    } else {
      current.remove(optionId);
    }
    next[questionId] = current;
    setState(() => _prefill = _prefill.copyWith(values: next));
  }

  void _setSingle(String questionId, String optionId) {
    final next = Map<String, dynamic>.from(_prefill.values);
    next[questionId] = optionId;
    setState(() => _prefill = _prefill.copyWith(values: next));
  }

  Future<void> _savePrefill() async {
    final key = _formKey;
    if (key.isEmpty) return;
    final next = _prefill.copyWith(values: _collectValues());
    setState(() => _prefill = next);
    await WpsFormRepository.savePrefill(key, next);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('预填已保存在本机，尚未启动提交')),
    );
  }

  // ------------------------------------------------------------------ 时间

  /// 计划提交时间（毫秒时间戳）；跟随开放时间时取表单的开放时间。
  int get _targetMs {
    if (_prefill.followOpening) {
      final schema = _schema;
      if (schema == null) return 0;
      if (schema.startTime > 0) return schema.startTime;
      return parseBeijing(schema.detectedOpening) ?? 0;
    }
    return parseBeijing(_prefill.time) ?? 0;
  }

  /// 当前时间输入框里显示的北京时间文本。
  String get _timeText {
    if (_prefill.followOpening) {
      final t = _targetMs;
      return t > 0 ? formatBeijingInput(t) : '';
    }
    return _prefill.time;
  }

  String get _timeHint {
    if (_prefill.followOpening) {
      return _targetMs > 0
          ? '已同步问卷开放时间；手动改时间会切换为自定义。'
          : '暂未识别到开放时间。可等待页面加载，或改用自定义时间。';
    }
    return '当前使用自定义时间（北京时间），重新勾选可恢复问卷开放时间。';
  }

  Future<void> _pickDateTime() async {
    final now = DateTime.now();
    final base = parseBeijing(_prefill.time);
    final current = base != null
        ? DateTime.fromMillisecondsSinceEpoch(base + kBeijingOffsetMs, isUtc: true)
        : DateTime.fromMillisecondsSinceEpoch(now.millisecondsSinceEpoch + kBeijingOffsetMs, isUtc: true);

    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(current.year, current.month, current.day),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
    );
    if (time == null || !mounted) return;

    final text = '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}T'
        '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:00';
    setState(() => _prefill = _prefill.copyWith(
          time: text,
          followOpening: false,
        ));
  }

  // ------------------------------------------------------------------ 启动 / 取消

  Future<void> _arm() async {
    final schema = _schema;
    if (schema == null || _arming || _task.phase.active) return;

    final values = _collectValues();
    final localError = validatePrefill(schema, values);
    if (localError != null) {
      setState(() => _error = localError);
      return;
    }

    final target = _targetMs;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (target <= 0) {
      setState(() => _error = '请选择未来的提交时间（北京时间）。');
      return;
    }
    if (target <= now) {
      setState(() => _error = '请选择未来的提交时间（北京时间）。');
      return;
    }
    if (isBeforeOpening(target, schema.startTime)) {
      setState(() => _error = '计划时间 ${formatBeijingFull(target)} 早于表单开放时间 '
          '${formatBeijingFull(schema.startTime)}，请调整时间。');
      return;
    }
    if (_task.phase.hasRecord) {
      setState(() => _error = '已有提交或结果未知记录。请先核对网页，确需重新提交时再重置本地记录。');
      return;
    }

    // 先落预填，再让脚本预检 + 构造 payload（不发请求）
    final nextPrefill = _prefill.copyWith(values: values);
    setState(() {
      _prefill = nextPrefill;
      _arming = true;
      _error = null;
    });
    final key = _formKey;
    if (key.isNotEmpty) {
      await WpsFormRepository.savePrefill(key, nextPrefill);
    }

    final res = await _call('arm', {'values': values, 'target': target});
    if (!mounted) return;
    if (res['ok'] != true) {
      setState(() {
        _arming = false;
        _error = (res['error'] ?? '启动失败').toString();
      });
      _addLog('启动失败：${(res['error'] ?? '').toString()}', 'error');
      return;
    }

    final armed = WpsTaskState(
      phase: WpsPhase.armed,
      target: target,
      message: '定时已启动，到点提交一次。',
    );
    setState(() {
      _task = armed;
      _arming = false;
    });
    await _persistTask(armed);
    _addLog('计划时间 ${formatBeijingClock(target)}；定时已启用');
    _countdown.value = formatCountdown(target - DateTime.now().millisecondsSinceEpoch);
    _scheduleNext();
    _startCountdown();
  }

  Future<void> _cancel([String message = '定时已取消，预填内容仍保留。']) async {
    if (_task.phase == WpsPhase.sending) {
      // 已发出的请求无法撤回，但可以请求停止「尚未开始填写」的重试循环。
      final cancelController = _controller;
      if (cancelController != null) {
        unawaited(cancelController
            .runJavaScript('window.__zsyWps && window.__zsyWps.cancel();')
            .catchError((Object _) {}));
      }
      _addLog('已请求停止：若本次提交未被记录，将不再重试。');
      return;
    }
    _submitTimer?.cancel();
    _submitTimer = null;
    _countTimer?.cancel();
    _countTimer = null;
    final cancelController = _controller;
    if (cancelController != null) {
      unawaited(cancelController
          .runJavaScript('window.__zsyWps && window.__zsyWps.cancel();')
          .catchError((Object _) {}));
    }
    if (_task.phase == WpsPhase.armed) {
      final next = _task.copyWith(phase: WpsPhase.cancelled, message: message);
      setState(() => _task = next);
      await _persistTask(next);
    }
    _countdown.value = '已停止';
    _addLog(message);
  }

  void _startCountdown() {
    _countTimer?.cancel();
    _countTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted || _task.phase != WpsPhase.armed) return;
      _countdown.value = formatCountdown(
        _task.target - DateTime.now().millisecondsSinceEpoch,
      );
    });
  }

  /// 独立的一次性定时器逐步逼近目标时间；不靠界面刷新轮询发请求，也不忙等。
  void _scheduleNext() {
    _submitTimer?.cancel();
    _submitTimer = null;
    if (_task.phase != WpsPhase.armed) return;
    final remaining = _task.target - DateTime.now().millisecondsSinceEpoch;
    _submitTimer = Timer(
      Duration(milliseconds: remaining <= 0 ? 100 : nextDelay(remaining)),
      () async {
        _submitTimer = null;
        await _tick();
        if (mounted && _task.phase == WpsPhase.armed) _scheduleNext();
      },
    );
  }

  Future<void> _tick() async {
    if (_firing || _task.phase != WpsPhase.armed) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now < _task.target) return;
    if (isTooLate(now, _task.target)) {
      await _cancel('超过预定时间90秒，已停止。请重新核对时间。');
      return;
    }
    await _execute(now);
  }

  Future<void> _execute(int triggerAt) async {
    final c = _controller;
    if (c == null) return;
    // 先持久化 sending，再发送：中途被杀也能看到「已发出、结果未知」
    final sending = _task.copyWith(
      phase: WpsPhase.sending,
      message: '正在发送一次请求，等待WPS服务器确认……',
      timing: {..._task.timing, 'triggerAt': triggerAt},
    );
    setState(() {
      _task = sending;
      _firing = true;
    });
    await _persistTask(sending);
    _addLog('正在发送一次请求，等待WPS服务器确认……');

    final completer = Completer<Map<String, dynamic>>();
    _fireCompleter = completer;
    _armFireWatchdog();
    try {
      await c.runJavaScript('window.__zsyWps && window.__zsyWps.fire($triggerAt);');
    } catch (e) {
      _fireWatchdog?.cancel();
      _fireWatchdog = null;
      _fireCompleter = null;
      _finish(
        WpsPhase.unknown,
        '请求结果未知：无法调用页面脚本（$e）。请先核对网页记录，不会自动重发。',
        const {},
        '',
      );
      return;
    }

    Map<String, dynamic> res;
    try {
      res = await completer.future;
    } finally {
      _fireWatchdog?.cancel();
      _fireWatchdog = null;
    }
    final timing = res['timing'] is Map
        ? Map<String, dynamic>.from(res['timing'] as Map)
        : <String, dynamic>{};
    // 不在这里判断 mounted：即使页面已销毁也要把结果落库（避免丢失「已发出」记录）
    _finish(
      WpsPhase.parse((res['phase'] ?? 'unknown').toString()),
      (res['message'] ?? '').toString(),
      {...sending.timing, ...timing},
      (res['seq'] ?? '').toString(),
    );
  }

  /// fire 期间的看门狗：40 秒没有任何脚本回传才判定卡死。
  /// 13018 重试期间每次尝试都会回传 log/retrying，因此会不断续期。
  void _armFireWatchdog() {
    _fireWatchdog?.cancel();
    _fireWatchdog = Timer(kFireIdleTimeout, () {
      final completer = _fireCompleter;
      _fireCompleter = null;
      _fireWatchdog = null;
      if (completer != null && !completer.isCompleted) {
        completer.complete(<String, dynamic>{
          'phase': 'unknown',
          'message': '请求结果未知：等待响应超时（40 秒无回传）。请先核对网页记录，不会自动重发。',
        });
      }
    });
  }

  void _finish(
    WpsPhase phase,
    String message,
    Map<String, dynamic> timing,
    String seq,
  ) {
    final next = WpsTaskState(
      phase: phase,
      target: _task.target,
      message: message,
      seq: seq,
      timing: timing,
    );
    _firing = false;
    if (!mounted) {
      unawaited(_persistTask(next));
      return;
    }
    setState(() => _task = next);
    unawaited(_persistTask(next));
    _submitTimer?.cancel();
    _submitTimer = null;
    _countTimer?.cancel();
    _countTimer = null;
    _countdown.value = phase == WpsPhase.success
        ? '提交成功'
        : phase == WpsPhase.cancelled
            ? '已停止重试'
            : '提交已结束，请查看结果';
    _addLog(
      message,
      phase == WpsPhase.success
          ? 'success'
          : (phase == WpsPhase.rejected || phase == WpsPhase.unknown)
              ? 'error'
              : 'info',
    );
  }

  // ------------------------------------------------------------------ 本地记录操作

  Future<void> _resetTask() async {
    if (_task.phase.active) {
      setState(() => _error = '定时或请求仍在进行，请先取消定时或等待结果。');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重置提交状态'),
        content: const Text(
          '请先在 WPS 原网页核对是否已经提交。\n'
          '确定仅重置本表的提交状态？预填和日志会保留，不会自动重发。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('已核对，重置'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final key = _formKey;
    if (key.isNotEmpty) await WpsFormRepository.resetTask(key);
    if (!mounted) return;
    setState(() {
      _task = const WpsTaskState();
      _logs = const [];
    });
    _countdown.value = '等待启动';
    _addLog('提交状态已手动重置，预填保留。请重新识别、核对时间后再启动。');
  }

  Future<void> _clearAll() async {
    if (_task.phase.active) {
      setState(() => _error = '定时或请求仍在进行，请先取消定时或等待结果。');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清除本表记录'),
        content: const Text(
          '请先核对 WPS 网页的提交记录。\n'
          '清除本地记录不会撤销报名。确定清除本表预填和提交记录？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final key = _formKey;
    if (key.isNotEmpty) await WpsFormRepository.clearAll(key);
    if (!mounted) return;
    setState(() {
      _task = const WpsTaskState();
      _logs = const [];
      _prefill = const WpsPrefill();
      _error = null;
    });
    for (final c in _textControllers.values) {
      c.clear();
    }
    _countdown.value = '尚未启动';
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('本表本地内容已清除')),
    );
  }

  Future<void> _copyLog() async {
    final url = await _controller?.currentUrl() ?? '';
    final text = buildLogReport(
      formUrl: url,
      schema: _schema,
      state: _task,
      logs: _logs,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('诊断日志已复制（不含填写内容与凭据）')),
    );
  }

  Future<void> _editUrl() async {
    final current = await _controller?.currentUrl() ?? '';
    final input = TextEditingController(
      text: current == 'about:blank' ? '' : current,
    );
    if (!mounted) return;
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('打开表单'),
        content: TextField(
          controller: input,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            hintText: 'https://f.wps.cn/ksform/w/write/xxxx',
            helperText: '粘贴 WPS / 金山文档表单的填写页地址',
            isDense: true,
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(input.text),
            child: const Text('打开'),
          ),
        ],
      ),
    );
    final trimmed = (url ?? '').trim();
    if (trimmed.isEmpty) return;
    await _load(trimmed);
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = _controller;

    return Scaffold(
      appBar: AppBar(
        title: Text(_pageTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: _webFirst ? '快报优先' : '网页优先',
            onPressed: () => setState(() => _webFirst = !_webFirst),
            icon: Icon(_webFirst ? Icons.dock_outlined : Icons.web_outlined),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'url') _editUrl();
              if (v == 'reload') _controller?.reload();
              if (v == 'scan') _scan();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'url',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.link),
                  title: Text('打开表单'),
                ),
              ),
              PopupMenuItem(
                value: 'scan',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.radar_outlined),
                  title: Text('重新识别'),
                ),
              ),
              PopupMenuItem(
                value: 'reload',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.refresh),
                  title: Text('刷新页面'),
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (_error != null) _buildError(theme),
          Expanded(
            flex: _webFirst ? 7 : 3,
            child: Stack(
              children: [
                if (controller == null)
                  const Center(child: CircularProgressIndicator())
                else
                  WebViewWidget(controller: controller),
                if (_loadingPage)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: LinearProgressIndicator(
                      value: _progress > 0 ? _progress : null,
                      minHeight: 2,
                      backgroundColor: Colors.transparent,
                    ),
                  ),
                if (!_opened && !_loadingPage) _buildEmptyHint(theme),
              ],
            ),
          ),
          if (_task.phase.active)
            const LinearProgressIndicator(minHeight: 2.5),
          Expanded(
            flex: _webFirst ? 4 : 7,
            child: _buildPanel(theme),
          ),
        ],
      ),
    );
  }

  Widget _buildError(ThemeData theme) {
    return Material(
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.error_outline,
              size: 18,
              color: theme.colorScheme.onErrorContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _error!,
                style: TextStyle(
                  fontSize: 13,
                  color: theme.colorScheme.onErrorContainer,
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() => _error = null),
              icon: Icon(
                Icons.close,
                size: 18,
                color: theme.colorScheme.onErrorContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 还没打开表单时的引导浮层。
  Widget _buildEmptyHint(ThemeData theme) {
    return Positioned.fill(
      child: ColoredBox(
        color: theme.colorScheme.surface,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.assignment_outlined,
                  size: 40,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 10),
                Text('打开要抢报名的表单', style: theme.textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(
                  '粘贴 WPS / 金山文档表单的填写页地址，\n'
                  '在网页里完成登录后即可识别题目并定时提交。',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _editUrl,
                  icon: const Icon(Icons.link),
                  label: const Text('打开表单'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPanel(ThemeData theme) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _unsupportedReason ??
                      (_schema == null
                          ? (_pageReady ? '正在识别问卷……' : '请打开表单填写页')
                          : '${_schema!.title} · ${_schema!.questions.length} 项'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              SegmentedButton<int>(
                segments: [
                  const ButtonSegment(value: 0, label: Text('常规')),
                  ButtonSegment(
                    value: 1,
                    label: Text('日志 ${_logs.length}'),
                  ),
                ],
                selected: {_tab},
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
            ],
          ),
        ),
        Expanded(
          child: _tab == 0 ? _buildNormalTab(theme) : _buildLogTab(theme),
        ),
        _buildFooter(theme),
      ],
    );
  }

  Widget _buildNormalTab(ThemeData theme) {
    final schema = _schema;
    if (schema == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            _unsupportedReason ??
                (_pageReady
                    ? '正在读取题目……'
                    : '打开表单填写页后，这里会列出题目供预填。'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ),
      );
    }

    final active = _task.phase.active;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      children: [
        if (schema.hasUnsupported)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '此表含不支持的题型（附件、签名、矩阵等），请在原网页完成。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        for (final q in schema.questions) _buildQuestion(theme, q, active),
        const SizedBox(height: 6),
        _buildScheduleCard(theme, active),
      ],
    );
  }

  Widget _buildQuestion(ThemeData theme, WpsQuestion q, bool active) {
    final scheme = theme.colorScheme;
    final title = '${q.title}${q.required ? ' *' : ''}';

    Widget control;
    if (!q.supported) {
      control = Text(
        '暂不支持 ${q.wpsType} 题型，请使用原网页。',
        style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
      );
    } else if (q.type == WpsQuestionType.simple) {
      control = TextField(
        controller: _textControllers[q.id],
        enabled: !active,
        minLines: 1,
        maxLines: 3,
        decoration: InputDecoration(
          hintText: q.placeholder,
          isDense: true,
          filled: true,
          fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
          border: const OutlineInputBorder(),
        ),
      );
    } else if (q.type == WpsQuestionType.multi) {
      final selected = (_prefill.values[q.id] is List)
          ? (_prefill.values[q.id] as List).map((e) => e.toString()).toSet()
          : <String>{};
      control = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final o in q.options)
            CheckboxListTile(
              value: selected.contains(o.id),
              onChanged: active ? null : (v) => _setChoice(q.id, o.id, v ?? false),
              title: Text(o.title, style: theme.textTheme.bodyMedium),
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
            ),
          if (q.least > 0 || q.most > 0)
            Text(
              '可选数量：${q.least > 0 ? '至少 $q.least 项' : ''}'
              '${q.least > 0 && q.most > 0 ? '，' : ''}'
              '${q.most > 0 ? '最多 $q.most 项' : ''}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
        ],
      );
    } else {
      final current = (_prefill.values[q.id] ?? '').toString();
      control = DropdownButtonFormField<String>(
        initialValue: q.options.any((o) => o.id == current) ? current : '',
        isExpanded: true,
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
          border: const OutlineInputBorder(),
        ),
        items: [
          const DropdownMenuItem(value: '', child: Text('请选择')),
          for (final o in q.options)
            DropdownMenuItem(value: o.id, child: Text(o.title)),
        ],
        onChanged: active ? null : (v) => _setSingle(q.id, v ?? ''),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.labelLarge?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          control,
        ],
      ),
    );
  }

  Widget _buildScheduleCard(ThemeData theme, bool active) {
    final scheme = theme.colorScheme;
    return Card(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckboxListTile(
              value: _prefill.followOpening,
              onChanged: active
                  ? null
                  : (v) => setState(
                        () => _prefill = _prefill.copyWith(followOpening: v ?? true),
                      ),
              title: const Text('跟随问卷开放时间'),
              secondary: Text(
                '北京时间',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _timeText.isEmpty ? '未设置提交时间' : _timeText.replaceFirst('T', ' '),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: active ? null : _pickDateTime,
                  icon: const Icon(Icons.schedule, size: 18),
                  label: const Text('自定义'),
                ),
              ],
            ),
            Text(
              _timeHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLogTab(ThemeData theme) {
    final scheme = theme.colorScheme;
    final t = _task.timing;
    String metric(String label, String value) => '$label：$value';

    final trigger = (t['triggerAt'] as num?)?.toInt();
    final request = (t['requestAt'] as num?)?.toInt();
    final duration = (t['duration'] as num?)?.toInt();

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      children: [
        Card(
          color: scheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  metric('计划提交', formatBeijingClock(_task.target)),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  metric(
                    '定时触发偏差',
                    trigger == null || _task.target <= 0
                        ? '—'
                        : '${trigger - _task.target >= 0 ? '+' : ''}${trigger - _task.target} ms',
                  ),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  metric(
                    '请求发起偏差',
                    request == null || _task.target <= 0
                        ? '—'
                        : '${request - _task.target >= 0 ? '+' : ''}${request - _task.target} ms',
                  ),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  metric('响应耗时', duration == null ? '—' : '$duration ms'),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  metric('提交次数', (t['attempts'] as num?)?.toString() ?? '—'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                '详细诊断 · 已隐藏填写内容与凭据',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            TextButton(onPressed: _copyLog, child: const Text('复制日志')),
          ],
        ),
        if (_logs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              '暂无日志',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          )
        else
          for (final e in _logs.reversed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 78,
                    child: Text(
                      formatBeijingClock(e.at),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      e.message,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        color: e.level == 'error'
                            ? scheme.error
                            : e.level == 'success'
                                ? scheme.primary
                                : scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        const Divider(height: 20),
        Text(
          '刷新或离开页面会取消定时，预填保留。'
          '后台计时节流、系统时钟、网络及服务器处理均可能影响提交时间；'
          '日志中的偏差按本机时钟计算，不代表服务器入库耗时。'
          '仅适配普通表单的文本、电话、单选、多选和下拉题。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
            height: 1.6,
            fontSize: 11.5,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              onPressed: _resetTask,
              child: const Text('核对后重置提交状态'),
            ),
            OutlinedButton(
              onPressed: _clearAll,
              child: const Text('清除本表预填及记录'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFooter(ThemeData theme) {
    final scheme = theme.colorScheme;
    final active = _task.phase.active;
    final ready = _schema != null && !_scanning;

    return Material(
      color: scheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '倒计时',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                ValueListenableBuilder<String>(
                  valueListenable: _countdown,
                  builder: (_, value, _) => Text(
                    value,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: _task.phase == WpsPhase.success
                          ? scheme.primary
                          : scheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              _task.message.isEmpty ? '预填后启动，到点提交一次。' : _task.message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: (_task.phase == WpsPhase.rejected ||
                        _task.phase == WpsPhase.unknown)
                    ? scheme.error
                    : scheme.onSurfaceVariant,
                fontSize: 11.5,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: (ready && !active && !_arming) ? _arm : null,
                    child: _arming
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('启动定时提交'),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: active ? _cancel : null,
                  child: const Text('取消'),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: (ready && !active) ? _savePrefill : null,
                  child: const Text('保存预填'),
                ),
                TextButton(
                  onPressed: (_pageReady && !_scanning && !active) ? _scan : null,
                  child: const Text('重新识别'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
