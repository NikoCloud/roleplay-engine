const cardSelect = document.getElementById('cardSelect');
const cardMeta = document.getElementById('cardMeta');
const traitsEl = document.getElementById('traits');
const messagesEl = document.getElementById('messages');
const inputEl = document.getElementById('input');
const sendBtn = document.getElementById('sendBtn');
const resetBtn = document.getElementById('resetBtn');
const mockEl = document.getElementById('mock');
const chatTab = document.getElementById('chatTab');
const paramsTab = document.getElementById('paramsTab');
const chatView = document.getElementById('chatView');
const paramsView = document.getElementById('paramsView');
const parameterRows = document.getElementById('parameterRows');
const saveParamsBtn = document.getElementById('saveParamsBtn');
const paramsStatus = document.getElementById('paramsStatus');

const PARAM_ORDER = [
  'model', 'temperature', 'top_p', 'top_k', 'min_p', 'repetition_penalty',
  'max_tokens', 'stream', 'reasoning_effort', 'seed', 'frequency_penalty',
  'presence_penalty', 'stop', 'logit_bias', 'thinking_budget'
];
const NUMERIC_PARAMS = new Set([
  'temperature', 'top_p', 'top_k', 'min_p', 'repetition_penalty',
  'max_tokens', 'seed', 'frequency_penalty', 'presence_penalty', 'thinking_budget'
]);
const INTEGER_PARAMS = new Set(['top_k', 'max_tokens', 'seed', 'thinking_budget']);

let cards = [];
let currentCard = null;
let messages = [];
let settings = {};

function addMessage(role, content, reasoning = '') {
  messages.push({ role, content, reasoning });
  renderMessages();
}

function renderMessages() {
  messagesEl.innerHTML = '';
  messages.forEach((msg, index) => {
    const div = document.createElement('div');
    div.className = `message ${msg.role}`;
    const text = document.createElement('div');
    text.textContent = msg.content;
    div.appendChild(text);
    if (msg.reasoning) {
      const details = document.createElement('details');
      details.className = 'reasoning';
      const summary = document.createElement('summary');
      summary.textContent = 'Reasoning';
      details.appendChild(summary);
      const pre = document.createElement('div');
      pre.textContent = msg.reasoning;
      details.appendChild(pre);
      div.appendChild(details);
    }
    if (msg.role === 'assistant') {
      const reroll = document.createElement('button');
      reroll.className = 'reroll-turn secondary';
      reroll.type = 'button';
      reroll.textContent = 'Reroll';
      reroll.setAttribute('aria-label', 'Reroll this reply');
      reroll.addEventListener('click', () => rerollTurn(index));
      div.appendChild(reroll);
    }
    messagesEl.appendChild(div);
  });
  messagesEl.scrollTop = messagesEl.scrollHeight;
}

function renderCard(card) {
  currentCard = card;
  cardMeta.textContent = `${card.spec} · ages: ${card.ages.join(', ') || 'not stated'} · ${card.content_metadata.join(', ') || 'no content flags'}`;
  traitsEl.innerHTML = '';
  for (const trait of card.traits) {
    const div = document.createElement('div');
    div.className = 'trait';
    const name = document.createElement('div');
    name.className = 'name';
    name.textContent = trait.name;
    const value = document.createElement('span');
    value.className = 'value';
    value.textContent = trait.value;
    name.appendChild(value);
    const evidence = document.createElement('div');
    evidence.className = 'evidence';
    evidence.textContent = trait.evidence;
    div.appendChild(name);
    div.appendChild(evidence);
    traitsEl.appendChild(div);
  }
}

async function loadCards() {
  const resp = await fetch('/api/cards');
  cards = await resp.json();
  cardSelect.innerHTML = '';
  for (const card of cards) {
    const option = document.createElement('option');
    option.value = card.id;
    option.textContent = card.name;
    cardSelect.appendChild(option);
  }
  if (cards.length) {
    cardSelect.value = cards[0].id;
    renderCard(cards[0]);
  }
}

function showTab(tab) {
  const isChat = tab === 'chat';
  chatView.classList.toggle('hidden', !isChat);
  paramsView.classList.toggle('hidden', isChat);
  chatTab.classList.toggle('active', isChat);
  paramsTab.classList.toggle('active', !isChat);
}

