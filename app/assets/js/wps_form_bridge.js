/*
 * WPS 表单快报 —— 页面内桥接脚本（注入到 f.wps.cn / f.kdocs.cn 的表单填写页）。
 *
 * 作用：把「读取题目 / 构造答案 / 提交参数 / CSRF / 发送与重试 / 诊断脱敏」
 * 这些必须在页面上下文里完成的事（要带浏览器登录 Cookie、要写 csrf Cookie）
 * 封装成 window.__zsyWps 的几个方法，Flutter 侧只负责界面、预填存储与定时。
 *
 * 核心逻辑移植自 NoobLLiu/wps-form-prefill-helper_ForZQU（上游 DreamYuande，
 * MIT License），含 2026-12-14 新增的 13018「尚未开始填写」重试机制：
 *
 * MIT License
 *
 * Copyright (c) 2026 DreamYuande
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to deal
 * in the Software without restriction, including without limitation the rights
 * to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 * copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all
 * copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 * SOFTWARE.
 *
 * 与原脚本的差异：
 *   - 去掉油猴 API（GM_*）、Shadow DOM 面板与日志页，改为向 Flutter 通道回传；
 *   - 定时器改由 Flutter 侧调度，这里只提供 arm（预检 + 构造 payload）与 fire（发一次）；
 *   - 13018 响应不产生记录，按间隔重试直到成功一次；其他异常仍不自动重发；
 *   - 不支持考试、附件、签名、验证码、名单、接龙、跳题等特殊流程（与原脚本一致）。
 */
