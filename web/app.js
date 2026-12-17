/*  web/app.js — клиент браузерной версии Гомоку.
    Общается с локальным сервером SWI-Prolog по JSON API (/api/...).
*/

'use strict';

const NS = 'http://www.w3.org/2000/svg';
const LEVEL_NAMES = {1: 'новичок', 2: 'средний', 3: 'сложный'};
const MODE_NAMES = {
  human_vs_ai: 'человек против компьютера',
  human_human: 'два игрока',
  ai_vs_ai: 'компьютер против компьютера',
};
const AI_DELAY_MS = 480;

const S = {
  data: null,
  busy: false,
  busyKind: '',        // 'move' | 'ai' | 'hint' | 'new' | 'undo' | 'level'
  hint: null,          // {r, c} — 1-based
  autoPlay: true,
  timer: null,
  builtSize: 0,
  cells: [],           // cells[r-1][c-1] = button
  winSet: null,        // Set("r,c") — подсветка победной линии
  toastTimer: null,
};

const $ = (id) => document.getElementById(id);
const boardEl = $('board');

// ---------------------------------------------------------------------------
//  Утилиты
// ---------------------------------------------------------------------------

function colLetter(c) {
  return String.fromCharCode(64 + c);          // 1 -> A, 15 -> O
}

function coordStr(r, c) {
  return colLetter(c) + r;
}

function stoneColor(player) {
  return player === 'x' ? 'black' : 'white';
}

function playerTitle(p) {
  return p === 'x' ? 'X (крестики)' : 'O (нолики)';
}

async function apiGet(path) {
  const resp = await fetch(path, {cache: 'no-store'});
  const data = await resp.json().catch(() => ({}));
  if (!resp.ok) throw new Error(data.error || `Ошибка ${resp.status}`);
  return data;
}

async function apiPost(path, body) {
  const resp = await fetch(path, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify(body || {}),
  });
  const data = await resp.json().catch(() => ({error: 'Некорректный ответ сервера'}));
  if (!resp.ok) throw new Error(data.error || `Ошибка ${resp.status}`);
  return data;
}

function showToast(msg, kind = 'info') {
  const t = $('toast');
  t.textContent = msg;
  t.className = `toast show ${kind}`;
  clearTimeout(S.toastTimer);
  S.toastTimer = setTimeout(() => { t.className = 'toast'; }, 3400);
}

function clearHint() {
  S.hint = null;
}

// ---------------------------------------------------------------------------
//  Построение доски
// ---------------------------------------------------------------------------

function starPoints(n) {
  // Пять ориентиров (хоси): 4 угла + центр, в координатах линий 0..n-1.
  let lo, mid;
  if (n === 9) { lo = 2; mid = 4; }
  else if (n === 11) { lo = 2; mid = 5; }
  else if (n === 13) { lo = 3; mid = 6; }
  else { lo = 3; mid = 7; }
  const hi = n - 1 - lo;
  return [[lo, lo], [lo, hi], [hi, lo], [hi, hi], [mid, mid]];
}

function svgNode(name, attrs) {
  const node = document.createElementNS(NS, name);
  for (const [k, v] of Object.entries(attrs)) node.setAttribute(k, v);
  return node;
}

