/// WPS 表单快报的纯函数与本地存储测试。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zhangshang_yanyuan/models/wps_form.dart';
import 'package:zhangshang_yanyuan/services/wps_form_repository.dart';
import 'package:zhangshang_yanyuan/services/wps_form_scheduler.dart';

WpsFormSchema _schema({
  List<WpsQuestion>? questions,
  int startTime = 0,
}) =>
    WpsFormSchema(
      formId: 'form1',
      title: '测试表单',
      startTime: startTime,
      questions: questions ??
          const [
            WpsQuestion(
              id: 'q1',
              title: '姓名',
              wpsType: 'input',
              type: WpsQuestionType.simple,
              required: true,
              options: [],
            ),
            WpsQuestion(
              id: 'q2',
              title: '手机号',
              wpsType: 'telphone',
              type: WpsQuestionType.simple,
              required: false,
              options: [],
            ),
            WpsQuestion(
              id: 'q3',
              title: '学院',
              wpsType: 'select',
              type: WpsQuestionType.single,
              required: true,
              options: [
                WpsOption(id: 'o1', title: '计算机'),
                WpsOption(id: 'o2', title: '数学'),
              ],
            ),
            WpsQuestion(
              id: 'q4',
              title: '意向',
              wpsType: 'select',
              type: WpsQuestionType.multi,
              required: false,
              least: 1,
              most: 2,
              options: [
                WpsOption(id: 'a', title: 'A'),
                WpsOption(id: 'b', title: 'B'),
                WpsOption(id: 'c', title: 'C'),
              ],
            ),
          ],
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('北京时间换算', () {
    test('parseBeijing 把墙上时间按 UTC+8 解释', () {
      // 2026-12-09 08:00:00 北京时间 = 2026-12-09T00:00:00Z
      expect(
        parseBeijing('2026-12-09T08:00:00'),
        DateTime.utc(2026, 12, 9).millisecondsSinceEpoch,
      );
    });

    test('parseBeijing 缺秒时按 0 秒处理', () {
      expect(
        parseBeijing('2026-12-09T08:00'),
        parseBeijing('2026-12-09T08:00:00'),
      );
    });

    test('parseBeijing 非法输入返回 null', () {
      expect(parseBeijing(''), isNull);
      expect(parseBeijing('2026/12/09 08:00'), isNull);
      expect(parseBeijing('2026-13-09T08:00:00'), isNull);
      expect(parseBeijing('2026-12-09T25:00:00'), isNull);
    });

    test('formatBeijingInput 与 parseBeijing 互逆', () {
      const text = '2026-12-09T08:30:15';
      expect(formatBeijingInput(parseBeijing(text)!), text);
    });

    test('formatBeijingFull 带 +08:00 后缀', () {
      final ms = parseBeijing('2026-12-09T08:00:00')!;
      expect(formatBeijingFull(ms), '2026-12-09 08:00:00 +08:00');
      expect(formatBeijingFull(0), '未提供');
    });

    test('formatCountdown 天/时/分/秒', () {
      expect(formatCountdown(0), '00:00:00');
      expect(formatCountdown(-500), '00:00:00');
      expect(formatCountdown(1500), '00:00:02'); // 向上取整
      expect(formatCountdown(3661000), '01:01:01');
      expect(formatCountdown(86400000 + 3600000), '1天 01:00:00');
    });
  });

  group('定时步进 nextDelay', () {
    test('剩余为 0 时立即返回 0', () {
      expect(nextDelay(0), 0);
      expect(nextDelay(-100), 0);
    });

    test('远距离时最多等 30 秒，且不会越过最后 60 秒', () {
      expect(nextDelay(600000), 30000);
      expect(nextDelay(70000), 10000); // 70000-60000
      expect(nextDelay(65000), 5000);
    });

    test('中距离时最多等 1 秒，且不会越过最后 5 秒', () {
      expect(nextDelay(20000), 1000);
      expect(nextDelay(6000), 1000);
      expect(nextDelay(5500), 500); // 5500-5000
    });

    test('近距离逐步逼近，最后精确对齐', () {
      expect(nextDelay(3000), 100);
      expect(nextDelay(500), 20);
      expect(nextDelay(101), 20);
      expect(nextDelay(100), 100); // 100ms 以内按剩余时间精确对齐
      expect(nextDelay(80), 80);
      expect(nextDelay(15), 15);
      expect(nextDelay(1), 1);
    });

    test('步进不会越过目标时间', () {
      for (final remaining in [90000, 61000, 5100, 1200, 150, 30, 3]) {
        expect(nextDelay(remaining), lessThanOrEqualTo(remaining));
      }
    });
  });

  group('开放时间与迟到判定', () {
    test('表单未提供开放时间时不校验', () {
      expect(isBeforeOpening(1000, 0), isFalse);
    });

    test('计划早于开放时间时为 true', () {
      expect(isBeforeOpening(1000, 2000), isTrue);
      expect(isBeforeOpening(2000, 2000), isFalse);
      expect(isBeforeOpening(3000, 2000), isFalse);
    });

    test('超过 90 秒算太迟', () {
      const target = 1000000;
      expect(isTooLate(target + 90000, target), isFalse);
      expect(isTooLate(target + 90001, target), isTrue);
      expect(isTooLate(target + 10, target), isFalse);
    });
  });

  group('预填校验 validatePrefill', () {
    test('必填项缺失时报错', () {
      expect(
        validatePrefill(_schema(), {'q1': '', 'q3': 'o1'}),
        contains('请预填必填项：姓名'),
      );
    });

    test('选填项留空不算错', () {
      expect(
        validatePrefill(_schema(), {'q1': '张三', 'q3': 'o1', 'q2': ''}),
        isNull,
      );
    });

    test('单选选了不存在的选项时报错', () {
      expect(
        validatePrefill(_schema(), {'q1': '张三', 'q3': 'o9'}),
        contains('选项已变化'),
      );
    });

    test('单选选了多项时报错', () {
      expect(
        validatePrefill(_schema(), {'q1': '张三', 'q3': ['o1', 'o2']}),
        contains('只能选一项'),
      );
    });

    test('多选数量超出范围时报错', () {
      expect(
        validatePrefill(_schema(), {
          'q1': '张三',
          'q3': 'o1',
          'q4': ['a', 'b', 'c'],
        }),
        contains('最多只能选 2 项'),
      );
    });

    test('多选数量不足时报错', () {
      expect(
        validatePrefill(_schema(), {'q1': '张三', 'q3': 'o1', 'q4': <String>[]}),
        isNull, // 选填题留空不校验数量
      );
      final requiredMulti = _schema(questions: const [
        WpsQuestion(
          id: 'q4',
          title: '意向',
          wpsType: 'select',
          type: WpsQuestionType.multi,
          required: true,
          least: 2,
          options: [
            WpsOption(id: 'a', title: 'A'),
            WpsOption(id: 'b', title: 'B'),
          ],
        ),
      ]);
      expect(
        validatePrefill(requiredMulti, {'q4': ['a']}),
        contains('至少要选 2 项'),
      );
    });

    test('多选重复选项时报错', () {
      expect(
        validatePrefill(_schema(), {
          'q1': '张三',
          'q3': 'o1',
          'q4': ['a', 'a'],
        }),
        contains('重复选项'),
      );
    });

    test('全部留空时报「没有可提交的答案」', () {
      final allOptional = _schema(questions: const [
        WpsQuestion(
          id: 'q1',
          title: '备注',
          wpsType: 'input',
          type: WpsQuestionType.simple,
          required: false,
          options: [],
        ),
      ]);
      expect(validatePrefill(allOptional, {'q1': ''}), contains('没有可提交的答案'));
    });

    test('含不支持题型时直接报错', () {
      final withUnsupported = _schema(questions: const [
        WpsQuestion(
          id: 'q1',
          title: '签名',
          wpsType: 'signature',
          type: WpsQuestionType.unsupported,
          required: false,
          options: [],
        ),
      ]);
      expect(validatePrefill(withUnsupported, const {}), contains('暂不支持的题型'));
    });
  });

  group('模型解析', () {
    test('WpsQuestionType.parse 覆盖三种支持题型与其余', () {
      expect(WpsQuestionType.parse('SIMPLE'), WpsQuestionType.simple);
      expect(WpsQuestionType.parse('SELECT'), WpsQuestionType.single);
      expect(WpsQuestionType.parse('CHECKBOX'), WpsQuestionType.multi);
      expect(
        WpsQuestionType.parse('UNSUPPORTED:file'),
        WpsQuestionType.unsupported,
      );
      expect(WpsQuestionType.parse('whatever'), WpsQuestionType.unsupported);
    });

    test('WpsFormSchema.fromJson 解析桥接脚本回传的结构', () {
      final schema = WpsFormSchema.fromJson({
        'formId': 'abc',
        'title': '社团报名',
        'startTime': 1700000000000,
        'detectedOpening': '2026-12-09T08:00:00',
        'checkLogin': true,
        'fillLimit': '100',
        'hasToken': true,
        'commitOptionCount': 1,
        'questions': [
          {
            'id': 'q1',
            'wpsType': 'input',
            'type': 'SIMPLE',
            'title': '姓名',
            'required': true,
            'options': [],
          },
          {
            'id': 'q2',
            'wpsType': 'select',
            'type': 'CHECKBOX',
            'title': '意向',
            'required': false,
            'least': 1,
            'most': 2,
            'options': [
              {'id': 'a', 'title': 'A'},
              {'id': 'b', 'title': 'B'},
            ],
          },
        ],
      });
      expect(schema.formId, 'abc');
      expect(schema.title, '社团报名');
      expect(schema.startTime, 1700000000000);
      expect(schema.detectedOpening, '2026-12-09T08:00:00');
      expect(schema.checkLogin, isTrue);
      expect(schema.hasToken, isTrue);
      expect(schema.questions, hasLength(2));
      expect(schema.questions.first.type, WpsQuestionType.simple);
      expect(schema.questions.last.options, hasLength(2));
      expect(schema.questions.last.most, 2);
      expect(schema.hasUnsupported, isFalse);
    });

    test('WpsPhase 判定', () {
      expect(WpsPhase.armed.active, isTrue);
      expect(WpsPhase.sending.active, isTrue);
      expect(WpsPhase.idle.active, isFalse);
      expect(WpsPhase.success.hasRecord, isTrue);
      expect(WpsPhase.unknown.hasRecord, isTrue);
      expect(WpsPhase.sending.hasRecord, isTrue);
      expect(WpsPhase.rejected.hasRecord, isFalse);
      expect(WpsPhase.cancelled.hasRecord, isFalse);
      expect(WpsPhase.parse('unknown'), WpsPhase.unknown);
      expect(WpsPhase.parse('bogus'), WpsPhase.idle);
    });

    test('WpsTaskState 序列化往返', () {
      const state = WpsTaskState(
        phase: WpsPhase.success,
        target: 123,
        message: 'ok',
        seq: 'A1',
        timing: {'duration': 42},
      );
      final back = WpsTaskState.fromJson(state.toJson());
      expect(back.phase, WpsPhase.success);
      expect(back.target, 123);
      expect(back.seq, 'A1');
      expect(back.timing['duration'], 42);
    });

    test('WpsPrefill 序列化往返，timeMode 兼容', () {
      const prefill = WpsPrefill(
        values: {'q1': '张三', 'q4': ['a']},
        time: '2026-12-09T08:00:00',
        followOpening: false,
      );
      final back = WpsPrefill.fromJson(prefill.toJson());
      expect(back.values['q1'], '张三');
      expect(back.values['q4'], ['a']);
      expect(back.time, '2026-12-09T08:00:00');
      expect(back.followOpening, isFalse);
      expect(
        WpsPrefill.fromJson({'values': {}, 'timeMode': 'auto'}).followOpening,
        isTrue,
      );
    });
  });

  group('本地存储', () {
    test('预填按表单 id 分别保存', () async {
      await WpsFormRepository.savePrefill(
        'f1',
        const WpsPrefill(values: {'q1': '甲'}),
      );
      await WpsFormRepository.savePrefill(
        'f2',
        const WpsPrefill(values: {'q1': '乙'}),
      );
      expect((await WpsFormRepository.loadPrefill('f1')).values['q1'], '甲');
      expect((await WpsFormRepository.loadPrefill('f2')).values['q1'], '乙');
    });

    test('没有记录时返回空预填与 idle 状态', () async {
      final prefill = await WpsFormRepository.loadPrefill('none');
      expect(prefill.values, isEmpty);
      expect(prefill.followOpening, isTrue);
      final task = await WpsFormRepository.loadTask('none');
      expect(task.phase, WpsPhase.idle);
      expect(await WpsFormRepository.loadLogs('none'), isEmpty);
    });

    test('resetTask 只清状态与日志，保留预填', () async {
      await WpsFormRepository.savePrefill(
        'f1',
        const WpsPrefill(values: {'q1': '甲'}),
      );
      await WpsFormRepository.saveTask(
        'f1',
        const WpsTaskState(phase: WpsPhase.unknown, message: 'x'),
      );
      await WpsFormRepository.saveLogs('f1', [
        const WpsLogEntry(at: 1, message: 'a'),
      ]);

      await WpsFormRepository.resetTask('f1');

      expect((await WpsFormRepository.loadTask('f1')).phase, WpsPhase.idle);
      expect(await WpsFormRepository.loadLogs('f1'), isEmpty);
      expect((await WpsFormRepository.loadPrefill('f1')).values['q1'], '甲');
    });

    test('clearAll 清空该表全部记录', () async {
      await WpsFormRepository.savePrefill(
        'f1',
        const WpsPrefill(values: {'q1': '甲'}),
      );
      await WpsFormRepository.saveTask(
        'f1',
        const WpsTaskState(phase: WpsPhase.success),
      );
      await WpsFormRepository.clearAll('f1');
      expect((await WpsFormRepository.loadPrefill('f1')).values, isEmpty);
      expect((await WpsFormRepository.loadTask('f1')).phase, WpsPhase.idle);
    });

    test('日志超过上限时只保留最新的', () async {
      final logs = [
        for (var i = 0; i < WpsFormRepository.maxLogs + 20; i++)
          WpsLogEntry(at: i, message: 'm$i'),
      ];
      await WpsFormRepository.saveLogs('f1', logs);
      final back = await WpsFormRepository.loadLogs('f1');
      expect(back, hasLength(WpsFormRepository.maxLogs));
      expect(back.first.message, 'm20');
      expect(back.last.message, 'm${WpsFormRepository.maxLogs + 19}');
    });
  });

  group('诊断摘要', () {
    test('buildLogReport 不含答案内容但含关键时间', () {
      final report = buildLogReport(
        formUrl: 'https://f.wps.cn/ksform/w/write/abc',
        schema: _schema(startTime: parseBeijing('2026-12-09T08:00:00')!),
        state: WpsTaskState(
          phase: WpsPhase.success,
          target: parseBeijing('2026-12-09T08:00:00')!,
          seq: 'A1',
          timing: const {
            'triggerAt': 1,
            'requestAt': 2,
            'responseAt': 3,
            'httpStatus': 200,
            'duration': 42,
          },
        ),
        logs: const [WpsLogEntry(at: 5, message: '收到响应 HTTP 200', level: 'info')],
      );
      expect(report, contains('https://f.wps.cn/ksform/w/write/abc'));
      expect(report, contains('北京时间 UTC+08:00'));
      expect(report, contains('2026-12-09 08:00:00 +08:00'));
      expect(report, contains('HTTP：200'));
      expect(report, contains('往返：42 ms'));
      expect(report, contains('状态：success'));
      expect(report, contains('答案内容不包含在诊断中'));
      expect(report, contains('收到响应 HTTP 200'));
      expect(report, isNot(contains('张三')));
    });
  });
}
