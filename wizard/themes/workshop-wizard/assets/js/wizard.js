// The behaviour of the workshop wizard: progress, copying, settings, checklist, worksheet, poll and the
// tracking queue. The pages are complete without it; this script only adds memory and forms.
// Every access to localStorage is guarded: in a private window the wizard works, it only forgets.

const DATA = JSON.parse(document.getElementById('wizard-data').textContent);
const TRACKING = window.WORKSHOP_TRACKING || null;
const KEY = (name) => `${DATA.storageKey}:${name}`;
const FLUSH_EVERY_MS = 10000;
const MAX_BACKOFF_MS = 300000;
const MAX_QUEUE = 1000;
const MAX_BATCH = 100;
const UNIT_KINDS = ['exercise', 'worksheet', 'discussion'];
const pageOpenedAt = Date.now();

// ---------------------------------------------------------------- storage

function load(name, fallback) {
  try {
    const raw = localStorage.getItem(KEY(name));
    return raw === null ? fallback : JSON.parse(raw);
  } catch (e) {
    return fallback;
  }
}

function save(name, value) {
  try {
    localStorage.setItem(KEY(name), JSON.stringify(value));
  } catch (e) { /* private window or full storage: forget silently */ }
}

const $ = (selector, root = document) => root.querySelector(selector);
const $$ = (selector, root = document) => Array.from(root.querySelectorAll(selector));

// ---------------------------------------------------------------- settings

function settings() {
  return Object.assign({ platform: 'local', host: '', token: '', tracking: true }, load('settings', {}));
}

// The settings offer the shared platform only when the workshop allows it (data/workshop.yaml).
function sharedAllowed() {
  return Boolean(document.querySelector('#settings input[name="platform"]'));
}

function currentHost() {
  const s = settings();
  return sharedAllowed() && s.platform === 'shared' && s.host.trim() ? s.host.trim() : 'localhost';
}

function serviceUrl(name, path) {
  const service = DATA.services[name];
  if (!service) return null;
  const host = service.local ? 'localhost' : currentHost();
  let url = `http://${host}:${service.port}${path || service.path || '/'}`;
  const token = settings().token.trim();
  if (service.token && token) url += `#t=${encodeURIComponent(token)}`;
  return url;
}

function applySettings() {
  $$('[data-service]').forEach((link) => {
    const url = serviceUrl(link.dataset.service, link.dataset.path);
    if (url) link.href = url;
  });
  const host = currentHost();
  $$('[data-var="host"]').forEach((el) => { el.textContent = host; });
}

function openSettings() {
  const dialog = $('#settings');
  if (!dialog) return;
  const form = $('form', dialog);
  const s = settings();
  if (sharedAllowed()) {
    form.platform.value = s.platform;
    form.host.value = s.host;
  }
  form.token.value = s.token;
  form.tracking.checked = s.tracking;
  toggleShared(form);
  const status = $('[data-tracking-status]', dialog);
  if (status) {
    status.textContent = !TRACKING
      ? 'No tracking token on this laptop: nothing is sent. ./up.sh asks for one when the workshop is open.'
      : `Token valid until ${new Date(TRACKING.validUntil).toLocaleString()}. Events waiting: ${queue().length}.`;
  }
  dialog.showModal();
}

function toggleShared(form) {
  if (!sharedAllowed()) return;
  const shared = form.platform.value === 'shared';
  $$('[data-shared-only]', form).forEach((el) => { el.hidden = !shared; });
}

function initSettings() {
  const dialog = $('#settings');
  if (!dialog) return;
  const form = $('form', dialog);
  form.addEventListener('change', () => toggleShared(form));
  dialog.addEventListener('close', () => {
    if (dialog.returnValue !== 'save') return;
    save('settings', {
      platform: sharedAllowed() ? form.platform.value : 'local',
      host: sharedAllowed() ? form.host.value.trim() : '',
      token: form.token.value.trim(),
      tracking: form.tracking.checked,
    });
    if (!form.tracking.checked) save('queue', []);
    applySettings();
  });
}

// ---------------------------------------------------------------- theme and menu

function toggleTheme() {
  const root = document.documentElement;
  const dark = root.dataset.theme
    ? root.dataset.theme === 'dark'
    : window.matchMedia('(prefers-color-scheme: dark)').matches;
  root.dataset.theme = dark ? 'light' : 'dark';
  // Raw value, not JSON: the inline script of the page reads it before the first paint.
  try { localStorage.setItem(KEY('theme'), root.dataset.theme); } catch (e) { /* ignore */ }
}