function renderParameters() {
  parameterRows.innerHTML = '';
  for (const key of PARAM_ORDER) {
    const row = document.createElement('div');
    row.className = 'param-row';
    const label = document.createElement('label');
    label.textContent = key;
    const input = document.createElement('input');
    input.id = `param-${key}`;
    input.dataset.param = key;
    const status = document.createElement('div');
    status.className = 'param-status';
    if (key === 'stream') {
      input.type = 'checkbox';
      input.checked = Boolean(settings[key]);
    } else if (NUMERIC_PARAMS.has(key)) {
      input.type = 'number';
      input.step = INTEGER_PARAMS.has(key) ? '1' : 'any';
      input.value = settings[key] === null || settings[key] === undefined ? '' : settings[key];
    } else {
      input.type = 'text';
      input.value = settings[key] === null || settings[key] === undefined ? '' : settings[key];
      if (key === 'stop' && Array.isArray(settings[key])) input.value = settings[key].join(', ');
      if (key === 'logit_bias' && settings[key] && typeof settings[key] === 'object') input.value = JSON.stringify(settings[key]);
    }
    const isSet = settings[key] !== null && settings[key] !== undefined && settings[key] !== '';
    status.textContent = isSet ? 'set' : 'not set';
    row.appendChild(label);
    row.appendChild(input);
    row.appendChild(status);
    parameterRows.appendChild(row);
  }
}

async function loadParameters() {
  const resp = await fetch('/api/parameters');
  settings = await resp.json();
  renderParameters();
}

async function saveParameters() {
  const updated = {};
  for (const key of PARAM_ORDER) {
    const input = document.getElementById(`param-${key}`);
    if (!input) continue;
    if (key === 'stream') {
      updated[key] = input.checked;
      continue;
    }
    const raw = input.value.trim();
    if (raw === '') {
      updated[key] = null;
    } else if (NUMERIC_PARAMS.has(key)) {
      updated[key] = Number(raw);
    } else {
      updated[key] = raw;
    }
  }
  const resp = await fetch('/api/parameters', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(updated),
  });
  const data = await resp.json();
  if (!resp.ok) throw new Error(data.error || `HTTP ${resp.status}`);
  settings = data;
  renderParameters();
  paramsStatus.textContent = 'Saved.';
}

async function requestReply(reroll = false, targetIndex = null) {
  sendBtn.disabled = true;
  document.querySelectorAll('.reroll-turn').forEach(button => { button.disabled = true; });
  const history = targetIndex === null ? messages : messages.slice(0, targetIndex);
  const payload = { card_id: currentCard.id, messages: history, mock: mockEl.checked, reroll };
  if (reroll) payload.seed = Math.floor(Math.random() * 2147483647);
  try {
    const resp = await fetch('/api/chat', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
    });
    const data = await resp.json();
    if (!resp.ok) throw new Error(data.error || `HTTP ${resp.status}`);
    const reply = {
      role: 'assistant',
      content: data.content || '(no content)',
      reasoning: data.reasoning || '',
    };
    if (targetIndex === null) messages.push(reply);
    else messages[targetIndex] = reply;
    renderMessages();
  } catch (err) {
    const reply = { role: 'assistant', content: `Error: ${err.message}`, reasoning: '' };
    if (targetIndex === null) messages.push(reply);
    else messages[targetIndex] = reply;
    renderMessages();
  } finally {
    sendBtn.disabled = false;
    document.querySelectorAll('.reroll-turn').forEach(button => { button.disabled = false; });
  }
}

async function sendMessage() {
  const text = inputEl.value.trim();
  if (!text || !currentCard) return;
  inputEl.value = '';
  addMessage('user', text);
  await requestReply(false);
}

function rerollTurn(index) {
  if (!currentCard || !messages[index] || messages[index].role !== 'assistant') return;
  let hasUser = false;
  for (let i = index - 1; i >= 0; i--) {
    if (messages[i].role === 'user') {
      hasUser = true;
      break;
    }
  }
  if (hasUser) requestReply(true, index);
}

function resetChat() {
  messages = [];
  renderMessages();
}

cardSelect.addEventListener('change', () => {
  const card = cards.find(c => c.id === cardSelect.value);
  if (card) {
    renderCard(card);
    resetChat();
  }
});
sendBtn.addEventListener('click', sendMessage);
resetBtn.addEventListener('click', resetChat);
chatTab.addEventListener('click', () => showTab('chat'));
paramsTab.addEventListener('click', () => showTab('params'));
saveParamsBtn.addEventListener('click', () => {
  saveParameters().catch(err => { paramsStatus.textContent = `Error: ${err.message}`; });
});
inputEl.addEventListener('keydown', (event) => {
  if (event.key === 'Enter' && !event.shiftKey) {
    event.preventDefault();
    sendMessage();
  }
});

Promise.all([loadCards(), loadParameters()]).catch(err => {
  cardMeta.textContent = `Error loading app: ${err.message}`;
});
