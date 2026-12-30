const cardSelect = document.getElementById('cardSelect');
const cardMeta = document.getElementById('cardMeta');
const traitsEl = document.getElementById('traits');
const messagesEl = document.getElementById('messages');
const inputEl = document.getElementById('input');
const sendBtn = document.getElementById('sendBtn');
const rerollBtn = document.getElementById('rerollBtn');
const resetBtn = document.getElementById('resetBtn');
const mockEl = document.getElementById('mock');

let cards = [];
let currentCard = null;
let messages = [];

function addMessage(role, content, reasoning = '') {
  messages.push({ role, content, reasoning });
  renderMessages();
}

function renderMessages() {
  messagesEl.innerHTML = '';
  for (const msg of messages) {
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
    messagesEl.appendChild(div);
  }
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

async function requestReply(reroll = false) {
  sendBtn.disabled = true;
  rerollBtn.disabled = true;
  try {
    const payload = { card_id: currentCard.id, messages, mock: mockEl.checked, reroll };
    if (reroll) payload.seed = Math.floor(Math.random() * 2147483647);
    const resp = await fetch('/api/chat', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
    });
    const data = await resp.json();
    if (!resp.ok) throw new Error(data.error || `HTTP ${resp.status}`);
    addMessage('assistant', data.content || '(no content)', data.reasoning || '');
  } catch (err) {
    addMessage('assistant', `Error: ${err.message}`);
  } finally {
    sendBtn.disabled = false;
    rerollBtn.disabled = false;
  }
}

async function sendMessage() {
  const text = inputEl.value.trim();
  if (!text || !currentCard) return;
  inputEl.value = '';
  addMessage('user', text);
  await requestReply(false);
}

async function rerollMessage() {
  let lastUser = -1;
  for (let i = messages.length - 1; i >= 0; i--) {
    if (messages[i].role === 'user') {
      lastUser = i;
      break;
    }
  }
  if (lastUser < 0 || !currentCard) return;
  messages = messages.slice(0, lastUser + 1);
  renderMessages();
  await requestReply(true);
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
rerollBtn.addEventListener('click', rerollMessage);
resetBtn.addEventListener('click', resetChat);
inputEl.addEventListener('keydown', (event) => {
  if (event.key === 'Enter' && !event.shiftKey) {
    event.preventDefault();
    sendMessage();
  }
});

loadCards().catch(err => {
  cardMeta.textContent = `Error loading cards: ${err.message}`;
});