function buildBoard(n) {
  boardEl.innerHTML = '';
  boardEl.style.setProperty('--n', n);

  // Геометрия: поле с отступом, в котором помещаются крайние камни и подписи.
  // inset — отступ поля от края доски в % доски, coordOff — сдвиг подписей
  // за пределы поля (в % поля, отрицательный).
  const inset = (4.5 + 47 / (n - 1)) / (1 + 0.94 / (n - 1));
  const fieldSize = 100 - 2 * inset;
  const coordOff = -((inset - 2.5) / fieldSize) * 100;

  const field = document.createElement('div');
  field.className = 'board-field';
  field.style.inset = `${inset}%`;
  field.style.setProperty('--coord-off', `${coordOff}%`);

  // Сетка линий и звёзды
  const svg = svgNode('svg', {
    class: 'grid-lines',
    viewBox: `0 0 ${n - 1} ${n - 1}`,
    preserveAspectRatio: 'none',
  });
  for (let i = 0; i < n; i++) {
    svg.appendChild(svgNode('line', {x1: 0, y1: i, x2: n - 1, y2: i}));
    svg.appendChild(svgNode('line', {x1: i, y1: 0, x2: i, y2: n - 1}));
  }
  for (const [sr, sc] of starPoints(n)) {
    svg.appendChild(svgNode('circle', {cx: sc, cy: sr, r: 0.085, class: 'star'}));
  }
  field.appendChild(svg);

  const stepPct = 100 / (n - 1);
  const cellPct = stepPct * 0.94;

  // Координаты по краям
  for (let c = 1; c <= n; c++) {
    const s = document.createElement('span');
    s.className = 'coord coord-col';
    s.textContent = colLetter(c);
    s.style.left = `${(c - 1) * stepPct}%`;
    field.appendChild(s);
  }
  for (let r = 1; r <= n; r++) {
    const s = document.createElement('span');
    s.className = 'coord coord-row';
    s.textContent = String(r);
    s.style.top = `${(r - 1) * stepPct}%`;
    field.appendChild(s);
  }

  // Клетки-пересечения
  S.cells = Array.from({length: n}, () => new Array(n));
  for (let r = 1; r <= n; r++) {
    for (let c = 1; c <= n; c++) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'cell';
      b.dataset.r = r;
      b.dataset.c = c;
      b.style.left = `${(c - 1) * stepPct}%`;
      b.style.top = `${(r - 1) * stepPct}%`;
      b.style.width = `${cellPct}%`;
      b.setAttribute('aria-label', `Клетка ${coordStr(r, c)}`);
      const stone = document.createElement('span');
      stone.className = 'stone';
      b.appendChild(stone);
      field.appendChild(b);
      S.cells[r - 1][c - 1] = b;
    }
  }

  boardEl.appendChild(field);
  S.builtSize = n;
  S.winSet = null;
}

// ---------------------------------------------------------------------------
//  Поиск победной линии на клиенте (только для подсветки)
// ---------------------------------------------------------------------------

function findWinningCells(board, winner) {
  const n = board.length;
  const dirs = [[0, 1], [1, 0], [1, 1], [1, -1]];
  const set = new Set();
  for (let r = 0; r < n; r++) {
    for (let c = 0; c < n; c++) {
      if (board[r][c] !== winner) continue;
      for (const [dr, dc] of dirs) {
        const pr = r - dr, pc = c - dc;
        if (pr >= 0 && pr < n && pc >= 0 && pc < n && board[pr][pc] === winner) continue;
        const cells = [];
        let rr = r, cc = c;
        while (rr >= 0 && rr < n && cc >= 0 && cc < n && board[rr][cc] === winner) {
          cells.push([rr, cc]);
          rr += dr;
          cc += dc;
        }
        if (cells.length >= 5) {
          for (const [a, b] of cells) set.add(`${a + 1},${b + 1}`);
        }
      }
    }
  }
  return set;
}

// ---------------------------------------------------------------------------
//  Отрисовка состояния
// ---------------------------------------------------------------------------

function syncControls() {
  const d = S.data;
  if (!d) return;
  $('modeSel').value = d.mode;
  $('sizeSel').value = String(d.size);
  $('levelSel').value = String(d.level);
}