function toggleMenu(button) {
  const open = document.body.classList.toggle('rail-open');
  button.setAttribute('aria-expanded', String(open));
}

// ---------------------------------------------------------------- progress

function unitStates() {
  return load('units', {});
}

function setUnitState(uid, state) {
  const states = unitStates();
  states[uid] = { state, at: new Date().toISOString() };
  save('units', states);
}

function countsTowardsProgress(page) {
  return !page.optional;
}

function renderProgress() {
  const states = unitStates();
  const pages = DATA.pages.filter(countsTowardsProgress);
  const done = pages.filter((p) => states[p.uid]).length;
  const bar = $('[data-progress-bar]');
  const count = $('[data-progress-count]');
  if (bar) bar.style.width = `${pages.length ? (100 * done) / pages.length : 0}%`;
  if (count) count.textContent = `${done} / ${pages.length}`;

  $$('a[data-uid]').forEach((link) => {
    const entry = states[link.dataset.uid];
    if (entry) link.dataset.state = entry.state; else delete link.dataset.state;
    const sr = $('[data-sr-state]', link);
    if (sr) sr.textContent = entry ? ` (${entry.state})` : '';
  });

  const chip = $('[data-state-chip]');
  const own = states[DATA.current];
  if (chip) {
    chip.hidden = !own;
    if (own) {
      chip.dataset.value = own.state;
      chip.textContent = own.state === 'completed' ? '✓ Completed' : 'Bypassed';
    }
  }
}

function nextHref() {
  const next = $('[data-nav="next"]');
  return next ? next.getAttribute('href') : null;
}

function burst(button) {
  if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return Promise.resolve();
  const rect = button.getBoundingClientRect();
  const cx = rect.left + rect.width / 2;
  const cy = rect.top + rect.height / 2;
  const color = getComputedStyle(document.querySelector('.rail-block.is-current-block') || document.body)
    .getPropertyValue('--accent').trim();
  const dots = Array.from({ length: 14 }, (_, i) => {
    const dot = document.createElement('span');
    dot.className = 'burst';
    if (color) dot.style.setProperty('--burst', color);
    dot.style.left = `${cx}px`;
    dot.style.top = `${cy}px`;
    document.body.appendChild(dot);
    const angle = (i / 14) * Math.PI * 2;
    const distance = 40 + Math.random() * 30;
    return dot.animate(
      [{ transform: 'translate(-50%, -50%) scale(1)', opacity: 1 },
        { transform: `translate(calc(-50% + ${Math.cos(angle) * distance}px), calc(-50% + ${Math.sin(angle) * distance}px)) scale(0.3)`, opacity: 0 }],
      { duration: 450, easing: 'cubic-bezier(.2,.8,.3,1)' },
    ).finished.then(() => dot.remove());
  });
  button.classList.add('is-done');
  return Promise.race([Promise.all(dots), new Promise((resolve) => setTimeout(resolve, 500))]);
}

function finishPage(state, button) {
  const uid = DATA.current;
  if (!uid) return;
  const page = DATA.pages.find((p) => p.uid === uid);
  setUnitState(uid, state);
  const isUnit = page && UNIT_KINDS.includes(page.kind);
  if (isUnit) {
    track(state === 'completed' ? 'unit.completed' : 'unit.bypassed', uid,
      { secondsOnPage: Math.round((Date.now() - pageOpenedAt) / 1000) });
  }
  renderProgress();
  flush();
  const href = nextHref();
  const go = () => { if (href) window.location.href = href; };
  if (state === 'completed' && isUnit) burst(button).then(go); else go();
}

// ---------------------------------------------------------------- copying

function copyText(text, button) {
  const done = () => {
    if (!button) return;
    const label = button.textContent;
    button.textContent = 'Copied';
    setTimeout(() => { button.textContent = label; }, 1200);
  };
  if (navigator.clipboard && window.isSecureContext) {
    navigator.clipboard.writeText(text).then(done, () => fallbackCopy(text, done));
  } else {
    fallbackCopy(text, done);
  }
}

function fallbackCopy(text, done) {
  const area = document.createElement('textarea');
  area.value = text;
  area.setAttribute('readonly', '');
  area.style.position = 'fixed';
  area.style.opacity = '0';
  document.body.appendChild(area);
  area.select();
  try { document.execCommand('copy'); done(); } catch (e) { /* the text stays selectable in the page */ }
  area.remove();
}