(() => {
  'use strict';

  const KEY = `${location.pathname}${location.search}`;
  if (window.__zsyWps && window.__zsyWps.key === KEY) return;

  const CHANNEL = 'zsyWpsBridge';
  const post = (type, data) => {
    try {
      window[CHANNEL].postMessage(JSON.stringify(Object.assign({ type }, data || {})));
    } catch (e) {
      /* 通道不可用（页面未就绪）时忽略 */
    }
  };
  const log = (message, level) =>
    post('log', { message: String(message), level: level || 'info', at: Date.now() });

  // ---------------------------------------------------------------- 纯函数

  const TEXT = { SIMPLE: 1 };
  const CHOICE = { RADIO: 1, CHECKBOX: 1, SELECT: 1 };
  // WPS 明确表示「表单尚未开始填写」的业务码：该响应不会产生提交记录，可以安全重试。
  const NOT_STARTED_CODE = 13018;
  // 重试间隔（毫秒），与上游脚本默认值一致；Flutter 侧可在 arm 时覆盖。
  const RETRY_INTERVAL_MS = 10;
  const clean = s => String(s ?? '').replace(/<[^>]*>/g, '').replace(/&nbsp;/g, ' ').trim();
  const supported = q => q.type in TEXT || q.type in CHOICE;

  function openingTime(s) {
    const m = String(s).match(/开始时间(?:为|[：:])?\s*(\d{4})[年/.-](\d{1,2})[月/.-](\d{1,2})日?\s*(\d{1,2}):(\d{2})(?::(\d{2}))?/);
    if (!m) return '';
    const pad = v => String(v).padStart(2, '0');
    return `${m[1]}-${pad(m[2])}-${pad(m[3])}T${pad(m[4])}:${pad(m[5])}:${pad(m[6] || 0)}`;
  }

  function normalize(raw) {
    const form = raw?.data || raw;
    if (!form?.questionMap || !Array.isArray(form.questionLayouts)) {
      throw new Error('未取得正式题目，请检查表单是否有效、是否已登录。');
    }
    const ids = form.questionLayouts.filter(l => l.type === 'question').map(l => l.id);
    const order = new Map(ids.map((id, i) => [id, i]));
    const questions = Object.entries(form.questionMap)
      .filter(([, q]) => q && !q.baseInfo?.delete && !q.baseInfo?.isHidden)
      .map(([id, q]) => ({
        ...q,
        id: String(q.qid || id),
        wpsType: q.type,
        type:
          q.type === 'input' || q.type === 'telphone'
            ? 'SIMPLE'
            : q.type === 'select' && q.selectInfo?.multiType === 'checkbox'
              ? 'CHECKBOX'
              : q.type === 'select' && q.selectInfo?.multiType === 'radio'
                ? 'SELECT'
                : `UNSUPPORTED:${q.type}`,
        title: clean(q.title || '未命名题目'),
        required: !!q.baseInfo?.need,
        options: (q.selectInfo?.selects || []).map(o => ({
          id: String(o.selectId),
          title: clean(o.val),
          raw: o,
        })),
      }))
      .sort((a, b) => (order.get(a.id) ?? 100000) - (order.get(b.id) ?? 100000));
    return {
      form,
      formId: String(form.tableId || ''),
      questions,
      title: clean(form.name || 'WPS表单'),
      startTime: Number(form.setting?.baseSetting?.startTime || 0),
    };
  }

  function buildAnswers(questions, values, required = new Set()) {
    const answers = {};
    for (const q of questions) {
      if (!supported(q)) {
        throw new Error(`暂不支持“${q.title}”的 ${q.wpsType || q.type} 题型。请在原网页处理。`);
      }
      const v = values[q.id];
      if (v == null || (typeof v === 'string' && !v.trim()) || (Array.isArray(v) && !v.length)) {
        if (q.required || required.has(q.id)) throw new Error(`请预填必填项：${q.title}`);
        continue;
      }
      if (q.type in CHOICE) {
        const selected = Array.isArray(v) ? v : [v];
        if (q.type !== 'CHECKBOX' && selected.length !== 1) throw new Error(`${q.title}只能选一项。`);
        if (new Set(selected).size !== selected.length) throw new Error(`${q.title}存在重复选项。`);
        const opts = selected.map(id => q.options.find(o => o.id === String(id)));
        if (opts.some(o => !o)) throw new Error(`${q.title}选项已变化，请重新选择。`);
        const least = Number(q.selectInfo?.doubleSelectLeastRange || 0);
        const most = Number(q.selectInfo?.doubleSelectMostRange || 0);
        if ((least && opts.length < least) || (most && opts.length > most)) {
          throw new Error(`${q.title}的已选数量不符合要求。`);
        }
        answers[q.id] = {
          type: 'select',
          selectValue: opts.map(o => ({
            val: o.raw?.val ?? o.title,
            addedVal: '',
            selectId: o.id,
          })),
        };
      } else {
        answers[q.id] = { type: 'input', strValue: String(v) };
      }
    }
    if (!Object.keys(answers).length) throw new Error('没有可提交的答案。');
    return answers;
  }

  function commitInfoFor(schema) {
    const config = schema?.form?.setting?.baseSetting?.commitConfig;
    const options = config?.options;
    if (!Array.isArray(options) || options.length !== 1 || !options[0]?.id) {
      throw new Error('未识别到唯一有效的提交按钮选项，请重新识别；多提交按钮请使用原网页。');
    }
    // WPS 原网页单按钮 onClick 写入 answersProperty.commitInfo，optionText 固定为空。
    return { optionId: String(options[0].id), optionText: '' };
  }

  function payloadFor(schema, answers) {
    return {
      answerJson: { answers, answersProperty: { commitInfo: commitInfoFor(schema) } },
      phoneNumber: '',
      editVersion: Number(schema.form.editVersion || 0),
    };
  }

  const isNotStarted = result => Number(result?.code) === NOT_STARTED_CODE;
  function notStartedError(summary) {
    const error = new Error(`表单尚未开始填写（${NOT_STARTED_CODE}）；${summary}`);
    error.notStarted = true;
    return error;
  }

  function readCookie(doc, name) {
    return (
      (doc.cookie || '')
        .split(';')
        .map(s => s.trim())
        .find(s => s.startsWith(`${name}=`))
        ?.slice(name.length + 1) || ''
    );
  }

  function ensureCsrf(doc = document, hostname = location.hostname, random = crypto) {
    // WPS 自己的 csrftoken 请求拦截器也会初始化此 Cookie，并与 API 共享父域。
    // 这不是登录凭据；已有值保持不变，校验值只放在浏览器 Cookie 和本次请求中。
    const domain = { 'f.wps.cn': '.wps.cn', 'f.kdocs.cn': '.kdocs.cn' }[hostname];
    if (!domain) throw new Error('当前域名不支持WPS页面校验。');
    const existing = readCookie(doc, 'csrf');
    const token =
      existing ||
      Array.from(random.getRandomValues(new Uint8Array(16)), b => b.toString(16).padStart(2, '0')).join('');
    doc.cookie = `csrf=${token}; Domain=${domain}; Path=/; SameSite=Lax; Secure`;
    if (readCookie(doc, 'csrf') !== token) {
      throw new Error('浏览器未能保存WPS校验Cookie，请检查本站Cookie设置后重试。');
    }
    return token;
  }

  function fullTime(at) {
    return Number.isFinite(at) && at > 0
      ? new Date(at + 28800000).toISOString().replace('T', ' ').replace('Z', '') + ' +08:00'
      : '未提供';
  }

  function safeDiagnostic(value, secrets = [], limit = 700) {
    let text = String(value ?? '');
    for (const secret of [...new Set(secrets.filter(s => typeof s === 'string' && s.length))].sort(
      (a, b) => b.length - a.length,
    )) {
      if (secret.length >= 3) text = text.split(secret).join('[已隐藏]');
      else {
        text = text.replace(
          new RegExp(`(^|[^\\p{L}\\p{N}])${secret.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}(?=$|[^\\p{L}\\p{N}])`, 'gu'),
          '$1[已隐藏]',
        );
      }
    }
    text = text
      .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, ' ')
      .replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi, ' ')
      .replace(/<[^>]*>/g, ' ')
      .replace(/&(?:nbsp|amp|lt|gt|quot|#39);/g, ' ')
      .replace(/\b(?:https?:\/\/)[^\s<>"']+/gi, url => url.replace(/[?#][\s\S]*/, '?[已隐藏参数]'))
      .replace(
        /(["']?(?:csrfmiddlewaretoken|csrf|token|authorization|cookie|session(?:id)?|password|phoneNumber|strValue|addedVal)["']?\s*[:=]\s*)(?:"[^"\r\n]*"|'[^'\r\n]*'|[^\s,;}]+)/gi,
        '$1[已隐藏]',
      )
      .replace(/\s+/g, ' ')
      .trim();
    return text.length > limit ? text.slice(0, limit) + '…[已截断]' : text;
  }

  function responseDiagnostic(text, secrets = []) {
    let result;
    try {
      result = JSON.parse(text);
    } catch (_) {
      /* 非 JSON 错误页仍需要保留可读原因。 */
    }
    if (result && typeof result === 'object' && !Array.isArray(result)) {
      const parts = [];
      for (const object of [result, result.error, result.result, result.data]) {
        if (!object || typeof object !== 'object' || Array.isArray(object)) continue;
        for (const key of ['code', 'retcode', 'error_code', 'msg', 'message', 'error', 'detail', 'description', 'reason', 'result']) {
          if (['string', 'number'].includes(typeof object[key])) {
            const value = safeDiagnostic(object[key], secrets, 400);
            const line = `${key}=${value}`;
            if (value && !parts.includes(line)) parts.push(line);
          }
        }
      }
      return { result, summary: parts.join('；').slice(0, 1000) || 'JSON响应未提供错误码或文字原因' };
    }
    return { result, summary: safeDiagnostic(text, secrets) || '响应正文为空' };
  }

  function diagnosticSecrets(payload, extra = []) {
    const secrets = [...extra];
    for (const answer of Object.values(payload?.answerJson?.answers || {})) {
      if (typeof answer.strValue === 'string') secrets.push(answer.strValue);
      for (const item of answer.selectValue || []) secrets.push(item.val, item.addedVal);
    }
    if (payload?.phoneNumber) secrets.push(payload.phoneNumber);
    return secrets;
  }

  function validateOpening(target, startTime) {
    if (Number(startTime) > 0 && target < Number(startTime)) {
      throw new Error(
        `计划时间 ${fullTime(target)} 早于表单开放时间 ${fullTime(Number(startTime))}，请勾选“跟随问卷开放时间”或调整时间。`,
      );
    }
  }

  function hasContent(v) {
    return v && (Array.isArray(v) ? v.length > 0 : typeof v === 'object' ? Object.keys(v).length > 0 : true);
  }

  // ---------------------------------------------------------------- 环境判定

  const host = location.hostname;
  const match = location.pathname.match(/^\/ksform\/w\/write\/([A-Za-z0-9_-]+)\/?$/);
  const hasAid = new URLSearchParams(location.search).has('aid');
  const hostOk = host === 'f.wps.cn' || host === 'f.kdocs.cn';

  if (!hostOk) {
    post('unsupported', { reason: '当前页面不是 WPS / 金山文档表单域名' });
    window.__zsyWps = { key: KEY, supported: false };
    return;
  }
  if (!match) {
    post('unsupported', { reason: '请打开表单的填写页（地址形如 /ksform/w/write/xxxx）' });
    window.__zsyWps = { key: KEY, supported: false };
    return;
  }
  if (hasAid) {
    post('unsupported', { reason: '该链接是已提交记录页，请打开表单填写页' });
    window.__zsyWps = { key: KEY, supported: false };
    return;
  }

  const urlId = match[1];
  const API = host === 'f.kdocs.cn' ? 'https://f-api.kdocs.cn' : 'https://f-api.wps.cn';
  const bootAt = Date.now();
  const OWNER = `${Date.now()}-${Math.random().toString(36).slice(2)}`;

  let schema = null;
  let required = new Set();
  let armed = null; // { payload, target, owner }
  let retryStop = false; // 发送中「请求停止」：不撤回已发的请求，但不再继续重试

  // ---------------------------------------------------------------- 读取题目

  function describe() {
    const f = schema.form;
    const setting = f.setting?.baseSetting || {};
    const header = document.querySelector('[class*=timeError]');
    return {
      formId: schema.formId,
      title: schema.title,
      startTime: schema.startTime,
      detectedOpening: openingTime(header?.innerText || header?.textContent || ''),
      checkLogin: !!setting.checkLogin,
      fillLimit: setting.fillLimit || '',
      editVersion: Number(f.editVersion || 0),
      hasToken: !!f.token,
      commitOptionCount: (setting.commitConfig?.options || []).length,
      questions: schema.questions.map(q => ({
        id: q.id,
        wpsType: q.wpsType,
        type: q.type,
        title: q.title,
        required: q.required,
        supported: supported(q),
        least: Number(q.selectInfo?.doubleSelectLeastRange || 0),
        most: Number(q.selectInfo?.doubleSelectMostRange || 0),
        options: q.options.map(o => ({ id: o.id, title: o.title })),
      })),
    };
  }

  async function scan(reqId) {
    try {
      const response = await fetch(`${API}/ksform/api/v3/campaign/${encodeURIComponent(urlId)}`, {
        credentials: 'include',
        cache: 'no-store',
      });
      if (!response.ok) {
        throw new Error(`题目读取失败 HTTP ${response.status}。请检查登录和网络后重新识别。`);
      }
      const json = await response.json();
      if (json.code !== 0) {
        throw new Error(
          `题目读取失败（${json.code}）：${clean(json.msg || json.message || json.result || '请在WPS网页检查权限')}`,
        );
      }
      schema = normalize(json);
      log(`题目接口：GET ${API}/ksform/api/v3/campaign/${urlId}；HTTP ${response.status}；业务码 ${json.code}`);
      log(
        `表单设置：开放 ${fullTime(schema.startTime)}；要求登录 ${
          schema.form.setting?.baseSetting?.checkLogin ? '是（不代表当前已登录）' : '否'
        }；人数限制 ${schema.form.setting?.baseSetting?.fillLimit || '未设置'}`,
      );
      log(
        `页面环境：${host}；联网 ${navigator.onLine ? '是' : '否'}；Cookie开关 ${
          navigator.cookieEnabled ? '开启' : '关闭'
        }；校验Cookie ${readCookie(document, 'csrf') ? '可读取' : '未初始化'}；表单校验值 ${
          schema.form.token ? '已取得' : '缺失'
        }`,
      );
      if (!schema.formId || !schema.questions.length) throw new Error('未识别到表单编号或题目。');
      const commitOptions = schema.form.setting?.baseSetting?.commitConfig?.options || [];
      log(
        `提交按钮配置：${commitOptions.length} 个；optionId=${
          commitOptions.length === 1 && commitOptions[0].id ? String(commitOptions[0].id) : '未取得唯一选项'
        }`,
      );
      required = new Set(schema.questions.filter(q => q.required).map(q => q.id));
      post('schema', { reqId, ok: true, schema: describe() });
    } catch (e) {
      post('schema', { reqId, ok: false, error: e.message });
    }
  }

  let knownOpening = '';
  let openingCheck = false;

  /** 读取页面上的「开始时间」提示并回传给 Flutter。 */
  function detectOpening() {
    const header = document.querySelector('[class*=timeError]');
    const detected = openingTime(header?.innerText || header?.textContent || '');
    if (detected) knownOpening = detected;
    post('opening', { detected });
  }

  // 开放时间提示可能晚于脚本注入才渲染（与原脚本的 MutationObserver 一致）。
  // 页面上出现 [class*=timeError] 节点就再读一次，让「跟随问卷开放时间」自动同步。
  try {
    new MutationObserver(records => {
      if (openingCheck || !records.some(r => {
        const el = r.target.nodeType === 1 ? r.target : r.target.parentElement;
        return (
          el?.closest('[class*=timeError]') ||
          Array.from(r.addedNodes).some(n =>
            n.nodeType === 1 &&
            (n.matches('[class*=timeError]') || n.querySelector('[class*=timeError]')),
          )
        );
      })) return;
      openingCheck = true;
      requestAnimationFrame(() => {
        openingCheck = false;
        const header = document.querySelector('[class*=timeError]');
        const detected = openingTime(header?.innerText || header?.textContent || '');
        // 同一值不必重复回传，避免日志刷屏。
        if (detected && detected !== knownOpening) {
          knownOpening = detected;
          post('opening', { detected });
        }
      });
    }).observe(document.body, { childList: true, subtree: true, characterData: true });
  } catch (_) {
    /* 页面结构异常时忽略，仍有 detectOpening() 兜底 */
  }

  // ---------------------------------------------------------------- 预检

  function verify() {
    if (schema.questions.some(q => !supported(q))) {
      throw new Error('包含暂不支持的题型，请在原网页完成。');
    }
    const f = schema.form;
    const setting = f.setting?.baseSetting || {};
    if (
      f.kind !== 'ksform' ||
      hasContent(f.questionLogicMap) ||
      setting.solitaireConfig?.open ||
      setting.periodConfig?.checkPeriod ||
      setting.presetkeyConfig?.presetkeyGroupId ||
      setting.commitCheckConfig?.isOpen ||
      setting.checkPhone ||
      setting.channel?.isOnlyChannelAccess
    ) {
      throw new Error('此表带考试、接龙、周期、名单、条件、验证码或指定渠道等特殊流程，请在原网页完成。');
    }
    if ((setting.commitConfig?.options || []).length > 1 || setting.commitConfig?.isOnlyPhone || setting.commitConfig?.isOnlyWOA) {
      throw new Error('此表有多提交按钮或客户端限制，请在原网页完成。');
    }
    if (
      schema.questions.some(
        q =>
          q.baseInfo?.isReadonly ||
          q.baseInfo?.isLinkHidden ||
          q.selectInfo?.multiLevel ||
          (q.selectInfo?.addedValType && q.selectInfo.addedValType !== 'none') ||
          q.importInfo?.importTableSelects?.fileId ||
          (q.wpsType === 'telphone' && q.inputInfo?.isCheckPhone),
      )
    ) {
      throw new Error('含只读、条件、联动、其他项、手机验证或动态导入题，请在原网页处理。');
    }
    if (!schema.form.token) throw new Error('未取得WPS表单校验信息，请刷新或重新识别。');
    ensureCsrf();
    commitInfoFor(schema);
  }

  // ---------------------------------------------------------------- 启动（只构造，不发送）

  async function arm(reqId, cfg) {
    try {
      if (!schema) throw new Error('题目尚未识别完成。');
      const target = Number(cfg?.target);
      if (!Number.isFinite(target) || target <= 0) throw new Error('计划时间无效，请重新选择。');
      validateOpening(target, schema.startTime);
      verify();
      const answers = buildAnswers(schema.questions, cfg?.values || {}, required);
      const payload = payloadFor(schema, answers);
      ensureCsrf();
      const interval = Number(cfg?.retryIntervalMs) > 0
        ? Math.floor(Number(cfg.retryIntervalMs))
        : RETRY_INTERVAL_MS;
      armed = { payload, target, owner: OWNER, retryIntervalMs: interval };
      retryStop = false;
      log(`启动检查：计划 ${fullTime(target)}；开放 ${fullTime(schema.startTime)}；答案 ${Object.keys(answers).length} 项（内容隐藏）；未开放重试间隔 ${interval} ms`);
      post('armResult', { reqId, ok: true, answerCount: Object.keys(answers).length, target });
    } catch (e) {
      armed = null;
      post('armResult', { reqId, ok: false, error: e.message });
    }
  }

  function cancel() {
    // 发送中可能已经在重试循环里：不撤回已发出的请求，但请求停止后续重试。
    retryStop = true;
    armed = null;
  }

  // ---------------------------------------------------------------- 发送（只发一次）

  function deviceId() {
    let id = localStorage.getItem('uuid');
    if (!id) {
      const bytes = crypto.getRandomValues(new Uint8Array(16));
      id = btoa(String.fromCharCode(...bytes)).replace(/\//g, '_').replace(/\+/g, '-');
      localStorage.setItem('uuid', id);
    }
    return id;
  }

  async function send(payload, timing, attempt = 1) {
    const csrf = ensureCsrf();
    if (!csrf || !schema?.form.token) throw new Error('WPS页面校验已失效，请核对记录后刷新。');
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 25000);
    const body = JSON.stringify({
      ...payload,
      answerJson: {
        ...payload.answerJson,
        consumeTime: Math.max(0, Math.floor((Date.now() - bootAt) / 1000)),
      },
      token: schema.form.token,
      csrfmiddlewaretoken: csrf,
    });
    const device = deviceId();
    const secrets = diagnosticSecrets(payload, [csrf, schema.form.token, device]);
    const headers = { 'Content-Type': 'application/json', 'Client-Type': 'pc', Deviceid: device, Channel: '' };
    const started = performance.now();
    const requestAt = Date.now();
    timing.requestAt ??= requestAt; // 首次发出时间保留，重试不覆盖
    const detail = attempt <= 1; // 重试期间只记结果行，避免日志刷屏
    try {
      // 在任何日志回传之前启动网络请求。
      const pending = fetch(`${API}/ksform/api/v3/campaign/${encodeURIComponent(urlId)}`, {
        method: 'POST',
        credentials: 'include',
        headers,
        body,
        signal: controller.signal,
      });
      if (detail) {
        log(`请求已发起，比计划时间晚 ${requestAt - timing.target} ms`, 'info');
        log(
          `发送信息：POST ${API}/ksform/api/v3/campaign/${urlId}；JSON；携带浏览器会话；校验值已取得；答案 ${
            Object.keys(payload.answerJson?.answers || {}).length
          } 项（内容隐藏）`,
        );
        log(
          `提交参数检查：answerJson.answersProperty.commitInfo.optionId=${
            payload.answerJson?.answersProperty?.commitInfo?.optionId || '缺失'
          }；optionText为空=${
            payload.answerJson?.answersProperty?.commitInfo?.optionText === '' ? '是' : '否'
          }`,
        );
        log(
          `发送环境：开放 ${fullTime(schema.startTime)}；距开放 ${requestAt - schema.startTime} ms；页面 ${
            document.hidden ? '后台' : '前台'
          }；联网 ${navigator.onLine ? '是' : '否'}`,
        );
      }
      const response = await pending;
      timing.responseAt = Date.now();
      timing.duration = Math.round(performance.now() - started);
      timing.httpStatus = response.status || 200;
      const contentType = response.headers?.get?.('Content-Type') || '响应头未公开';
      // 错误响应也必须读取正文，否则会丢掉服务器原因。
      const text = await response.text();
      const diagnostic = responseDiagnostic(text, secrets);
      const notStarted = isNotStarted(diagnostic.result);
      // 重试期间只保留每次尝试的结果行，不刷掉首轮的关键诊断。
      const fullDetail = detail || !notStarted;
      if (fullDetail) {
        const serverDate = response.headers?.get?.('Date');
        if (serverDate && Number.isFinite(Date.parse(serverDate))) timing.serverDate = Date.parse(serverDate);
        log(`收到响应 HTTP ${timing.httpStatus}，往返 ${timing.duration} ms`);
        log(
          `响应信息：类型 ${safeDiagnostic(contentType, secrets, 120)}；跳转 ${
            response.redirected ? '是' : '否'
          }；最终地址 ${safeDiagnostic(response.url || '未提供', secrets, 180)}`,
        );
        for (const name of ['X-Request-Id', 'X-Trace-Id', 'Request-Id', 'Trace-Id']) {
          const value = response.headers?.get?.(name);
          if (value) log(`请求追踪：${name}=${safeDiagnostic(value, secrets, 180)}`);
        }
      }
      timing.bodyAt = Date.now();
      timing.responseType = safeDiagnostic(contentType, secrets, 120);
      timing.serverSummary = diagnostic.summary;
      if (fullDetail) log(`响应正文：${text.length} 字符；安全摘要：${diagnostic.summary}`, response.ok ? 'info' : 'error');
      if (attempt > 1 || notStarted) {
        const offset = requestAt - timing.target;
        log(
          `第 ${attempt} 次尝试：HTTP ${timing.httpStatus}；业务码 ${diagnostic.result?.code ?? '未知'}${
            notStarted ? '（表单尚未开始填写，未记录）' : ''
          }；往返 ${timing.duration} ms；距计划 ${offset >= 0 ? '+' : ''}${offset} ms`,
          notStarted ? 'error' : 'info',
        );
      }
      const commitRejected = response.status === 403 && diagnostic.result?.code === 13057;
      if (commitRejected) {
        log('WPS明确拒绝：13057 提交选项出错。请重新识别表单并核对提交按钮编号；不会自动重发。', 'error');
      }
      if (!response.ok && !commitRejected) {
        if (fullDetail && response.status === 401) log('诊断提示：HTTP 401，请在WPS原页面核对登录状态。', 'error');
        if (fullDetail && response.status === 403) {
          if (!notStarted) log('诊断提示：HTTP 403；需结合上方服务器摘要判断登录、CSRF、请求签名或访问限制，不能只凭状态码定因。', 'error');
          if (schema.startTime > requestAt) {
            log(`时间检查：本次请求早于开放 ${schema.startTime - requestAt} ms。`, 'error');
          }
        }
        if (notStarted) throw notStartedError(diagnostic.summary);
        throw new Error(`HTTP ${response.status}；${diagnostic.summary}`);
      }
      const result = diagnostic.result;
      if (!result || typeof result !== 'object') throw new Error(`服务器未返回有效JSON；${diagnostic.summary}`);
      timing.resultAt = Date.now();
      if (fullDetail) log(`响应解析完成，状态码 ${result?.code ?? '未知'}`);
      if (Number.isFinite(Number(result?.data?.createdTs)) && Number(result.data.createdTs) > 0) {
        timing.createdAt = Number(result.data.createdTs);
      }
      if (result.code !== 0) {
        for (const key of ['msg', 'message', 'result']) {
          if (typeof result[key] === 'string') result[key] = safeDiagnostic(result[key], secrets);
        }
      }
      return result;
    } catch (e) {
      timing.duration = Math.round(performance.now() - started);
      // 「尚未开始填写」已由尝试结果行记录，不重复记为请求异常。
      if (!e?.notStarted) log(`请求异常：${e.message}，已等待 ${timing.duration} ms`, 'error');
      throw e;
    } finally {
      clearTimeout(timeout);
    }
  }

  async function fire(triggerAt) {
    if (!armed) {
      post('result', { phase: 'unknown', message: '没有待发送的任务（可能已取消或页面已刷新）。', timing: {} });
      return;
    }
    const task = armed;
    armed = null; // 任务已接手：任何后续 fire 调用都不会重复提交
    const timing = { target: task.target, triggerAt: Number(triggerAt) || Date.now() };
    const interval = task.retryIntervalMs > 0 ? task.retryIntervalMs : RETRY_INTERVAL_MS;
    const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
    let attempt = 0;
    let retrying = false;
    try {
      for (;;) {
        if (retrying) {
          await wait(interval);
          if (retryStop) {
            timing.attempts = attempt;
            post('result', {
              phase: 'cancelled',
              message: `已请求停止重试；前 ${attempt} 次提交均未被记录。请核对网页后重新开始。`,
              timing,
            });
            return;
          }
        }
        attempt += 1;
        timing.attempts = attempt;
        let r;
        let notStarted = false;
        try {
          r = await send(task.payload, timing, attempt);
          notStarted = isNotStarted(r);
        } catch (e) {
          if (!e?.notStarted) throw e;
          notStarted = true;
        }
        if (notStarted) {
          if (!retrying) {
            retrying = true;
            log(`表单尚未开始填写，正在每 ${interval} ms 重试，直到提交成功一次……`);
            post('retrying', { interval, attempt });
          }
          continue;
        }
        let phase;
        let message;
        let seq = '';
        if (r?.code === 0 && r.data?.aid != null && String(r.data.aid) !== '') {
          phase = 'success';
          seq = String(r.data.aid);
          message = `WPS已确认提交成功，记录号：${seq}${attempt > 1 ? `（第 ${attempt} 次尝试）` : ''}`;
        } else if (typeof r?.code === 'number' && r.code !== 0) {
          phase = 'rejected';
          message = `WPS拒绝提交（${r.code}）：${clean(r.msg || r.message || r.result || '请查看网页提示')}`;
        } else {
          phase = 'unknown';
          message = '响应没有可确认的记录号。请核对网页记录，不会自动重发。';
        }
        post('result', { phase, message, seq, timing });
        return;
      }
    } catch (e) {
      post('result', {
        phase: 'unknown',
        message: `请求结果未知：${e.message}。请先核对网页记录，不会自动重发。`,
        timing,
      });
    }
  }

  window.__zsyWps = { key: KEY, supported: true, urlId, host, scan, detectOpening, arm, cancel, fire };
  post('ready', { urlId, host });
})();