function renderStatus(d, over) {
  const mode = d.mode;
  const turn = d.turn;
  const card = $('statusCard');
  card.className = 'card status-card';

  const thinking = S.busy && (S.busyKind === 'move' || S.busyKind === 'ai');
  const hinting = S.busy && S.busyKind === 'hint';

  let main = '';
  let sub = '';
  let stonePlayer = turn;
  let showStone = true;

  if (d.status === 'win') {
    stonePlayer = d.winner;
    if (mode === 'human_vs_ai') {
      if (d.winner === 'x') {
        main = 'Вы победили!';
        sub = 'Линия из пяти — компьютер повержен.';
        card.classList.add('win');
      } else {
        main = 'Победил компьютер';
        sub = 'Линия из пяти — в этот раз сильнее оказался AI.';
        card.classList.add('lose');
      }
    } else if (mode === 'human_human') {
      main = `Победа: ${playerTitle(d.winner)}`;
      sub = 'Линия из пяти — партия завершена.';
      card.classList.add('win');
    } else {
      main = `Победа: ${playerTitle(d.winner)}`;
      sub = 'Компьютер против компьютера — партия завершена.';
      card.classList.add('win');
    }
  } else if (d.status === 'draw') {
    main = 'Ничья';
    sub = 'Доска заполнена, линии из пяти нет.';
    showStone = false;
    card.classList.add('draw');
  } else if (hinting) {
    main = 'Ищу подсказку…';
    sub = 'AI оценивает позицию и выбирает лучший ход.';
    card.classList.add('thinking');
  } else if (thinking && mode === 'human_vs_ai') {
    main = 'Компьютер думает…';
    sub = `Уровень ${d.level} — ${LEVEL_NAMES[d.level]}: перебор вариантов с альфа-бета отсечением.`;
    stonePlayer = 'o';
    card.classList.add('thinking');
  } else if (thinking && mode === 'ai_vs_ai') {
    main = `Компьютер думает: ${playerTitle(turn)}…`;
    sub = 'Автоигра: компьютер играет сам с собой.';
    card.classList.add('thinking');
  } else if (mode === 'human_vs_ai') {
    if (turn === 'x') {
      main = 'Ваш ход';
      sub = 'Вы играете чёрными камнями (X). Кликните по пустой клетке.';
    } else {
      main = 'Ход компьютера';
      sub = 'Компьютер сейчас должен сделать ход.';
    }
  } else if (mode === 'human_human') {
    main = `Ход: ${playerTitle(turn)}`;
    sub = turn === 'x'
      ? 'Ходят крестики (чёрные камни).'
      : 'Ходят нолики (белые камни).';
  } else if (S.autoPlay) {
    main = `Ход компьютера: ${playerTitle(turn)}`;
    sub = 'Автоигра: компьютер играет сам с собой.';
  } else {
    main = 'Пауза';
    sub = 'Нажмите «Продолжить», чтобы компьютер продолжил партию.';
  }

  $('statusMain').textContent = main;
  $('statusSub').textContent = sub;

  const ts = $('turnStone');
  ts.className = 'turn-stone';
  ts.classList.add(showStone ? stoneColor(stonePlayer) : 'empty');

  // Блок с результатом последнего хода компьютера
  const aiBox = $('aiInfo');
  aiBox.innerHTML = '';
  if (d.ai && typeof d.ai === 'object') {
    aiBox.hidden = false;
    const title = document.createElement('span');
    title.className = 'ai-title';
    title.textContent = `Ход компьютера: ${coordStr(d.ai.r, d.ai.c)}`;
    const stats = document.createElement('span');
    stats.className = 'ai-stats';
    stats.textContent = `${d.ai.ms} мс · ${d.ai.nodes} узлов`;
    aiBox.append(title, stats);
  } else {
    aiBox.hidden = true;
  }
}

function renderMoves(d) {
  const list = $('movesList');
  const empty = $('emptyLog');
  list.innerHTML = '';

  d.moves.forEach((m, i) => {
    const li = document.createElement('li');
    li.className = 'move-item';

    const num = document.createElement('span');
    num.className = 'move-num';
    num.textContent = `${i + 1}.`;

    const dot = document.createElement('i');
    dot.className = `mini-stone ${stoneColor(m.player)}`;

    const who = document.createElement('span');
    who.className = 'move-who';
    who.textContent = m.player.toUpperCase();

    const crd = document.createElement('span');
    crd.className = 'move-coord';
    crd.textContent = coordStr(m.r, m.c);

    li.append(num, dot, who, crd);

    const isLast = i === d.moves.length - 1;
    if (isLast && d.ai && d.ai.r === m.r && d.ai.c === m.c && d.ai.player === m.player) {
      const tm = document.createElement('span');
      tm.className = 'move-time';
      tm.textContent = `${d.ai.ms} мс · ${d.ai.nodes} узл.`;
      li.append(tm);
    }
    list.appendChild(li);
  });

  const hasMoves = d.moves.length > 0;
  list.hidden = !hasMoves;
  empty.hidden = hasMoves;
  if (hasMoves) list.scrollTop = list.scrollHeight;
}