function copyFrom(container, button) {
  const source = $('[data-copy-source]', container);
  if (!source) return;
  copyText(source.textContent.replace(/\n+$/, ''), button);
  const index = $$('[data-copy-source]').indexOf(source);
  track('command.copied', DATA.current, { unitId: DATA.current, commandIndex: index });
}

// ---------------------------------------------------------------- checklist

function ledger() {
  return load('ledger', {});
}

function ledgerLine(line) {
  return DATA.ledger.find((l) => l.line === line);
}

function formatValue(value, unit) {
  if (value === undefined || value === null || value === '') return '—';
  if (unit === 'ms') return `${value} ms`;
  if (unit === 'rate') return `${value} orders/s`;
  return String(value);
}

function checkLedgerLine(row) {
  const line = Number(row.dataset.ledgerLine);
  const bound = row.dataset.bound;
  const measured = $('input[name="measured"]', row);
  const threshold = $('input[name="threshold"]', row);
  const out = $('[data-ledger-check]', row);
  const m = measured.value === '' ? null : Number(measured.value);
  const t = threshold && threshold.value !== '' ? Number(threshold.value) : null;
  out.className = 'ledger-check';
  out.textContent = '';
  if (threshold) threshold.removeAttribute('aria-invalid');

  if (bound === 'zero' && m !== null && m > 0) {
    out.classList.add('is-error');
    out.textContent = `${m} rows missing or wrong: the gate fails on any of them.`;
  } else if (m !== null && t !== null && (bound === 'max' || bound === 'min')) {
    const tooLow = bound === 'max' && t < m;
    const tooHigh = bound === 'min' && t > m;
    if (tooLow || tooHigh) {
      out.classList.add('is-error');
      threshold.setAttribute('aria-invalid', 'true');
      out.textContent = tooLow
        ? 'The threshold is below the measurement: the gate would fail on a healthy system.'
        : 'The rate is above the knee: every build would fail, and you already know why.';
    } else if (m > 0) {
      const margin = Math.round((Math.abs(t - m) / m) * 100);
      out.classList.add('is-ok');
      out.textContent = bound === 'max' ? `Margin: ${margin} % above the measurement.` : `Margin: ${margin} % below the knee.`;
    }
  }
  return line;
}

function initLedgerForm() {
  const values = ledger();
  $$('[data-ledger-line]').forEach((row) => {
    const line = Number(row.dataset.ledgerLine);
    const saved = values[line] || {};
    $$('input', row).forEach((input) => {
      if (saved[input.name] !== undefined) input.value = saved[input.name];
      input.addEventListener('input', () => {
        const all = ledger();
        all[line] = Object.assign({}, all[line], { [input.name]: input.value });
        save('ledger', all);
        checkLedgerLine(row);
      });
      input.addEventListener('change', () => {
        if (input.name !== 'measured' || input.value === '' || Number.isNaN(Number(input.value))) return;
        track('ledger.recorded', DATA.current, { line, value: Number(input.value), unit: row.dataset.unit });
      });
    });
    checkLedgerLine(row);
  });
}

function renderLedgerTables() {
  const values = ledger();
  $$('[data-ledger-row]').forEach((row) => {
    const line = Number(row.dataset.ledgerRow);
    const meta = ledgerLine(line);
    const saved = values[line] || {};
    const measured = $('[data-ledger-value="measured"]', row);
    if (measured) measured.textContent = formatValue(saved.measured, meta.unit);
    const threshold = $('[data-ledger-value="threshold"]', row);
    if (threshold && (meta.bound === 'max' || meta.bound === 'min')) {
      threshold.textContent = formatValue(saved.threshold, meta.unit);
    }
  });
}

