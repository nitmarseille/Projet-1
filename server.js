// Mini service de garde parent <-> nounou. Aucune dépendance : `node server.js`.
const http = require('http');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const PORT = process.env.PORT || 3000;
const DATA_FILE = process.env.DATA_FILE || path.join(__dirname, 'data', 'data.json');
// Code d'accès de chaque côté (à changer en production via les variables d'environnement).
const KEYS = {
  [process.env.KEY_PARENT || 'parent']: 'parent',
  [process.env.KEY_NOUNOU || 'nounou']: 'nounou',
};

const SLOTS = {
  sortie: 'Sortie d\'école (17h30–19h30)',
  soiree: 'Soirée (19h30–23h30)',
  complete: 'Soirée complète (17h30–23h30)',
};
const OTHER = { parent: 'nounou', nounou: 'parent' };
const LABEL = { parent: 'Le parent', nounou: 'La nounou' };

// ---------- Stockage ----------
function load() {
  try { return JSON.parse(fs.readFileSync(DATA_FILE, 'utf8')); }
  catch { return { days: {}, notifications: [] }; }
}
let db = load();
function save() {
  fs.mkdirSync(path.dirname(DATA_FILE), { recursive: true });
  const tmp = DATA_FILE + '.tmp';
  fs.writeFileSync(tmp, JSON.stringify(db, null, 2));
  fs.renameSync(tmp, DATA_FILE);
}

// ---------- Règles métier ----------
// besoin = créneau du parent, offre = créneau de la nounou
function matchOf(need, offer) {
  if (!need || !offer) return null;
  if (need === offer || offer === 'complete') return 'full';     // l'offre couvre le besoin
  if (need === 'complete') return 'partial';                       // seulement une moitié couverte
  return 'none';                                                   // sortie vs soirée
}

function day(date) {
  return db.days[date] || (db.days[date] = { parent: null, nounou: null, lock: { parent: false, nounou: false } });
}

function status(d) {
  if (d.lock.parent && d.lock.nounou) return 'confirmed';
  if (d.lock.parent || d.lock.nounou) return 'pending';
  const m = matchOf(d.parent, d.nounou);
  if (m === 'full') return 'match';
  if (m === 'partial') return 'partial';
  if (m === 'none') return 'nomatch';
  if (d.parent) return 'need';
  if (d.nounou) return 'offer';
  return 'empty';
}

function frDate(date) {
  return new Date(date + 'T12:00:00').toLocaleDateString('fr-FR', { weekday: 'long', day: 'numeric', month: 'long' });
}

function notify(to, type, date, text) {
  db.notifications.push({ id: crypto.randomUUID(), to, type, date, text, ts: Date.now(), read: false });
  if (db.notifications.length > 500) db.notifications = db.notifications.slice(-500);
}

class HttpError extends Error { constructor(code, msg) { super(msg); this.code = code; } }
const today = () => new Date().toISOString().slice(0, 10);

function checkDate(date) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date || '')) throw new HttpError(400, 'Date invalide');
  if (date < today()) throw new HttpError(400, 'Ce jour est passé');
}

const actions = {
  // Choisir / modifier / retirer son créneau
  slot(role, { date, slot }) {
    checkDate(date);
    if (slot !== null && !SLOTS[slot]) throw new HttpError(400, 'Créneau inconnu');
    const d = day(date);
    if (d.lock[role]) throw new HttpError(409, 'Tu as verrouillé ce créneau : déverrouille-le d\'abord.');
    if (d[role] === slot) return;
    d[role] = slot;
    const other = OTHER[role];
    if (d.lock[other]) {
      // l'autre avait validé sur l'ancienne base : sa validation tombe
      d.lock[other] = false;
      notify(other, 'change', date, `${LABEL[role]} a modifié le ${frDate(date)} : ta validation a été retirée.`);
    }
  },

  lock(role, { date }) {
    checkDate(date);
    const d = day(date);
    if (matchOf(d.parent, d.nounou) !== 'full') throw new HttpError(409, 'Pas de correspondance complète sur ce jour.');
    if (d.lock[role]) return;
    d.lock[role] = true;
    const other = OTHER[role];
    const what = SLOTS[d.parent];
    if (d.lock[other]) {
      notify(other, 'confirmed', date, `✅ Rendez-vous confirmé le ${frDate(date)} : ${what}.`);
      notify(role, 'confirmed', date, `✅ Rendez-vous confirmé le ${frDate(date)} : ${what}.`);
    } else {
      notify(other, 'lock', date, `${LABEL[role]} a validé le ${frDate(date)} (${what}). À toi de verrouiller !`);
    }
  },

  unlock(role, { date }) {
    checkDate(date);
    const d = day(date);
    if (!d.lock[role]) return;
    const other = OTHER[role];
    const wasConfirmed = d.lock.parent && d.lock.nounou;
    if (wasConfirmed) {
      // Annulation d'un rendez-vous confirmé : les deux verrous tombent
      d.lock.parent = d.lock.nounou = false;
      notify(other, 'cancel', date, `❌ ANNULATION : ${LABEL[role].toLowerCase()} a annulé le rendez-vous confirmé du ${frDate(date)} (${SLOTS[d.parent]}).`);
    } else {
      d.lock[role] = false;
      notify(other, 'unlock', date, `${LABEL[role]} a retiré sa validation du ${frDate(date)}.`);
    }
  },

  read(role, { ids }) {
    for (const n of db.notifications) if (n.to === role && (!ids || ids.includes(n.id))) n.read = true;
  },
};

function stateFor(role) {
  const days = {};
  for (const [date, d] of Object.entries(db.days)) {
    if (!d.parent && !d.nounou && !d.lock.parent && !d.lock.nounou) continue;
    days[date] = { ...d, status: status(d), match: matchOf(d.parent, d.nounou) };
  }
  const notifications = db.notifications.filter(n => n.to === role).slice(-50).reverse();
  return { role, today: today(), slots: SLOTS, days, notifications };
}

// ---------- HTTP ----------
function send(res, code, body, type = 'application/json; charset=utf-8') {
  res.writeHead(code, { 'Content-Type': type, 'Cache-Control': 'no-store' });
  res.end(type.startsWith('application/json') ? JSON.stringify(body) : body);
}

const server = http.createServer((req, res) => {
  const url = new URL(req.url, 'http://x');
  if (!url.pathname.startsWith('/api/')) {
    return send(res, 200, fs.readFileSync(path.join(__dirname, 'public', 'index.html')), 'text/html; charset=utf-8');
  }
  const role = KEYS[req.headers['x-key']];
  if (!role) return send(res, 401, { error: 'Code d\'accès invalide' });

  if (req.method === 'GET' && url.pathname === '/api/state') return send(res, 200, stateFor(role));

  const action = actions[url.pathname.slice(5)];
  if (req.method !== 'POST' || !action) return send(res, 404, { error: 'Introuvable' });

  let body = '';
  req.on('data', c => { body += c; if (body.length > 1e5) req.destroy(); });
  req.on('end', () => {
    try {
      action(role, JSON.parse(body || '{}'));
      save();
      send(res, 200, stateFor(role));
    } catch (e) {
      send(res, e.code || 400, { error: e.message });
    }
  });
});

if (require.main === module) {
  server.listen(PORT, () => console.log(`Garde parent/nounou sur http://localhost:${PORT}`));
}
module.exports = { matchOf, server };