function render() {
  const d = S.data;
  if (!d) return;

  if (S.builtSize !== d.size) buildBoard(d.size);

  const over = d.status !== 'playing';
  const mode = d.mode;
  const turn = d.turn;
  const humanTurn = mode === 'human_human' || (mode === 'human_vs_ai' && turn === 'x');
  const canClick = !S.busy && !over && humanTurn && mode !== 'ai_vs_ai';

  if (over && d.status === 'win') S.winSet = findWinningCells(d.board, d.winner);
  else S.winSet = null;

  boardEl.className = 'board';
  boardEl.classList.add(`turn-${turn}`);
  if (over) boardEl.classList.add('over');
  if (mode === 'ai_vs_ai') boardEl.classList.add('mode-ai');
  if (S.busy && (S.busyKind === 'move' || S.busyKind === 'ai')) boardEl.classList.add('thinking');
  if (mode === 'ai_vs_ai' && S.autoPlay && !over && !S.busy) boardEl.classList.add('thinking');
  if (canClick) boardEl.classList.add('clickable');

  // Клетки и камни
  const last = Array.isArray(d.last) && d.last.length === 2 ? d.last : null;
  for (let r = 1; r <= d.size; r++) {
    for (let c = 1; c <= d.size; c++) {
      const cell = S.cells[r - 1][c - 1];
      const stone = cell.firstChild;
      const v = d.board[r - 1][c - 1];
      const isLast = !!last && last[0] === r && last[1] === c;
      const isHint = !!S.hint && S.hint.r === r && S.hint.c === c;
      const isWin = !!S.winSet && S.winSet.has(`${r},${c}`);

      if (v === 'x' || v === 'o') {
        let cls = `stone ${stoneColor(v)}`;
        if (isLast) cls += ' last';
        if (isWin) cls += ' win';
        stone.className = cls;
        cell.classList.add('occupied');
        cell.disabled = true;
      } else {
        stone.className = `stone ghost ${stoneColor(turn)}`;
        cell.classList.remove('occupied');
        cell.disabled = false;
      }
      cell.classList.toggle('hint', isHint);
    }
  }

  // Подпись под доской
  $('metaMode').textContent = MODE_NAMES[mode] || mode;
  $('metaSize').textContent = `доска ${d.size}×${d.size}`;
  $('metaLevel').textContent = `уровень ${d.level} — ${LEVEL_NAMES[d.level]}`;
  $('metaStones').textContent = `камней: ${d.stones}`;

  renderStatus(d, over);
  renderMoves(d);

  // Кнопки и переключатели
  $('modeSel').disabled = S.busy;
  $('sizeSel').disabled = S.busy;
  $('levelSel').disabled = S.busy;
  $('newBtn').disabled = S.busy;
  $('undoBtn').disabled = S.busy || !d.undoable;
  $('hintBtn').disabled = S.busy || over || mode === 'ai_vs_ai' || !humanTurn;

  const autoBtn = $('autoBtn');
  const showAuto = mode === 'ai_vs_ai' && !over;
  autoBtn.hidden = !showAuto;
  autoBtn.textContent = S.autoPlay ? '⏸ Пауза' : '▶ Продолжить';
  autoBtn.disabled = S.busy;

  scheduleAuto();
}

// ---------------------------------------------------------------------------
//  Действия пользователя
// ---------------------------------------------------------------------------

function scheduleAuto() {
  clearTimeout(S.timer);
  S.timer = null;
  const d = S.data;
  if (!d) return;
  if (d.mode !== 'ai_vs_ai' || d.status !== 'playing' || !S.autoPlay || S.busy) return;
  S.timer = setTimeout(aiStep, AI_DELAY_MS);
}

async function runBusy(kind, request) {
  if (S.busy) return;
  clearTimeout(S.timer);
  S.timer = null;
  S.busy = true;
  S.busyKind = kind;
  render();
  try {
    const data = await request();
    S.data = data;
    S.busy = false;
    S.busyKind = '';
    syncControls();
    render();
  } catch (err) {
    S.busy = false;
    S.busyKind = '';
    syncControls();
    render();
    showToast(err.message || String(err), 'error');
  }
}