function ledgerMarkdown() {
  const values = ledger();
  const rows = DATA.ledger.map((l) => {
    const v = values[l.line] || {};
    const threshold = l.bound === 'zero' ? '0' : l.bound === 'none' ? 'counts only' : formatValue(v.threshold, l.unit);
    return `| ${l.line} | ${l.signal} | ${formatValue(v.measured, l.unit)} | ${threshold} | ${l.scenario} | ${l.key ? `\`${l.key}\`` : l.caps ? `\`${l.caps}\` stays below` : '—'} |`;
  });
  return ['# The gate checklist', '', '| # | Signal | Measured | Threshold | Asserted by | Key in `gate.env` |',
    '|---|---|---|---|---|---|', ...rows, ''].join('\n');
}

function gateEnvValue(meta, threshold) {
  return meta.unit === 'ms' ? `${threshold}ms` : String(threshold);
}

// One minion per order, and a campaign accepts at most this many minions (scenarios/qalipsis.yml).
const MAX_ORDERS_PER_CAMPAIGN = 30000;

function durationSeconds(value) {
  const match = /^(\d+)(ms|s|m)$/.exec(value.trim());
  if (!match) return null;
  const amount = Number(match[1]);
  return match[2] === 'ms' ? amount / 1000 : match[2] === 'm' ? amount * 60 : amount;
}

// Shortens workshop.duration when the rate of the checklist would need more orders than a campaign accepts.
function fitDuration(text) {
  const rate = Number((/^workshop\.rate=(\d+)$/m.exec(text) || [])[1]);
  const duration = /^workshop\.duration=(.*)$/m.exec(text);
  const seconds = duration && durationSeconds(duration[1]);
  if (!rate || !seconds || rate * seconds <= MAX_ORDERS_PER_CAMPAIGN) return text;
  const fitted = Math.floor(MAX_ORDERS_PER_CAMPAIGN / rate);
  return text.replace(/^workshop\.duration=.*$/m,
    `# ${rate} orders/s for ${duration[1]} is more than ${MAX_ORDERS_PER_CAMPAIGN} orders: shortened.\nworkshop.duration=${fitted}s`);
}

// The gate.env of the repository, with the thresholds of the checklist in place of its values.
function gateEnvFrom(original) {
  const values = ledger();
  const replaced = [];
  const text = original.split('\n').map((lineText) => {
    const match = /^([\w.-]+)=(.*)$/.exec(lineText);
    if (!match) return lineText;
    const meta = DATA.ledger.find((l) => l.key === match[1]);
    const threshold = meta && values[meta.line] && values[meta.line].threshold;
    if (!meta || threshold === undefined || threshold === '') return lineText;
    replaced.push(meta.line);
    return `${match[1]}=${gateEnvValue(meta, threshold)}`;
  }).join('\n');
  return { text: fitDuration(text), replaced };
}

// A setting that must stay below a threshold of the checklist, such as the rate below the knee: a warning, never a change.
function capWarnings(text) {
  const values = ledger();
  return DATA.ledger.filter((l) => l.caps).flatMap((l) => {
    const limit = Number(values[l.line] && values[l.line].threshold);
    const setting = Number((new RegExp(`^${l.caps.replace(/\./g, '\\.')}=(\\d+)$`, 'm').exec(text) || [])[1]);
    return limit && setting > limit
      ? [`${l.caps}=${setting} is above the threshold of line ${l.line} (${limit}): lower it in gate.env, then measure lines 1 to 3 again at that rate.`]
      : [];
  });
}

function renderGateEnv() {
  $$('[data-gate-env]').forEach((box) => {
    const code = $('[data-copy-source]', box);
    if (!code.dataset.original) code.dataset.original = code.textContent;
    const { text, replaced } = gateEnvFrom(code.dataset.original);
    code.textContent = text;
    const status = box.parentElement.querySelector('[data-gate-env-status]');
    if (status) {
      status.textContent = replaced.length
        ? `From your checklist: ${replaced.sort((a, b) => a - b).map((line) => `${DATA.ledger.find((l) => l.line === line).key} (checklist line ${line})`).join(', ')}. The other settings keep the values of the repository.`
        : 'No threshold in your checklist yet: this is the gate.env of the repository.';
      const capped = capWarnings(text);
      if (capped.length) status.textContent += ` ${capped.join(' ')}`;
    }
  });
}

function download(name, text, type) {
  const url = URL.createObjectURL(new Blob([text], { type }));
  const link = document.createElement('a');
  link.href = url;
  link.download = name;
  document.body.appendChild(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

// ---------------------------------------------------------------- worksheet

const SENTENCE_FIELDS = [
  ['The pipeline stage ', 'stage'], [' fails when ', 'gsignal'], [' is above ', 'threshold'],
  [', measured by ', 'scenario'], [', because ', 'because'], ['.', null],
];

// Section 2 starts with MIN_STEPS rows; "Add a step" adds more, and the count is kept with the answers.
const MIN_STEPS = 3;
const MAX_STEPS = 12;

function stepCount(values) {
  return Math.min(MAX_STEPS, Math.max(MIN_STEPS, Number(values.steps) || MIN_STEPS));
}

function worksheet(name) {
  return load(`worksheet-${name}`, {});
}

function renderSentence(target, values) {
  target.textContent = '';
  SENTENCE_FIELDS.forEach(([text, field]) => {
    target.appendChild(document.createTextNode(text));
    if (!field) return;
    const span = document.createElement('span');
    const value = (values[field] || '').trim();
    span.textContent = value || '…';
    if (!value) span.className = 'blank';
    target.appendChild(span);
  });
}

function sentenceText(values) {
  return SENTENCE_FIELDS.map(([text, field]) => text + (field ? (values[field] || '…').trim() : '')).join('');
}

function worksheetMarkdown(values) {
  const v = (name) => (values[name] || '').trim() || '—';
  const rows = Array.from({ length: stepCount(values) }, (_, index) => index + 1).map((i) => `| ${v(`step${i}`)} | ${v(`waits${i}`)} |`);
  return ['# Your own architecture', '', '## 1. The path of one request', '', v('path'), '',
    '## 2. Where the answer is sent before the work is done', '', '| Step that answers before the work is done | What waits behind it |',
    '|---|---|', ...rows, '', '## 3. The blind spot', '', `- Step: ${v('blindspot')}`, `- Signal: ${v('signal')}`,
    `- Where it lives today: ${v('where')}`, '', '## 4. The gate sentence', '', `> ${sentenceText(values)}`, ''].join('\n');
}

// A new row of section 2, copied from the last one, with the number of the step in its names and labels.
function appendStepRow(tbody) {
  const number = tbody.children.length + 1;
  const row = tbody.lastElementChild.cloneNode(true);
  $$('[name]', row).forEach((el) => {
    el.name = el.name.replace(/\d+$/, number);
    el.value = '';
    if (el.dataset.more) el.placeholder = el.dataset.more;
    el.setAttribute('aria-label', el.getAttribute('aria-label').replace(/\d+/, number));
  });
  tbody.appendChild(row);
  return row;
}

function updateAddStep(form) {
  const button = $('[data-action="add-step"]', form);
  const tbody = $('[data-ws-steps]', form);
  if (button && tbody) button.disabled = tbody.children.length >= MAX_STEPS;
}

function addStep(form) {
  const tbody = $('[data-ws-steps]', form);
  if (!tbody || tbody.children.length >= MAX_STEPS) return;
  const row = appendStepRow(tbody);
  const name = form.dataset.worksheet;
  save(`worksheet-${name}`, { ...worksheet(name), steps: tbody.children.length });
  updateAddStep(form);
  $('input', row).focus();
}

function initWorksheets() {
  $$('form[data-worksheet]').forEach((form) => {
    const name = form.dataset.worksheet;
    const values = worksheet(name);
    const tbody = $('[data-ws-steps]', form);
    while (tbody && tbody.children.length < stepCount(values)) appendStepRow(tbody);
    updateAddStep(form);
    Array.from(form.elements).forEach((el) => {
      if (el.name && values[el.name] !== undefined) el.value = values[el.name];
    });
    // Listened on the form, so the rows added later are saved too.
    form.addEventListener('input', (event) => {
      const el = event.target;
      if (!el.name) return;
      save(`worksheet-${name}`, { ...worksheet(name), [el.name]: el.value });
      renderSentences();
    });
    form.addEventListener('submit', (event) => event.preventDefault());
  });
  renderSentences();
}

function renderSentences() {
  $$('[data-worksheet-sentence]').forEach((target) => {
    const values = worksheet(target.dataset.worksheetSentence);
    const filled = SENTENCE_FIELDS.some(([, field]) => field && (values[field] || '').trim());
    if (filled || target.closest('form')) renderSentence(target, values);
  });
}

// ---------------------------------------------------------------- take home

// Everything the attendee produced, in one Markdown file: the gate sentence and the worksheet, the checklist,
// and the gate.env built from it. Written from what this browser kept; nothing is fetched.
function takeHomeMarkdown(source) {
  const title = source.dataset.title || 'Workshop';
  const date = new Date().toISOString().slice(0, 10);
  const sheet = worksheet('architecture');
  const filled = Object.values(sheet).some((v) => String(v).trim());
  const gateEnv = gateEnvFrom($('template', source).content.textContent).text.trim();
  return [
    `# ${title}: what I take home`, '', `Exported from the workshop wizard on ${date}.`, '',
    '## My gate sentence', '', filled ? `> ${sentenceText(sheet)}` : '_The worksheet of block 4 is empty._', '',
    ledgerMarkdown().replace(/^# /, '## '),
    '## My gate.env', '', '```properties', gateEnv, '```', '',
    filled ? worksheetMarkdown(sheet).replace(/^#/gm, '##') : '',
  ].join('\n');
}

// ---------------------------------------------------------------- poll

function pollAnswers() {
  return load('poll', { answers: {}, sent: false });
}

function initPoll() {
  const form = $('form[data-poll]');
  if (!form) return;
  const stored = pollAnswers();
  const bypassed = Object.values(unitStates()).some((s) => s.state === 'bypassed');
  $$('[data-only-when-bypassed]', form).forEach((q) => { q.hidden = !bypassed; });

  $$('[data-question]', form).forEach((q) => {
    const value = stored.answers[q.dataset.question];
    if (value === undefined) return;
    $$('input, textarea', q).forEach((input) => {
      if (input.type === 'radio') input.checked = String(value) === input.value;
      else if (input.type === 'checkbox') input.checked = Array.isArray(value) && value.includes(input.value);
      else input.value = value;
    });
  });
  if (stored.sent) $('[data-poll-thanks]').hidden = false;

  form.addEventListener('submit', (event) => {
    event.preventDefault();
    const answers = {};
    $$('[data-question]', form).forEach((q) => {
      if (q.hidden) return;
      const code = q.dataset.question;
      const type = q.dataset.type;
      if (type === 'multi') {
        const values = $$('input:checked', q).map((i) => i.value);
        if (values.length) answers[code] = values;
      } else if (type === 'text') {
        const text = $('textarea', q).value.trim();
        if (text) answers[code] = text;
      } else {
        const checked = $('input:checked', q);
        if (checked) answers[code] = type === 'rating' ? Number(checked.value) : checked.value;
      }
    });
    save('poll', { answers, sent: true, pending: true });
    setUnitState('poll', 'completed');
    renderProgress();
    const thanks = $('[data-poll-thanks]');
    thanks.hidden = false;
    thanks.scrollIntoView({ behavior: 'smooth', block: 'center' });
    const status = $('[data-poll-status]', form);
    if (status) status.textContent = 'Saved. Change any answer and send again until the poll closes.';
    flush();
  });
}

// ---------------------------------------------------------------- tracking

function trackingOn() {
  return Boolean(TRACKING && TRACKING.token && settings().tracking);
}

function queue() {
  return load('queue', []);
}

function uuid() {
  if (window.crypto && crypto.randomUUID) return crypto.randomUUID();
  return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => {
    const r = (Math.random() * 16) | 0;
    return (c === 'x' ? r : (r & 0x3) | 0x8).toString(16);
  });
}

function track(type, unitId, attributes) {
  if (!trackingOn()) return;
  const events = queue();
  const event = { id: uuid(), type, at: new Date().toISOString() };
  if (unitId) event.unitId = unitId;
  if (attributes && Object.keys(attributes).length) event.attributes = attributes;
  events.push(event);
  save('queue', events.slice(-MAX_QUEUE));
}

let sending = false;

function backoff() {
  return load('backoff', { until: 0, delay: 0 });
}

function failed() {
  const previous = backoff().delay;
  const delay = Math.min(MAX_BACKOFF_MS, previous ? previous * 2 : FLUSH_EVERY_MS);
  save('backoff', { until: Date.now() + delay, delay });
}

function send(url, method, body, keepalive) {
  return fetch(url, {
    method,
    keepalive,
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${TRACKING.token}` },
    body: JSON.stringify(body),
  });
}

async function flush(keepalive = false) {
  if (!trackingOn() || sending || Date.now() < backoff().until) return;
  sending = true;
  try {
    const events = queue();
    if (events.length) {
      const batch = events.slice(0, MAX_BATCH);
      const response = await send(TRACKING.eventsUrl, 'POST',
        { wizardVersion: DATA.version, sentAt: new Date().toISOString(), events: batch }, keepalive);
      if (response.status === 410) {
        save('queue', []);
      } else if (response.status === 202 || response.ok) {
        const sent = new Set(batch.map((e) => e.id));
        save('queue', queue().filter((e) => !sent.has(e.id)));
        save('backoff', { until: 0, delay: 0 });
      } else if (response.status === 422) {
        // One invalid event would block the queue forever: drop the batch, keep the rest.
        save('queue', queue().slice(batch.length));
      } else {
        failed();
      }
    }
    const poll = pollAnswers();
    if (poll.pending && TRACKING.pollUrl) {
      const response = await send(TRACKING.pollUrl, 'PUT', { answers: poll.answers }, keepalive);
      if (response.ok || response.status === 410 || response.status === 422) save('poll', Object.assign(poll, { pending: false }));
      else failed();
    }
  } catch (e) {
    failed();
  } finally {
    sending = false;
  }
}

function initTracking() {
  if (!trackingOn()) return;
  try {
    if (!sessionStorage.getItem(KEY('session'))) {
      sessionStorage.setItem(KEY('session'), '1');
      track('wizard.opened', null, { locale: navigator.language || 'en' });
    }
  } catch (e) { /* no session storage: no wizard.opened */ }
  if (DATA.current) track('page.viewed', DATA.current, { unitId: DATA.current });
  flush();
  setInterval(flush, FLUSH_EVERY_MS);
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden') flush(true);
  });
  window.addEventListener('pagehide', () => flush(true));
}

// ---------------------------------------------------------------- events

function onClick(event) {
  const target = event.target.closest('[data-action]');
  if (!target) return;
  const action = target.dataset.action;
  switch (action) {
    case 'complete': finishPage('completed', target); break;
    case 'bypass': finishPage('bypassed', target); break;
    case 'copy': copyFrom(target.closest('.cmd'), target); break;
    case 'settings': openSettings(); break;
    case 'theme': toggleTheme(); break;
    case 'menu': toggleMenu(target); break;
    case 'export-ledger': download('gate-checklist.md', ledgerMarkdown(), 'text/markdown'); break;
    case 'download-gate-env': download('gate.env', $('[data-copy-source]', target.closest('[data-gate-env]')).textContent, 'text/plain'); break;
    case 'copy-sentence': copyText(sentenceText(worksheet(target.closest('form').dataset.worksheet)), target); break;
    case 'export-all': {
      const source = target.closest('[data-take-home]');
      download(source.dataset.file || 'workshop.md', takeHomeMarkdown(source), 'text/markdown');
      break;
    }
    case 'add-step': addStep(target.closest('form')); break;
    case 'export-worksheet': download('architecture.md', worksheetMarkdown(worksheet(target.closest('form').dataset.worksheet)), 'text/markdown'); break;
    case 'reset-progress':
      if (window.confirm('Forget the progress, the checklist, the worksheet and the poll answers kept in this browser?')) {
        ['units', 'ledger', 'poll', 'queue', 'worksheet-architecture'].forEach((name) => save(name, name === 'queue' ? [] : {}));
        window.location.reload();
      }
      break;
    default:
  }
}

function typing(event) {
  const el = event.target;
  return el.isContentEditable || ['INPUT', 'TEXTAREA', 'SELECT'].includes(el.tagName);
}

function onKey(event) {
  if (event.defaultPrevented || event.altKey || event.ctrlKey || event.metaKey || typing(event)) return;
  if ($('dialog[open]')) return;
  if (event.key === 'ArrowLeft' || event.key === 'ArrowRight') {
    const link = $(`[data-nav="${event.key === 'ArrowLeft' ? 'prev' : 'next'}"]`);
    if (link) window.location.href = link.getAttribute('href');
  } else if (event.key === 'c') {
    const section = document.activeElement && document.activeElement.closest ? document.activeElement.closest('.sec') : null;
    const cmd = $('.cmd', section || document);
    if (cmd) copyFrom(cmd, $('[data-action="copy"]', cmd));
  }
}

function init() {
  applySettings();
  renderProgress();
  renderLedgerTables();
  renderGateEnv();
  initLedgerForm();
  initWorksheets();
  initPoll();
  initSettings();
  initTracking();
  document.addEventListener('click', onClick);
  document.addEventListener('keydown', onKey);
  $$('details[data-stuck]').forEach((details) => details.addEventListener('toggle', () => {
    if (details.open) track('stuck.opened', DATA.current, { unitId: DATA.current });
  }));
  const current = $('.rail-item.is-current');
  if (current) current.scrollIntoView({ block: 'nearest' });
}

init();