function newGame() {
  if (S.busy) return;
  clearHint();
  const body = {
    mode: $('modeSel').value,
    size: Number($('sizeSel').value),
    level: Number($('levelSel').value),
  };
  S.autoPlay = body.mode === 'ai_vs_ai';
  runBusy('new', () => apiPost('/api/new', body));
}

function undoMove() {
  if (S.busy) return;
  clearHint();
  S.autoPlay = false;        // после шага назад автоигра остаётся на паузе
  runBusy('undo', () => apiPost('/api/undo', {}));
}

function humanMove(r, c) {
  const d = S.data;
  if (S.busy || !d || d.status !== 'playing') return;
  if (d.mode === 'ai_vs_ai') return;
  if (d.mode === 'human_vs_ai' && d.turn !== 'x') return;
  if (d.board[r - 1][c - 1] !== '.') return;
  clearHint();
  runBusy('move', () => apiPost('/api/move', {r, c}));
}

async function askHint() {
  if (S.busy || !S.data) return;
  clearTimeout(S.timer);
  S.timer = null;
  clearHint();
  S.busy = true;
  S.busyKind = 'hint';
  render();
  try {
    const data = await apiPost('/api/hint', {});
    S.data = data;
    S.hint = data.hint ? {r: data.hint.r, c: data.hint.c} : null;
    S.busy = false;
    S.busyKind = '';
    render();
    if (data.hint) {
      const who = data.hint.player === 'x' ? 'X' : 'O';
      showToast(
        `Подсказка для ${who}: ${coordStr(data.hint.r, data.hint.c)} · ` +
        `${data.hint.nodes} узлов, ${data.hint.ms} мс`,
        'hint'
      );
    }
  } catch (err) {
    S.busy = false;
    S.busyKind = '';
    render();
    showToast(err.message || String(err), 'error');
  }
}

function changeLevel() {
  if (S.busy || !S.data) return;
  clearHint();
  const level = Number($('levelSel').value);
  runBusy('level', () => apiPost('/api/level', {level}));
}

async function aiStep() {
  S.timer = null;
  const d = S.data;
  if (S.busy || !d) return;
  if (d.mode !== 'ai_vs_ai' || d.status !== 'playing' || !S.autoPlay) return;

  clearHint();
  S.busy = true;
  S.busyKind = 'ai';
  render();
  try {
    const data = await apiPost('/api/ai_move', {});
    S.data = data;
    S.busy = false;
    S.busyKind = '';
    render();
  } catch (err) {
    S.busy = false;
    S.busyKind = '';
    S.autoPlay = false;
    render();
    showToast(err.message || String(err), 'error');
  }
}

function toggleAuto() {
  if (!S.data || S.data.mode !== 'ai_vs_ai' || S.busy) return;
  S.autoPlay = !S.autoPlay;
  render();
}

// ---------------------------------------------------------------------------
//  События и запуск
// ---------------------------------------------------------------------------

boardEl.addEventListener('click', (ev) => {
  const cell = ev.target.closest ? ev.target.closest('.cell') : null;
  if (!cell || !boardEl.contains(cell)) return;
  humanMove(Number(cell.dataset.r), Number(cell.dataset.c));
});

$('newBtn').addEventListener('click', newGame);
$('undoBtn').addEventListener('click', undoMove);
$('hintBtn').addEventListener('click', askHint);
$('autoBtn').addEventListener('click', toggleAuto);
$('modeSel').addEventListener('change', newGame);
$('sizeSel').addEventListener('change', newGame);
$('levelSel').addEventListener('change', changeLevel);

async function init() {
  try {
    S.data = await apiGet('/api/state');
    S.autoPlay = true;
    syncControls();
    render();
  } catch (err) {
    $('statusMain').textContent = 'Сервер недоступен';
    $('statusSub').textContent = 'Запустите swipl web/server.pl и обновите страницу.';
    showToast(err.message || 'Нет связи с сервером', 'error');
  }
}

init();
