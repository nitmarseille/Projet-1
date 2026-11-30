'use strict';
// ✨ Magic Babysitt — application (HTML/JS sans framework).
// Bibliothèque : vendor/supabase-js-2.119.0.js (copie locale, version figée).

// ---- Environnements : production (/app/) et recette / UAT (/uat/) ----
// Clés publiques Supabase (Project Settings > API), faites pour être visibles.
const ENVS = {
  prod: { url: 'https://elrirlcfozrgsebhorqj.supabase.co', key: 'sb_publishable_FKPU2z1sRekCNgHH-THCMQ_TpF8O4YO' },
  uat: { url: 'https://gmamkzcakqiwbzkjmmua.supabase.co', key: 'sb_publishable_s9NKkBUGJFs4-ristPutGg_Zu8RFrQP' },
};
const ENV = /\/uat(\/|$)/.test(location.pathname) ? 'uat' : 'prod';
const SUPABASE_URL = ENVS[ENV].url;
const SUPABASE_KEY = ENVS[ENV].key;
const NS = ENV === 'uat' ? 'mbuat-' : 'mb-';   // stockage du téléphone séparé entre prod et UAT
const BADGE = ENV === 'uat' ? '<span class="env-badge">UAT</span>' : '';
const APP = 'Magic Babysitt';
const APP_URL = location.origin + location.pathname.replace(/index\.html$/, '');
const LEGAL = { mentions: 'legal/mentions-legales.html', cgu: 'legal/cgu.html', privacy: 'legal/confidentialite.html', help: 'aide.html' };
const CIRCLE_SUGGESTIONS = ['👯 Les copains', '🏫 École ', '🏘️ Quartier ', '☀️ Centre aéré', '🧸 Crèche', '⚽ Club de sport'];

const PRESETS = { sortie: [1050, 1170], soiree: [1170, 1410], complete: [1050, 1410] };  // minutes depuis minuit
const SHORT = { sortie: 'Sortie', soiree: 'Soir', complete: 'Tout' };
const ORDER = ['sortie', 'soiree', 'complete'];
const DOW = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
const EDIT_DAYS = 7;   // un jour passé reste modifiable 7 jours

const $ = s => document.querySelector(s);
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const pad = n => String(n).padStart(2, '0');
const iso = d => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
const fr = date => new Date(date + 'T12:00:00').toLocaleDateString('fr-FR', { weekday: 'long', day: 'numeric', month: 'long' });
const frShort = d => new Date(d).toLocaleDateString('fr-FR', { day: 'numeric', month: 'long' });
const addDays = (date, n) => { const d = new Date(date + 'T12:00:00'); d.setDate(d.getDate() + n); return iso(d); };
const store = {
  get(k, def) { try { const v = localStorage.getItem(k); return v == null ? def : JSON.parse(v); } catch { return def; } },
  set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch {} },
  del(k) { try { localStorage.removeItem(k); } catch {} },
};

// ---- Plages horaires ----
const hm = m => { m = ((m % 1440) + 1440) % 1440; return `${Math.floor(m / 60)}h${m % 60 ? pad(m % 60) : ''}`; };
const hm24 = m => { m = ((m % 1440) + 1440) % 1440; return `${pad(Math.floor(m / 60))}:${pad(m % 60)}`; };
const parseHm = v => { const [h, mi] = String(v || '').split(':').map(Number); return Number.isFinite(h) ? h * 60 + (mi || 0) : null; };
const slotShort = x => x.slot === 'custom' ? `${hm(x.s)}–${hm(x.e)}` : SHORT[x.slot];
const slotText = x => x.slot === 'custom' ? `✏️ Spécial ${hm(x.s)}–${hm(x.e)}` : S.slots[x.slot];
const covers = (need, offer) => !!need && !!offer && offer.s <= need.s && offer.e >= need.e;
const overlaps = (a, b) => a.s < b.e && b.s < a.e;
const hours = x => (x.e - x.s) / 60;
const fmtH = h => `${Number.isInteger(h) ? h : h.toFixed(1).replace('.', ',')} h`;
const euro = v => v.toLocaleString('fr-FR', { style: 'currency', currency: 'EUR' });
const price = r => r == null ? '' : `${String(+r).replace('.', ',')} €/h`;
const kidsTxt = k => k ? `👶 ${k} enfant${k > 1 ? 's' : ''}` : '';
const byLabel = (a, b) => a.label.localeCompare(b.label, 'fr', { numeric: true, sensitivity: 'base' });
const roleTxt = r => r === 'famille' ? 'Famille' : 'Nounou';

// ---- Invitation reçue par lien (#invite=…) : gardée jusqu'à la fin de l'inscription ----
const invite = { token: null, preview: null };
function captureInvite() {
  const m = location.hash.match(/invite=([A-Za-z0-9]+)/);
  if (m) {
    store.set(NS + 'invite', m[1]);
    history.replaceState(null, '', location.pathname + location.search);
  }
  invite.token = store.get(NS + 'invite', null);
  return !!m;
}
captureInvite();
// lien d'invitation ouvert alors que l'appli est déjà affichée (seule l'ancre de l'adresse change)
window.addEventListener('hashchange', () => { if (captureInvite()) boot(); });

// Erreur renvoyée par Supabase dans l'adresse (connexion Google annulée, lien expiré ou déjà utilisé…)
const URL_ERROR = (() => {
  const q = new URLSearchParams(location.hash.slice(1) + '&' + location.search.slice(1));
  const desc = q.get('error_description'), code = q.get('error_code') || q.get('error');
  if (!desc && !code) return null;
  history.replaceState(null, '', location.pathname);
  return { code, desc };
})();
const AUTH_IN_URL = /access_token=|type=(signup|recovery|magiclink|email)/.test(location.hash + location.search);
let pendingLogin = AUTH_IN_URL ? (/provider_token=/.test(location.hash) ? 'google' : 'lien') : null;   // connexion à inscrire au journal

const sb = SUPABASE_URL ? supabase.createClient(SUPABASE_URL, SUPABASE_KEY, {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, storageKey: NS + 'auth' },
}) : null;

// ---- État de l'appli ----
let view = 'boot';         // boot | auth | onboarding | disabled | app
let authMode = 'login';    // login | signup | forgot | reset | sent
let authMsg = '';
let SESS = null;           // garde_session()
let googleEnabled = false;  // fournisseur Google activé dans ce projet Supabase ?
let suggestedName = '';     // nom proposé à l'inscription (compte Google)
let S = null;              // garde_state()
let circles = null;        // garde_circles()
let adminData = null;      // garde_admin_overview()
let cursor = new Date(); cursor.setDate(1);
let sheet = null;          // panneau ouvert
let focus = null;          // partenaire sélectionné dans la barre de vignettes
let slide = '';
let busy = false, loadingPhotos = false;
let installEvt = null, pushOn = false, pushChecked = false, uploadTarget = null;
let tab = store.get(NS + 'tab', 'cal');   // cal | next | circles | ideas | admin
let ideas = null, ideaDraft = '';
let adCache = store.get(NS + 'ad', null), adDraft = null;
let circleDraft = '', adminFilter = '';
let printView = null;        // pack administratif affiché : { month: 'AAAA-MM', partner: id | 'all' }
let adminSub = 'accounts';   // accounts | circles | journal | ad
let journal = { items: null, next: null, category: '', actor: '', search: '', loading: false };
const nameDrafts = {};
const photos = store.get(NS + 'photos', {});
const seen = new Set(store.get(NS + 'seen', []));

function toast(msg) { const t = $('#toast'); t.textContent = msg; t.style.display = 'block'; clearTimeout(t._h); t._h = setTimeout(() => t.style.display = 'none', 3800); }
const isFam = () => S.me.role === 'famille';
const isAdmin = () => !!(SESS && SESS.is_admin);
const plabel = id => S.partners[id]?.label ?? '?';
const editable = date => date >= addDays(S.today, -EDIT_DAYS);

// ---------- Appels serveur ----------
async function rpc(fn, params = {}, { quiet = false } = {}) {
  const { data, error } = await sb.rpc(fn, params);
  if (error) {
    if (error.code === 'MB001') { setTimeout(afterAuth, 0); throw error; }                // profil à créer
    if (error.code === 'MB002') { view = 'disabled'; render(); throw error; }            // compte désactivé
    if (error.code === '28000' || error.code === 'PGRST301' || error.code === 'PGRST303') { await sb.auth.signOut(); throw error; }
    if (!quiet) toast(/fetch|network/i.test(error.message || '') ? 'Connexion impossible, réessaie.' : (error.message || 'Erreur'));
    throw error;
  }
  return data;
}

async function act(fn, params) {
  if (busy) return;
  busy = true;
  try { const res = await rpc(fn, params); S = res; afterState(); return res; }
  catch { /* message déjà affiché */ }
  finally { busy = false; }
}

// ---------- Démarrage, connexion, inscription ----------
let booting = null;   // un seul démarrage à la fois
function boot() {
  if (!booting) booting = doBoot().finally(() => { booting = null; });
  return booting;
}
async function loadAuthSettings() {
  try {
    const r = await fetch(`${SUPABASE_URL}/auth/v1/settings`, { headers: { apikey: SUPABASE_KEY } });
    googleEnabled = !!(await r.json())?.external?.google;
  } catch { googleEnabled = false; }
}
function showUrlError() {
  if (!URL_ERROR || URL_ERROR.shown) return;
  URL_ERROR.shown = true;
  const msg = {
    otp_expired: 'Ce lien a expiré ou a déjà été utilisé. Si ton adresse est déjà confirmée, connecte-toi simplement ; sinon, demande un nouveau lien.',
    access_denied: /expired|invalid/i.test(URL_ERROR.desc || '') ? 'Ce lien a expiré ou a déjà été utilisé. Connecte-toi, ou demande un nouveau lien.' : 'Connexion annulée.',
  }[URL_ERROR.code] || `Connexion impossible : ${URL_ERROR.desc || URL_ERROR.code}`;
  setTimeout(() => toast(msg), 300);
}
async function doBoot() {
  if (!sb) { view = 'noconfig'; return render(); }
  showUrlError();
  const { data } = await sb.auth.getSession();
  if (!data.session) { view = 'auth'; SESS = null; S = null; await Promise.all([loadInvitePreview(), loadAuthSettings()]); return render(); }
  await afterAuth();
}

async function afterAuth() {
  try { SESS = await rpc('garde_session', {}, { quiet: true }); }
  catch (e) { if (e.code !== '28000') toast(e.message || 'Erreur'); view = 'auth'; return render(); }
  if (pendingLogin) { const m = pendingLogin; pendingLogin = null; rpc('garde_log_login', { p_method: m }, { quiet: true }).catch(() => {}); }
  if (!SESS.profile) {
    view = 'onboarding';
    await loadInvitePreview();
    try {
      const md = (await sb.auth.getUser()).data?.user?.user_metadata || {};
      suggestedName = String(md.full_name || md.name || '').trim();
    } catch { suggestedName = ''; }
    return render();
  }
  if (!SESS.profile.active) { view = 'disabled'; return render(); }
  view = 'app';
  await refresh();
  if (!SESS) return;   // déconnexion pendant le chargement
  if (SESS.missing_consents.length) { sheet = { type: 'consent' }; return render(); }
  if (invite.token) {
    await loadInvitePreview();
    if (invite.preview) { sheet = { type: 'invite' }; render(); }
  }
}

async function loadInvitePreview() {
  if (!invite.token) { invite.preview = null; return; }
  const { data } = await sb.rpc('garde_invite_preview', { p_token: invite.token });
  invite.preview = data || null;
}
function clearInvite() { invite.token = null; invite.preview = null; store.del(NS + 'invite'); }

if (sb) sb.auth.onAuthStateChange((event) => {
  // pas d'appel Supabase directement dans ce rappel : on repasse par la boucle d'événements
  if (event === 'PASSWORD_RECOVERY') { view = 'auth'; authMode = 'reset'; setTimeout(render, 0); return; }
  if (event === 'SIGNED_IN' && view === 'auth' && authMode !== 'reset') { pendingLogin = pendingLogin || 'motdepasse'; setTimeout(boot, 0); }
  if (event === 'SIGNED_OUT') {
    S = null; SESS = null; circles = null; adminData = null; sheet = null; focus = null;
    pushOn = false; pushChecked = false; view = 'auth'; authMode = 'login';
    setTimeout(() => { Promise.all([loadInvitePreview(), loadAuthSettings()]).then(render); }, 0);
  }
});

const AUTH_ERRORS = {
  invalid_credentials: 'E-mail ou mot de passe incorrect.',
  email_not_confirmed: 'Confirme d\'abord ton adresse grâce au lien reçu par e-mail.',
  user_already_exists: 'Un compte existe déjà avec cet e-mail : connecte-toi.',
  email_exists: 'Un compte existe déjà avec cet e-mail : connecte-toi.',
  weak_password: 'Mot de passe trop faible : 8 caractères minimum.',
  over_email_send_rate_limit: 'Trop d\'e-mails envoyés : réessaie dans quelques minutes.',
  same_password: 'Choisis un mot de passe différent de l\'ancien.',
  reauthentication_needed: 'Par sécurité, déconnecte-toi puis reconnecte-toi avant de changer ton mot de passe.',
};
const authError = e => toast(AUTH_ERRORS[e.code] || e.message || 'Erreur de connexion');

async function authSubmit(form) {
  const email = form.email?.value.trim(), pw = form.password?.value || '';
  if (busy) return;
  busy = true;
  try {
    if (authMode === 'login') {
      const { error } = await sb.auth.signInWithPassword({ email, password: pw });
      if (error) authError(error);
    } else if (authMode === 'signup') {
      if (pw.length < 8) return toast('Mot de passe : 8 caractères minimum.');
      const { data, error } = await sb.auth.signUp({ email, password: pw, options: { emailRedirectTo: APP_URL } });
      if (error) return authError(error);
      if (!data.session) {
        authMode = 'sent';
        authMsg = `📩 Un e-mail de confirmation a été envoyé à <b>${esc(email)}</b>. Clique sur le lien qu'il contient, puis reviens ici pour te connecter.`;
        render();
      }
    } else if (authMode === 'forgot') {
      const { error } = await sb.auth.resetPasswordForEmail(email, { redirectTo: APP_URL });
      if (error) return authError(error);
      authMode = 'sent';
      authMsg = '📩 Si un compte existe pour cette adresse, un e-mail pour choisir un nouveau mot de passe vient d\'être envoyé.';
      render();
    } else if (authMode === 'reset') {
      if (pw.length < 8) return toast('Mot de passe : 8 caractères minimum.');
      const { error } = await sb.auth.updateUser({ password: pw });
      if (error) return authError(error);
      toast('🔒 Mot de passe modifié');
      authMode = 'login';
      await boot();
    }
  } finally { busy = false; }
}

async function googleSignIn() {
  const { error } = await sb.auth.signInWithOAuth({ provider: 'google', options: { redirectTo: APP_URL } });
  if (error) authError(error);
}

async function profileCreate(form) {
  const inv = invite.preview && invite.preview.valid ? invite.preview : null;
  const role = inv ? inv.role : 'famille';
  if (!form.cgu.checked || !form.privacy.checked) return toast('Merci d\'accepter les conditions et la politique de confidentialité.');
  if (busy) return;
  busy = true;
  try {
    SESS = await rpc('garde_profile_create', {
      p_role: role, p_label: form.label.value, p_cgu: SESS.legal.cgu, p_privacy: SESS.legal.privacy,
      p_invite: inv ? invite.token : null,
    });
    clearInvite();
    toast(inv ? `🎉 Bienvenue dans le cercle « ${inv.circle} » !` : '🎉 Bienvenue !');
    if (!inv) tab = 'circles';
    await afterAuth();
  } catch {} finally { busy = false; }
}

async function logout() {
  if (pushOn) {
    const sub = await currentSub();
    if (sub) await rpc('garde_push_unsubscribe', { p_endpoint: sub.endpoint }, { quiet: true }).catch(() => {});
  }
  await sb.auth.signOut();
}

// ---------- Chargements ----------
async function refresh() {
  if (view !== 'app') return;
  try { S = await rpc('garde_state'); } catch { return; }
  if (!circles || tab === 'circles') loadCircles();
  if (tab === 'admin' && isAdmin()) loadAdmin();
  afterState();
}
function afterState() { handleNew(); loadPhotos(); loadAd(); checkPush(); if (tab === 'ideas') loadIdeas(); render(); }
async function loadCircles() { try { circles = await rpc('garde_circles', {}, { quiet: true }); loadPhotos(); render(); } catch {} }
async function loadAdmin() { try { adminData = await rpc('garde_admin_overview'); loadPhotos(); render(); } catch {} }
async function loadJournal(more) {
  if (journal.loading) return;
  journal.loading = true;
  try {
    const r = await rpc('garde_admin_journal', {
      p_before: more ? journal.next : null, p_category: journal.category || null,
      p_actor: journal.actor || null, p_search: journal.search.trim() || null, p_limit: 50,
    });
    journal.items = more ? [...(journal.items || []), ...r.items] : r.items;
    journal.next = r.next;
    render();
  } catch {} finally { journal.loading = false; }
}
async function loadIdeas() { try { ideas = await rpc('garde_idea_list'); render(); } catch {} }

// ---------- Encart publicitaire ----------
async function loadAd(force) {
  const meta = S && S.ad;
  if (!meta) return;
  if (!force && adCache && adCache.v === meta.v) return;
  if (!meta.has_image && !meta.link) { adCache = { v: meta.v }; store.set(NS + 'ad', adCache); return render(); }
  try { adCache = await rpc('garde_ad', {}, { quiet: true }); store.set(NS + 'ad', adCache); render(); } catch {}
}
function adHtml() {
  const a = adCache && S.ad && adCache.v === S.ad.v ? adCache : null;
  if (!a || !a.image) return '<div class="ad-slot" aria-label="Emplacement réservé aux annonces du quartier">📣 Espace annonces du quartier</div>';
  const img = `<img src="${esc(a.image)}" alt="Annonce du quartier"><span class="ad-tag">Annonce</span>`;
  return a.link ? `<a class="ad-slot ad-on" href="${esc(a.link)}" target="_blank" rel="noopener sponsored">${img}</a>` : `<div class="ad-slot ad-on">${img}</div>`;
}

// ---------- Vignettes ----------
function hue(id) { let h = 0; for (const c of String(id)) h = (h * 31 + c.charCodeAt(0)) % 360; return h; }
function avatar(id, label, cls = '') {
  const p = photos[id]?.photo;
  if (p) return `<img class="av ${cls}" src="${esc(p)}" alt="">`;
  const words = String(label || '?').replace(/[^\p{L}\p{N}\s]/gu, '').split(/\s+/).filter(Boolean);
  const named = words.filter(w => !/^(famille|nounou)$/i.test(w));
  const pick = named.length ? named : words;
  const ini = (pick.map(w => w[0]).join('').slice(0, 2) || '?').toUpperCase();
  return `<span class="av ${cls}" style="background:hsl(${hue(id)} 62% 55%)">${esc(ini)}</span>`;
}

async function loadPhotos() {
  if (loadingPhotos || !S) return;
  const want = {};
  want[S.me.id] = S.me.pv;
  Object.entries(S.partners).forEach(([id, p]) => { if (id !== 'deleted') want[id] = p.pv; });
  (circles || []).forEach(c => c.members.forEach(m => want[m.id] = m.pv));
  (adminData?.accounts || []).forEach(a => want[a.id] = a.pv);
  const ids = Object.entries(want).filter(([id, pv]) => (photos[id]?.pv ?? 0) !== pv).map(([id]) => id);
  if (!ids.length) return;
  loadingPhotos = true;
  try {
    const res = await rpc('garde_photos', { p_ids: ids }, { quiet: true });
    Object.entries(res).forEach(([id, v]) => photos[id] = v);
    store.set(NS + 'photos', photos);
    render();
  } catch {} finally { loadingPhotos = false; }
}

async function loadImage(file) {
  const url = URL.createObjectURL(file);
  try { return await new Promise((ok, ko) => { const i = new Image(); i.onload = () => ok(i); i.onerror = ko; i.src = url; }); }
  finally { setTimeout(() => URL.revokeObjectURL(url), 1000); }
}
async function resizeImage(file) {           // vignette carrée 160 px
  const img = await loadImage(file);
  const size = 160, c = document.createElement('canvas');
  c.width = c.height = size;
  const s = Math.min(img.naturalWidth, img.naturalHeight);
  c.getContext('2d').drawImage(img, (img.naturalWidth - s) / 2, (img.naturalHeight - s) / 2, s, s, 0, 0, size, size);
  return c.toDataURL('image/jpeg', 0.82);
}
async function resizeBanner(file) {          // encart : 900 px de large maximum
  const img = await loadImage(file);
  const w = Math.min(900, img.naturalWidth), h = Math.round(img.naturalHeight * w / img.naturalWidth);
  const c = document.createElement('canvas'); c.width = w; c.height = h;
  c.getContext('2d').drawImage(img, 0, 0, w, h);
  return c.toDataURL('image/jpeg', 0.8);
}

$('#file').addEventListener('change', async e => {
  const f = e.target.files[0]; e.target.value = '';
  if (!f) return;
  try {
    if (uploadTarget === 'ad') { adDraft = { ...(adDraft || {}), image: await resizeBanner(f) }; return render(); }
    await rpc('garde_set_photo', { p_photo: await resizeImage(f), p_id: uploadTarget });
    toast('📷 Photo mise à jour');
    if (tab === 'admin') await loadAdmin();
    await refresh();
  } catch { toast("Impossible d'utiliser cette image"); }
});

// ---------- Notifications dans l'appli ----------
function handleNew() {
  const fresh = (S.notifications || []).filter(n => !n.read && !seen.has(n.id));
  fresh.forEach(n => seen.add(n.id));
  store.set(NS + 'seen', [...seen].slice(-300));
  fresh.filter(n => n.type !== 'cancel').slice(0, 3).forEach(popup);
  if (fresh.some(n => n.type === 'cancel') && navigator.vibrate) navigator.vibrate([300, 100, 300, 100, 300]);
}
function popup(n) {
  const el = document.createElement('div');
  el.className = 'popup ' + n.type;
  el.textContent = n.text;
  el.onclick = () => el.remove();
  $('#popups').prepend(el);
  setTimeout(() => el.remove(), 7000);
}

// ---------- Logique du calendrier ----------
function partnerRows(date) {
  const fam = isFam(), mine = S.mine[date] || null;
  const myConfirmed = S.bookings.filter(b => b.day === date && b.mine && b.theirs);
  return (S.others[date] || []).map(p => {
    const need = fam ? mine : p, offer = fam ? p : mine;
    const b = S.bookings.find(x => x.day === date && x.partner === p.id);
    let st;
    if (b && b.mine && b.theirs) st = 'confirmed';
    else if (b && b.mine) st = 'waiting';
    else if (b && b.theirs) st = 'tovalidate';
    else if (!mine) st = 'noslot';
    else if (covers(need, offer)) {
      const meBusy = fam ? myConfirmed.length > 0 : myConfirmed.some(c => overlaps(c, need));
      const themBusy = fam ? p.taken.some(t => overlaps({ s: t[0], e: t[1] }, need)) : p.taken.length > 0;
      st = meBusy ? 'mebusy' : themBusy ? 'busy' : 'match';
    } else st = overlaps(need, offer) ? 'partial' : 'nomatch';
    return { ...p, st, label: plabel(p.id) };
  }).sort(byLabel);
}

// Nounou : besoins urgents (< 48 h) des familles de ses cercles, sans garde confirmée de son côté
function urgentNeeds() {
  if (isFam()) return [];
  const out = [];
  Object.entries(S.others).forEach(([day, rows]) => rows.forEach(r => {
    if (!r.urgent || r.taken.length) return;
    const b = S.bookings.find(x => x.day === day && x.partner === r.id);
    if (b && b.mine) return;
    out.push({ day, ...r, label: plabel(r.id), theirs: !!(b && b.theirs) });
  }));
  return out.sort((a, b) => a.day.localeCompare(b.day) || a.s - b.s);
}
function urgentHtml() {
  const list = urgentNeeds();
  if (!list.length) return '';
  return `<section class="card urgent-card"><h3>⚠️ Besoin${list.length > 1 ? 's' : ''} urgent${list.length > 1 ? 's' : ''} dans tes cercles</h3>
    <p class="note">Ces gardes commencent dans moins de 48 h et n'ont pas encore de nounou.</p>
    ${list.map(u => `<div class="prow">
      ${avatar(u.id, u.label)}
      <div class="info"><strong>${esc(u.label)}</strong><small>📅 ${fr(u.day)} · ${slotText(u)}</small>
        <small>${[kidsTxt(u.kids), u.rate != null ? `💶 ${price(u.rate)}` : '', u.meal ? '🍽️ repas inclus' : ''].filter(Boolean).join(' · ')}</small></div>
      <button class="primary" data-act="position" data-date="${u.day}" data-partner="${u.id}">🙋 Je me positionne</button>
    </div>`).join('')}
  </section>`;
}

function cellInfo(date) {
  const fam = isFam();
  let rows = editable(date) ? partnerRows(date) : [];
  let bs = S.bookings.filter(b => b.day === date);
  if (focus) { rows = rows.filter(r => r.id === focus); bs = bs.filter(b => b.partner === focus); }
  const conf = bs.filter(b => b.mine && b.theirs);
  const urgent = !conf.length && (fam ? !!S.mine[date]?.urgent : rows.some(r => r.urgent && !r.taken.length));
  if (urgent) return ['urgent', `<span class="bd urg">⚠️ Urgent</span>`];
  if (conf.length) return ['confirmed', `<span class="avs">${conf.map(b => avatar(b.partner, plabel(b.partner), 'xs')).join('')}<span class="lk">🔒</span></span>`];
  if (bs.some(b => b.theirs && !b.mine)) return ['tovalidate', '<span class="bd">👉 À valider</span>'];
  if (bs.some(b => b.mine)) return ['pending', '<span class="bd">⏳ Attente</span>'];
  const m = rows.filter(r => r.st === 'match').length;
  if (m) return ['match', `<span class="bd ok">✓ ${m}</span>`];
  if (rows.some(r => r.st === 'partial')) return ['partial', '<span class="bd">½</span>'];
  if (focus && rows.length) return ['others', `<span class="tag ${fam ? 'offer' : 'need'}">${slotShort(rows[0])}</span>`];
  if (!S.mine[date] && rows.length) return ['others', `<span class="bd mu">${rows.length} ${fam ? 'dispo' : 'besoin'}${rows.length > 1 ? 's' : ''}</span>`];
  return ['empty', ''];
}

// ---------- Rendu ----------
function render() {
  const app = $('#app');
  if (view === 'noconfig') { app.innerHTML = `<div class="auth"><div class="box"><div class="logo">✨</div><h2>${APP}</h2><p class="sub">${BADGE} Cet environnement n'est pas encore relié à sa base Supabase.</p></div></div>`; return; }
  if (view === 'boot') { app.innerHTML = '<p class="loading">✨ Chargement…</p>'; return; }
  if (view === 'auth') return renderAuth(app);
  if (view === 'onboarding') return renderOnboarding(app);
  if (view === 'disabled') return renderDisabled(app);
  if (!S) { app.innerHTML = '<p class="loading">✨ Chargement…</p>'; return; }
  document.body.classList.toggle('printing', !!printView);
  if (printView) { app.innerHTML = packHtml(printView); return; }
  document.title = `${ENV === 'uat' ? '[UAT] ' : ''}${APP} — ${S.me.label}`;
  const unread = S.notifications.filter(n => !n.read);
  app.innerHTML = `
    <header>
      <button class="me" data-act="profile" title="Mon profil">${avatar(S.me.id, S.me.label, 'sm')}</button>
      <h1><span class="brand">✨ ${APP}</span>${BADGE}<span class="who">${esc(S.me.label)}</span></h1>
      <button class="bell" data-act="bell" title="Notifications">🔔${unread.length ? `<b>${unread.length}</b>` : ''}</button>
    </header>
    ${mainHtml(unread)}
    ${sheet ? `<div class="sheet" data-act="backdrop"><div class="box" data-act="noop">${sheetHtml()}</div></div>` : ''}`;
  slide = '';
}

const legalLinks = () => `<a href="${LEGAL.help}" target="_blank">❓ Aide</a> · <a href="${LEGAL.mentions}" target="_blank">Mentions légales</a> · <a href="${LEGAL.cgu}" target="_blank">Conditions d'utilisation</a> · <a href="${LEGAL.privacy}" target="_blank">Confidentialité</a>`;

function inviteBox() {
  const inv = invite.preview;
  if (!inv) return '';
  if (!inv.valid) return `<div class="invite-box bad">⚠️ ${esc(inv.reason || 'Invitation invalide')}</div>`;
  return `<div class="invite-box">💌 <b>${esc(inv.inviter || 'Une famille')}</b> t'invite à rejoindre le cercle « <b>${esc(inv.circle)}</b> » en tant que <b>${inv.role}</b>.</div>`;
}

function renderAuth(app) {
  document.title = (ENV === 'uat' ? '[UAT] ' : '') + APP;
  const google = !googleEnabled ? '' : `<div class="or">ou</div><button type="button" class="google" data-act="google"><svg width="18" height="18" viewBox="0 0 48 48" aria-hidden="true"><path fill="#FFC107" d="M43.6 20.5H42V20H24v8h11.3C33.7 32.7 29.2 36 24 36c-6.6 0-12-5.4-12-12s5.4-12 12-12c3.1 0 5.8 1.2 7.9 3.1l5.7-5.7C34.1 6.1 29.3 4 24 4 12.9 4 4 12.9 4 24s8.9 20 20 20 20-8.9 20-20c0-1.3-.1-2.4-.4-3.5z"/><path fill="#FF3D00" d="M6.3 14.7l6.6 4.8C14.7 15.1 19 12 24 12c3.1 0 5.8 1.2 7.9 3.1l5.7-5.7C34.1 6.1 29.3 4 24 4 16.3 4 9.7 8.3 6.3 14.7z"/><path fill="#4CAF50" d="M24 44c5.2 0 9.9-2 13.4-5.2l-6.2-5.2C29.2 35.1 26.7 36 24 36c-5.2 0-9.6-3.3-11.3-8l-6.5 5C9.5 39.6 16.2 44 24 44z"/><path fill="#1976D2" d="M43.6 20.5H42V20H24v8h11.3c-.8 2.2-2.2 4.2-4.1 5.6l6.2 5.2C37 39.2 44 34 44 24c0-1.3-.1-2.4-.4-3.5z"/></svg>Continuer avec Google</button>`;
  let body = '';
  if (authMode === 'login') body = `
    <form data-form="auth">
      <label>E-mail<input type="email" name="email" autocomplete="email" required></label>
      <label>Mot de passe<input type="password" name="password" autocomplete="current-password" required></label>
      <button class="primary">Se connecter</button>
    </form>${google}
    <div class="links"><button class="link" data-act="auth-mode" data-mode="forgot">Mot de passe oublié ?</button><button class="link" data-act="auth-mode" data-mode="signup">Créer un compte</button></div>`;
  else if (authMode === 'signup') body = `
    <form data-form="auth">
      <label>E-mail<input type="email" name="email" autocomplete="email" required></label>
      <label>Mot de passe (8 caractères minimum)<input type="password" name="password" autocomplete="new-password" minlength="8" required></label>
      <button class="primary">Créer mon compte</button>
    </form>${google}
    <div class="links"><span class="mu">Déjà un compte ?</span><button class="link" data-act="auth-mode" data-mode="login">Se connecter</button></div>`;
  else if (authMode === 'forgot') body = `
    <form data-form="auth">
      <label>E-mail du compte<input type="email" name="email" autocomplete="email" required></label>
      <button class="primary">Recevoir un lien</button>
    </form>
    <div class="links"><button class="link" data-act="auth-mode" data-mode="login">← Retour à la connexion</button></div>`;
  else if (authMode === 'reset') body = `
    <form data-form="auth">
      <label>Nouveau mot de passe (8 caractères minimum)<input type="password" name="password" autocomplete="new-password" minlength="8" required></label>
      <button class="primary">Enregistrer</button>
    </form>`;
  else body = `<div class="msg">${authMsg}</div><div class="links"><button class="link" data-act="auth-mode" data-mode="login">← Retour à la connexion</button></div>`;
  const sub = { login: 'Connexion', signup: 'Création de compte', forgot: 'Mot de passe oublié', reset: 'Nouveau mot de passe', sent: 'Vérifie tes e-mails' }[authMode];
  app.innerHTML = `<div class="auth"><div class="box">
    <div class="logo">✨</div><h2>${APP}</h2><p class="sub">${BADGE} ${sub}</p>
    ${inviteBox()}${body}
    </div><div class="legal-links">${legalLinks()}</div></div>`;
}

// À partir du nom du compte Google : « Famille Martin » (famille) ou « Julie Martin » (nounou)
function nameSuggestion(role) {
  if (!suggestedName) return '';
  if (role === 'nounou') return suggestedName.slice(0, 60);
  const last = suggestedName.split(/\s+/).slice(-1)[0];
  return `Famille ${last}`.slice(0, 60);
}

function renderOnboarding(app) {
  const inv = invite.preview && invite.preview.valid ? invite.preview : null;
  const role = inv ? inv.role : 'famille';
  app.innerHTML = `<div class="auth"><div class="box">
    <div class="logo">✨</div><h2>Bienvenue !</h2><p class="sub">${BADGE} Finalise ton inscription<br><small>${esc(SESS.user.email || '')}</small></p>
    ${inviteBox()}
    ${!inv ? `<div class="invite-box">👨‍👩‍👧 Tu t'inscris en tant que <b>famille</b>. Tu pourras inviter tes nounous et d'autres familles.<br><small>Tu es nounou ? Il te faut le lien d'invitation envoyé par une famille.</small></div>
      <details class="paste-invite"><summary>🔗 J'ai reçu un lien d'invitation</summary>
        <p class="note">Colle ici le lien reçu par WhatsApp, SMS ou e-mail (utile si tu l'as ouvert sur un autre navigateur).</p>
        <div class="addrow"><input id="pinvite" placeholder="https://…#invite=…" autocomplete="off"><button type="button" data-act="paste-invite">Utiliser</button></div>
      </details>` : ''}
    <form data-form="onboarding">
      <label>${role === 'famille' ? 'Nom de la famille (visible par tes cercles)' : 'Ton prénom ou nom (visible par les familles)'}
        <input type="text" name="label" maxlength="60" required placeholder="${role === 'famille' ? 'Ex. Famille Martin' : 'Ex. Julie D.'}" value="${esc(nameSuggestion(role))}"></label>
      <label class="check"><input type="checkbox" name="cgu"> <span>J'accepte les <a href="${LEGAL.cgu}" target="_blank">conditions générales d'utilisation</a>. Le service organise la mise en relation : il n'emploie pas les nounous, et la déclaration (Pajemploi, CESU) revient à la famille employeuse.</span></label>
      <label class="check"><input type="checkbox" name="privacy"> <span>J'ai lu la <a href="${LEGAL.privacy}" target="_blank">politique de confidentialité</a>.</span></label>
      <button class="primary">Créer mon profil ${role === 'famille' ? 'famille' : 'nounou'}</button>
    </form>
    <div class="links"><button class="link" data-act="logout-now">Se déconnecter</button></div>
    </div><div class="legal-links">${legalLinks()}</div></div>`;
}

function renderDisabled(app) {
  app.innerHTML = `<div class="auth"><div class="box"><div class="logo">⛔</div><h2>Compte désactivé</h2>
    <p class="sub">Ce compte a été désactivé par un administrateur. Contacte la famille qui t'a invité(e) ou l'administrateur de l'appli.</p>
    <div class="row-btns" style="justify-content:center"><button data-act="export">📦 Exporter mes données</button><button class="danger" data-act="delete-account">🗑️ Supprimer mon compte</button></div>
    <div class="links"><button class="link" data-act="logout-now">Se déconnecter</button></div></div>
    <div class="legal-links">${legalLinks()}</div></div>`;
}

function mainHtml(unread) {
  const fam = isFam(), cancels = unread.filter(n => n.type === 'cancel');
  const toValidate = S.bookings.filter(b => b.day >= S.today && b.theirs && !b.mine).length;
  const tabs = [['cal', '📅', 'Agenda'], ['next', '🗓️', 'À venir', toValidate], ['circles', '👥', 'Cercles'], ['ideas', '💡', 'Idées'],
    ...(isAdmin() ? [['admin', '🛡️', 'Admin']] : [])];
  if (tab === 'admin' && !isAdmin()) tab = 'cal';
  const top = `${adHtml()}
    ${cancels.map(n => `<div class="alert"><p>${esc(n.text)}</p><button data-act="ack" data-id="${n.id}">J'ai vu</button></div>`).join('')}
    <nav class="tabs">${tabs.map(([k, i, l, n]) => `<button class="${tab === k ? 'sel' : ''}" data-act="tab" data-tab="${k}"><i>${i}</i>${l}${n ? `<b>${n}</b>` : ''}</button>`).join('')}</nav>`;
  if (tab === 'next') return `<main>${top}${urgentHtml()}${upcomingHtml()}</main>`;
  if (tab === 'ideas') return `<main>${top}${ideasHtml()}</main>`;
  if (tab === 'circles') return `<main>${top}${circlesHtml()}</main>`;
  if (tab === 'admin') return `<main>${top}${adminHtml()}</main>`;

  const partners = Object.entries(S.partners).filter(([, p]) => p.active).map(([id, p]) => ({ id, ...p })).sort(byLabel);
  const y = cursor.getFullYear(), m = cursor.getMonth();
  const first = (new Date(y, m, 1).getDay() + 6) % 7;
  const nDays = new Date(y, m + 1, 0).getDate();
  let cells = '';
  for (let i = 0; i < first; i++) cells += '<div class="cell out"></div>';
  for (let d = 1; d <= nDays; d++) {
    const date = iso(new Date(y, m, d)), mine = S.mine[date];
    const cls = date < S.today ? (editable(date) ? 'past' : 'locked') : '';
    const [st, html] = cellInfo(date);
    cells += `<div class="cell s-${st} ${cls} ${date === S.today ? 'today' : ''}" data-act="day" data-date="${date}">
      <span class="n">${d}</span>${mine ? `<span class="tag ${fam ? 'need' : 'offer'}">${slotShort(mine)}</span>` : ''}${html}</div>`;
  }
  return `<main>
    ${top}
    ${urgentHtml()}
    <div class="strip">
      <h2>${fam ? 'Les nounous de mes cercles' : 'Les familles de mes cercles'}</h2>
      ${partners.length ? `<div class="chips">
        <button class="chip ${focus ? '' : 'sel'}" data-act="focus" data-id=""><span class="all">✨</span><span class="l">Tout le monde</span></button>
        ${partners.map(p => `<button class="chip ${focus === p.id ? 'sel' : ''}" data-act="focus" data-id="${p.id}">${avatar(p.id, p.label)}<span class="l">${esc(p.label)}</span></button>`).join('')}
      </div>` : `<p class="mu">${fam ? 'Aucune nounou pour l\'instant : invite-en une depuis l\'onglet 👥 Cercles.' : 'Aucune famille pour l\'instant.'}</p>`}
    </div>
    ${focus ? `<div class="focus-hint"><span>Calendrier filtré sur <b>${esc(plabel(focus))}</b></span><button class="link" data-act="focus" data-id="">Tout voir</button></div>` : ''}
    <div class="month">
      <button data-act="prev" aria-label="Mois précédent">‹</button>
      <h2>${cursor.toLocaleDateString('fr-FR', { month: 'long', year: 'numeric' })}</h2>
      <button data-act="next" aria-label="Mois suivant">›</button>
    </div>
    <div class="grid ${slide}" id="grid">${DOW.map(x => `<div class="dow">${x}</div>`).join('')}${cells}</div>
    <div class="swipe-hint">↔ Fais glisser le calendrier pour changer de mois</div>
    <div class="legend">
      <span><i style="background:${fam ? 'var(--need)' : 'var(--offer)'}"></i>${fam ? 'Mon besoin' : 'Ma dispo'}</span>
      <span><i style="background:var(--ok)"></i>✓ ça matche · 🔒 confirmé</span>
      <span><i style="background:var(--warn)"></i>À valider / en attente / partiel</span>
      <span>Sortie 17h30–19h30 · Soir 19h30–23h30 · Tout 17h30–23h30</span>
    </div>
    <div class="tools"><button data-act="recur">🔁 Créneaux récurrents</button></div>
    ${recapHtml()}
    ${notifsHtml()}
    <section class="card"><h3>📲 Appli & notifications</h3>${installHtml()}${pushHtml()}</section>
    <p class="legal-foot">${legalLinks()}</p>
  </main>`;
}

// ---------- Onglet À venir ----------
function upcomingHtml() {
  const fam = isFam();
  const items = [];
  S.bookings.filter(b => b.day >= S.today).forEach(b => {
    items.push({ day: b.day, st: b.mine && b.theirs ? 'confirmed' : b.theirs ? 'tovalidate' : 'pending', partner: b.partner, x: b });
  });
  Object.entries(S.mine).filter(([d]) => d >= S.today).forEach(([d, m]) => {
    if (!S.bookings.some(b => b.day === d)) items.push({ day: d, st: 'open', x: m });
  });
  const order = { confirmed: 0, tovalidate: 1, pending: 2, open: 3 };
  items.sort((a, b) => a.day.localeCompare(b.day) || order[a.st] - order[b.st]);
  if (!items.length) return `<section class="card"><h3>🗓️ À venir</h3><p class="mu">Rien de prévu pour l'instant. Ajoute ${fam ? 'un besoin' : 'une disponibilité'} depuis l'agenda.</p></section>`;
  const stTxt = {
    confirmed: '✅ Garde confirmée', tovalidate: '👉 À toi de valider', pending: '⏳ En attente de sa validation',
    open: fam ? '🔎 Besoin en attente d\'une nounou' : '🔎 Disponibilité en attente d\'une famille',
  };
  let html = '', lastMonth = '';
  for (const it of items) {
    const d = new Date(it.day + 'T12:00:00');
    const month = d.toLocaleDateString('fr-FR', { month: 'long', year: 'numeric' });
    if (month !== lastMonth) { html += `<div class="day-h">${month}</div>`; lastMonth = month; }
    const x = it.x;
    const terms = [kidsTxt(x.kids), x.rate != null ? `💶 ${price(x.rate)}` : '', x.meal ? '🍽️ repas inclus' : ''].filter(Boolean).join(' · ');
    let contact = '';
    if (it.st === 'confirmed' && !fam) {
      contact = x.contact_day ? `<div class="contact wait">📞📍 Téléphone et adresse de la famille visibles le jour de la garde.</div>`
        : (x.phone || x.address) ? `<div class="contact">${x.phone ? `📞 <a href="tel:${esc(x.phone.replace(/[^0-9+]/g, ''))}">${esc(x.phone)}</a><br>` : ''}${x.address ? `📍 <a href="https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(x.address)}" target="_blank" rel="noopener">${esc(x.address)}</a>` : ''}</div>` : '';
    }
    if (it.st === 'confirmed' && fam) {
      const m = S.mine[it.day] || {};
      contact = !(m.phone || m.address) ? `<div class="contact wait">📞📍 Pense à indiquer ton téléphone et l'adresse de la garde.</div>`
        : it.day === S.today ? `<div class="contact">📞📍 Ta nounou voit ton téléphone et l'adresse aujourd'hui.</div>`
        : `<div class="contact wait">📞📍 Tes coordonnées seront visibles par la nounou le jour même.</div>`;
    }
    html += `<div class="ev ${it.st}" data-act="day" data-date="${it.day}">
      <div class="date"><b>${d.getDate()}</b><span>${d.toLocaleDateString('fr-FR', { weekday: 'short' })}</span></div>
      <div class="body">
        ${it.partner ? `<div class="who">${avatar(it.partner, plabel(it.partner), 'sm')}${esc(plabel(it.partner))}</div>` : ''}
        <small>${slotText(x)}${terms ? ' · ' + terms : ''}</small>
        <div class="st">${stTxt[it.st]}</div>
        ${contact}
      </div>
    </div>`;
  }
  return html;
}

// ---------- Onglet Idées ----------
function ideasHtml() {
  const form = `<section class="card idea-form">
      <h3>💡 Une idée pour améliorer l'appli ?</h3>
      <textarea id="idea" maxlength="200" placeholder="Ton idée en quelques mots (200 caractères maximum)">${esc(ideaDraft)}</textarea>
      <div class="row"><span class="note" id="idea-count">${ideaDraft.length}/200</span><button class="primary" data-act="idea-add">Proposer</button></div>
      <p class="note">Les idées sont anonymes : les autres voient seulement « Une famille » ou « Une nounou ». Vote avec <b>+</b> pour celles des autres.</p>
    </section>`;
  if (!ideas) return form + '<p class="mu">Chargement des idées…</p>';
  if (!ideas.length) return form + '<p class="mu">Aucune idée pour l\'instant : lance-toi !</p>';
  return form + ideas.map(i => `<div class="idea">
      <button class="vote ${i.voted ? 'on' : ''}" data-act="idea-vote" data-id="${i.id}" ${i.mine ? 'disabled title="Ta propre idée"' : ''}>+ ${i.votes}</button>
      <div class="txt">${esc(i.text)}<small>${i.mine ? 'Toi' : esc(i.author)} · ${new Date(i.ts).toLocaleDateString('fr-FR', { day: 'numeric', month: 'short' })}</small></div>
      ${i.mine || isAdmin() ? `<button class="link" data-act="idea-del" data-id="${i.id}" title="Supprimer">🗑️</button>` : ''}
    </div>`).join('');
}

// ---------- Onglet Cercles ----------
function circlesHtml() {
  if (!circles) return '<p class="mu">Chargement des cercles…</p>';
  const fam = isFam();
  const intro = fam
    ? `<section class="card"><h3>👥 Mes cercles de confiance</h3><p class="mu">Tu vois les nounous de tes cercles, et elles voient tes besoins. Les familles d'un cercle le gèrent ensemble : elles invitent des familles et des nounous.</p></section>`
    : `<section class="card"><h3>👥 Mes cercles</h3><p class="mu">Tu vois les besoins des familles de ces cercles. Pour rejoindre un autre cercle, demande un lien d'invitation à une famille.</p></section>`;
  const list = circles.map(c => {
    const fams = c.members.filter(m => m.role === 'famille'), nans = c.members.filter(m => m.role === 'nounou');
    const row = m => `<div class="member">${avatar(m.id, m.label, 'sm')}
        <div class="info"><b>${esc(m.label)}</b>${m.me ? ' <span class="mu">(toi)</span>' : ''}${!m.active ? ' <span class="role-chip">désactivé</span>' : ''}
          <small>${m.invited_by ? `invité(e) par ${esc(m.invited_by)} · ` : ''}depuis le ${frShort(m.joined_at)}</small></div>
        ${fam && !m.me ? `<button class="link" data-act="cremove" data-c="${c.id}" data-p="${m.id}" title="Retirer du cercle">🗑️</button>` : ''}
      </div>`;
    return `<section class="card circle">
      <h3><span>${esc(c.name)}</span>${fam ? `<button class="link" data-act="crename" data-c="${c.id}" title="Renommer">✏️</button>` : ''}</h3>
      <div class="day-h">Familles (${fams.length})</div>${fams.map(row).join('')}
      ${fam ? `<div class="day-h">Nounous (${nans.length})</div>${nans.length ? nans.map(row).join('') : '<p class="mu">Aucune nounou pour l\'instant.</p>'}` : ''}
      ${fam && c.invites.length ? `<div class="day-h">Invitations en cours</div>${c.invites.map(i => `<div class="inv"><span>🔗 ${i.role === 'nounou' ? 'Nounou' : 'Famille'} · par ${esc(i.by || '?')} · expire le ${frShort(i.expires_at)}</span><button class="link" data-act="irevoke" data-id="${i.id}">Annuler</button></div>`).join('')}` : ''}
      ${fam ? `<div class="row-btns" style="margin-top:10px"><button class="primary" data-act="invite" data-c="${c.id}" data-role="nounou">🧑‍🍼 Inviter une nounou</button><button data-act="invite" data-c="${c.id}" data-role="famille">👪 Inviter une famille</button></div>` : ''}
      <div class="actions"><button class="link" style="color:var(--bad)" data-act="cleave" data-c="${c.id}">Quitter le cercle</button></div>
    </section>`;
  }).join('');
  const create = fam ? `<section class="card"><h3>➕ Créer un cercle</h3>
      <input id="cname" maxlength="60" placeholder="Nom du cercle (emojis bienvenus)" value="${esc(circleDraft)}" style="width:100%">
      <div class="sugg">${CIRCLE_SUGGESTIONS.map(s => `<button data-act="csugg" data-v="${esc(s)}">${esc(s.trim())}</button>`).join('')}</div>
      <div class="actions"><button class="primary" data-act="ccreate">Créer le cercle</button></div></section>` : '';
  return intro + (circles.length ? list : '<p class="mu">Tu ne fais partie d\'aucun cercle pour l\'instant.</p>') + create;
}

function shareSheet() {
  const s = sheet;
  const text = s.role === 'nounou'
    ? `Bonjour ! Je t'invite sur ${APP} pour organiser les gardes de nos enfants (cercle « ${s.circle} »). Crée ton compte avec ce lien, valable 7 jours et utilisable une seule fois : ${s.link}`
    : `Bonjour ! Je t'invite à rejoindre notre cercle « ${s.circle} » sur ${APP}, pour partager nos nounous de confiance. Lien valable 7 jours, utilisable une seule fois : ${s.link}`;
  const enc = encodeURIComponent(text);
  return `<h3 style="text-transform:none">🔗 Invitation ${s.role === 'nounou' ? 'nounou' : 'famille'} prête</h3>
    <p class="mu">Cercle « ${esc(s.circle)} ». Envoie ce lien maintenant : il ne sera plus affiché ensuite. Valable jusqu'au ${frShort(s.expires_at)}, utilisable une seule fois.</p>
    <div class="linkbox">${esc(s.link)}</div>
    <div class="share-btns">
      ${navigator.share ? '<button data-act="share-native">📤 Partager…</button>' : ''}
      <a href="https://wa.me/?text=${enc}" target="_blank" rel="noopener">💬 WhatsApp</a>
      <a href="sms:?&body=${enc}">📱 SMS</a>
      <a href="mailto:?subject=${encodeURIComponent(`Invitation ${APP}`)}&body=${enc}">✉️ E-mail</a>
      <button data-act="copy" data-text="${esc(s.link)}">📋 Copier le lien</button>
    </div>
    <div class="actions"><button data-act="close">Terminé</button></div>`;
}

// ---------- Récap mensuel, notifications ----------
function recapHtml() {
  const ym = iso(cursor).slice(0, 7);
  const monthName = cursor.toLocaleDateString('fr-FR', { month: 'long', year: 'numeric' });
  const inMonth = S.bookings.filter(b => b.day.startsWith(ym));
  const conf = inMonth.filter(b => b.mine && b.theirs);
  const pend = inMonth.length - conf.length;
  const pendTxt = pend ? `<p class="mu">⏳ ${pend} garde${pend > 1 ? 's' : ''} en attente de validation.</p>` : '';
  const packBtn = `<div class="actions"><button data-act="pack" data-month="${ym}">📄 Pack administratif (PDF)</button></div>`;
  if (!conf.length) return `<section class="card"><h3>📊 Récap de ${monthName}</h3><p class="mu">Aucune garde confirmée ce mois-ci.</p>${pendTxt}${S.bookings.some(b => b.mine && b.theirs) ? packBtn : ''}</section>`;
  const by = {}, tot = { n: 0, h: 0, amount: 0, priced: 0 };
  conf.forEach(b => {
    const g = by[b.partner] || (by[b.partner] = { id: b.partner, label: plabel(b.partner), n: 0, h: 0, amount: 0, priced: 0, days: [] });
    const h = hours(b), a = b.rate != null ? h * b.rate : 0;
    for (const t of [g, tot]) { t.n++; t.h += h; t.amount += a; if (b.rate != null) t.priced++; }
    g.days.push(+b.day.slice(8));
  });
  const money = t => t.priced ? euro(t.amount) + (t.priced < t.n ? '*' : '') : '–';
  const rows = Object.values(by).sort(byLabel).map(g => `<tr>
    <td class="who">${avatar(g.id, g.label, 'sm')}<span>${esc(g.label)}<small>le ${g.days.sort((a, b) => a - b).join(', ')}</small></span></td>
    <td>${g.n}</td><td>${fmtH(g.h)}</td><td><b>${money(g)}</b></td></tr>`).join('');
  return `<section class="card">
    <h3>📊 Récap de ${monthName}</h3>
    <div><span class="big">${tot.n}</span> garde${tot.n > 1 ? 's' : ''} · <span class="big">${fmtH(tot.h)}</span>${tot.priced ? ` · <span class="big">${euro(tot.amount)}</span>` : ''}</div>
    <table class="recap">
      <tr><th>${isFam() ? 'Nounou' : 'Famille'}</th><th>Gardes</th><th>Heures</th><th>Montant</th></tr>
      ${rows}
      ${Object.keys(by).length > 1 ? `<tr class="tot"><td>Total</td><td>${tot.n}</td><td>${fmtH(tot.h)}</td><td>${money(tot)}</td></tr>` : ''}
    </table>
    ${tot.priced < tot.n ? '<p class="mu">* certaines gardes n\'ont pas de tarif horaire indiqué.</p>' : ''}
    ${pendTxt}
    ${packBtn}
  </section>`;
}

// ---------- Pack administratif (récap PDF pour Pajemploi / CESU) ----------
const monthLabel = ym => new Date(ym + '-15T12:00:00').toLocaleDateString('fr-FR', { month: 'long', year: 'numeric' });
const fmtHM = h => { const m = Math.round(h * 60); return `${Math.floor(m / 60)} h${m % 60 ? ' ' + pad(m % 60) : ''}`; };
const fmtDec = h => (Math.round(h * 100) / 100).toLocaleString('fr-FR', { maximumFractionDigits: 2 });
const confirmedIn = ym => S.bookings.filter(b => b.mine && b.theirs && b.day.startsWith(ym));

function packSheet() {
  const months = [...new Set(S.bookings.filter(b => b.mine && b.theirs).map(b => b.day.slice(0, 7)))].sort().reverse();
  if (!months.includes(sheet.month)) months.unshift(sheet.month);
  const conf = confirmedIn(sheet.month);
  const by = {};
  conf.forEach(b => { const g = by[b.partner] || (by[b.partner] = { id: b.partner, label: plabel(b.partner), n: 0, h: 0 }); g.n++; g.h += hours(b); });
  const partners = Object.values(by).sort(byLabel);
  return `<h3 style="text-transform:none">📄 Pack administratif</h3>
    <p class="mu">Un récapitulatif par ${isFam() ? 'nounou' : 'famille'} des gardes confirmées du mois, pour t'aider à déclarer sur Pajemploi ou le CESU. Il s'enregistre en PDF depuis l'écran d'impression du téléphone.</p>
    <label class="field">Mois
      <select id="pmonth">${months.map(m => `<option value="${m}" ${m === sheet.month ? 'selected' : ''}>${monthLabel(m)}</option>`).join('')}</select></label>
    ${partners.length ? `<div class="choices">
      ${partners.map(p => `<button data-act="pack-open" data-partner="${p.id}">${avatar(p.id, p.label, 'xs')} ${esc(p.label)} · ${p.n} garde${p.n > 1 ? 's' : ''} · ${fmtHM(p.h)}</button>`).join('')}
      ${partners.length > 1 ? `<button data-act="pack-open" data-partner="all">📚 Tout le monde (une page par ${isFam() ? 'nounou' : 'famille'})</button>` : ''}
    </div>` : '<p class="mu">Aucune garde confirmée ce mois-ci.</p>'}
    <div class="actions"><button data-act="close">Fermer</button></div>`;
}

function packPage(ym, partner) {
  const fam = isFam();
  const list = confirmedIn(ym).filter(b => b.partner === partner).sort((a, b) => a.day.localeCompare(b.day) || a.s - b.s);
  const employer = fam ? S.me.label : plabel(partner), employee = fam ? plabel(partner) : S.me.label;
  let h = 0, amount = 0, priced = 0, pricedH = 0, meals = 0;
  const rates = new Set();
  const rows = list.map(b => {
    const d = hours(b), a = b.rate != null ? d * b.rate : null;
    h += d; if (a != null) { amount += a; priced++; pricedH += d; rates.add(+b.rate); } if (b.meal) meals++;
    return `<tr>
      <td>${new Date(b.day + 'T12:00:00').toLocaleDateString('fr-FR', { weekday: 'short', day: 'numeric', month: 'short' })}</td>
      <td>${hm(b.s)} – ${hm(b.e)}${b.e > 1440 ? ' <small>(lendemain)</small>' : ''}</td>
      <td class="num">${fmtHM(d)}</td>
      <td class="num">${b.rate != null ? price(b.rate) : '–'}</td>
      <td class="num">${b.kids ?? '–'}</td>
      <td class="num">${b.meal ? 'oui' : 'non'}</td>
      <td class="num">${a != null ? euro(a) : '–'}</td></tr>`;
  }).join('');
  const days = new Set(list.map(b => b.day)).size;
  const rateTxt = !priced ? 'non renseigné' : rates.size === 1 ? price([...rates][0]) : `variable (moyenne ${price(Math.round(amount / pricedH * 100) / 100)})`;
  return `<section class="page">
    <header class="ph">
      <div><b class="pbrand">✨ ${APP}</b><br><small>Récapitulatif mensuel de garde d'enfants</small></div>
      <div class="pmonth">${monthLabel(ym)}</div>
    </header>
    <div class="parties">
      <div><small>Employeur (famille)</small><b>${esc(employer)}</b></div>
      <div><small>Salarié(e) (garde d'enfants)</small><b>${esc(employee)}</b></div>
    </div>
    <table class="ptable">
      <thead><tr><th>Date</th><th>Horaires</th><th class="num">Durée</th><th class="num">Tarif net</th><th class="num">Enfants</th><th class="num">Repas fourni</th><th class="num">Montant net</th></tr></thead>
      <tbody>${rows}</tbody>
      <tfoot><tr><td colspan="2">Total : ${list.length} garde${list.length > 1 ? 's' : ''}</td><td class="num">${fmtHM(h)}</td><td></td><td></td><td class="num">${meals}</td><td class="num">${priced ? euro(amount) + (priced < list.length ? '*' : '') : '–'}</td></tr></tfoot>
    </table>
    <div class="declare">
      <b>📋 Pour la déclaration (Pajemploi / CESU)</b>
      <dl>
        <dt>Nombre de jours d'activité</dt><dd>${days}</dd>
        <dt>Nombre d'heures</dt><dd>${fmtHM(h)}${Number.isInteger(Math.round(h * 60) / 60) ? '' : ` <small>(soit ${fmtDec(h)} h)</small>`}</dd>
        <dt>Salaire horaire net</dt><dd>${rateTxt}</dd>
        <dt>Salaire net total indicatif</dt><dd>${priced ? euro(amount) : '–'}${priced && priced < list.length ? ` <small>(* ${list.length - priced} garde${list.length - priced > 1 ? 's' : ''} sans tarif, non comptée${list.length - priced > 1 ? 's' : ''})</small>` : ''}</dd>
        <dt>Repas fournis par la famille</dt><dd>${meals}</dd>
      </dl>
    </div>
    <p class="disclaimer">Document établi à titre indicatif par ${APP}, à partir des gardes confirmées par la famille et la nounou dans l'application.
      Les montants sont <b>indicatifs</b> : ils ne tiennent pas compte d'éventuelles majorations (nuit, dimanche, jour férié), des congés payés,
      d'indemnités ou d'avantages en nature (les repas fournis peuvent en constituer un). <b>La déclaration (Pajemploi, CESU) et le respect du droit
      du travail restent à la charge de l'employeur, la famille.</b> Règles à jour : pajemploi.urssaf.fr et cesu.urssaf.fr.</p>
    <footer class="pf">Généré le ${new Date().toLocaleDateString('fr-FR', { day: 'numeric', month: 'long', year: 'numeric' })} — ${APP}</footer>
  </section>`;
}

function packHtml(pv) {
  const partners = pv.partner === 'all'
    ? [...new Set(confirmedIn(pv.month).map(b => b.partner))].map(id => ({ id, label: plabel(id) })).sort(byLabel).map(p => p.id)
    : [pv.partner];
  return `<div class="print-bar no-print">
      <button data-act="pack-back">← Retour</button>
      <button class="primary" data-act="pack-print">🖨️ Enregistrer en PDF</button>
    </div>
    <p class="print-help no-print">Touche « Enregistrer en PDF », puis choisis <b>Enregistrer au format PDF</b> comme imprimante (sur iPhone : Partager → Imprimer → Partager).</p>
    <div class="pages">${partners.map(p => packPage(pv.month, p)).join('')}</div>`;
}

function notifsHtml() {
  const list = S.notifications;
  const unread = list.filter(n => !n.read).length;
  return `<section class="card" id="notifs">
    <div class="card-h"><h3>🔔 Notifications</h3>${unread ? '<button class="link" data-act="readall">Tout marquer comme lu</button>' : ''}</div>
    <div class="notif-list">${list.length ? list.map(n => `<div class="notif ${n.read ? '' : 'unread'} ${n.type}">${esc(n.text)}<small>${new Date(n.ts).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' })}</small></div>`).join('') : '<p class="mu">Aucune notification pour l\'instant.</p>'}</div>
  </section>`;
}

// ---------- Installation & notifications push ----------
const isIOS = () => /iPad|iPhone|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
const standalone = () => matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
const pushSupported = () => 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;

function installHtml() {
  if (standalone()) return '';
  if (installEvt) return `<p><button class="primary" data-act="install">📲 Installer l'appli sur l'écran d'accueil</button></p>`;
  if (isIOS()) return `<p>📲 <b>Sur iPhone</b> : dans Safari, touche le bouton Partager (carré avec une flèche ⬆︎) puis « Sur l'écran d'accueil ».</p>`;
  return `<p>📲 Pour l'avoir comme une appli : menu du navigateur <b>⋮</b> puis « Ajouter à l'écran d'accueil » ou « Installer l'appli ».</p>`;
}

function pushHtml() {
  if (!pushSupported()) return isIOS() && !standalone()
    ? `<p>🔔 Sur iPhone, les notifications marchent une fois l'appli ajoutée à l'écran d'accueil : ouvre-la ensuite depuis l'icône.</p>`
    : `<p class="mu">🔔 Ce navigateur ne gère pas les notifications push.</p>`;
  if (!S.vapid) return `<p class="mu">🔔 Notifications push : en cours d'activation côté serveur…</p>`;
  if (Notification.permission === 'denied') return `<p class="mu">🔕 Notifications bloquées : autorise-les pour ce site dans les réglages du navigateur.</p>`;
  if (pushOn) return `<p>🔔 Notifications activées sur cet appareil.</p><div class="row-btns"><button data-act="push-test">Envoyer un test</button><button data-act="push-off">Désactiver</button></div>`;
  return `<p>Reçois une alerte même quand l'appli est fermée.</p><button class="primary" data-act="push-on">🔔 Activer les notifications</button>`;
}

function b64ToBytes(s) {
  s = s.replace(/-/g, '+').replace(/_/g, '/');
  while (s.length % 4) s += '=';
  return Uint8Array.from(atob(s), c => c.charCodeAt(0));
}
async function subscribePush(silent) {
  try {
    if (!silent && (await Notification.requestPermission()) !== 'granted') { toast('Notifications refusées'); render(); return; }
    const reg = await navigator.serviceWorker.ready;
    let sub = await reg.pushManager.getSubscription();
    if (!sub) sub = await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: b64ToBytes(S.vapid) });
    const j = sub.toJSON();
    await rpc('garde_push_subscribe', { p_endpoint: j.endpoint, p_p256dh: j.keys.p256dh, p_auth: j.keys.auth }, { quiet: silent });
    pushOn = true;
    if (!silent) toast('🔔 Notifications activées');
    render();
  } catch { if (!silent) toast("Impossible d'activer les notifications sur cet appareil"); }
}
function checkPush() {
  if (pushChecked || !S || !S.vapid || !pushSupported() || Notification.permission !== 'granted') return;
  pushChecked = true;
  subscribePush(true);
}
async function currentSub() {
  try { return await (await navigator.serviceWorker.ready).pushManager.getSubscription(); } catch { return null; }
}

// ---------- Panneaux ----------
function sheetHtml() {
  switch (sheet.type) {
    case 'profile': return profileSheet();
    case 'recur': return recurSheet();
    case 'share': return shareSheet();
    case 'invite': return inviteSheet();
    case 'consent': return consentSheet();
    case 'pack': return packSheet();
    case 'password': return passwordSheet();
    default: return daySheet(sheet.date);
  }
}

function inviteSheet() {
  const inv = invite.preview;
  const ok = inv && inv.valid && inv.role === S.me.role;
  return `<h3 style="text-transform:none">💌 Invitation</h3>
    ${inviteBox()}
    ${inv && inv.valid && !ok ? `<p class="mu">Cette invitation est destinée à une ${inv.role}, et ton compte est un compte ${S.me.role} : elle ne peut pas être utilisée avec ce compte.</p>` : ''}
    <div class="actions"><button data-act="invite-ignore">${ok ? 'Plus tard' : 'OK'}</button>${ok ? '<button class="primary" data-act="invite-accept">Rejoindre le cercle</button>' : ''}</div>`;
}

function consentSheet() {
  return `<h3 style="text-transform:none">📜 Nos conditions ont été mises à jour</h3>
    <p>Merci de relire et d'accepter les nouvelles versions pour continuer :</p>
    <p><a href="${LEGAL.cgu}" target="_blank">Conditions générales d'utilisation</a><br><a href="${LEGAL.privacy}" target="_blank">Politique de confidentialité</a></p>
    <div class="actions"><button data-act="logout-now">Se déconnecter</button><button class="primary" data-act="consent-accept">J'accepte</button></div>`;
}

function newDraft(mine) {
  const me = S.me;
  if (mine) return { slot: mine.slot, s: mine.s, e: mine.e, kids: mine.kids ?? me.kids_default ?? 1, rate: mine.rate ?? '',
    meal: mine.meal ?? me.meal_default ?? false, phone: mine.phone ?? me.phone_default ?? '', address: mine.address ?? me.address_default ?? '' };
  return { slot: null, s: 1080, e: 1260, kids: me.kids_default ?? 1, rate: me.rate_default ?? '',
    meal: me.meal_default ?? false, phone: me.phone_default ?? '', address: me.address_default ?? '' };
}

function slotForm(dr, { allowNone = true, disabled = false } = {}) {
  const fam = isFam();
  const dis = disabled ? 'disabled' : '';
  const opts = [...(allowNone ? [['none', 'Rien']] : []), ...ORDER.map(k => [k, S.slots[k]]), ['custom', '✏️ Créneau spécial (heures au choix)']];
  return `<div class="choices">
      ${opts.map(([k, l]) => `<button data-act="dslot" data-slot="${k}" class="${(dr.slot || 'none') === k ? 'sel' : ''}" ${dis}>${l}</button>`).join('')}
    </div>
    ${dr.slot === 'custom' ? `<div class="dates">
      <label>De<input type="time" id="ds" value="${hm24(dr.s)}" step="900" ${dis}></label>
      <label>À<input type="time" id="de" value="${hm24(dr.e)}" step="900" ${dis}></label>
    </div>` : ''}
    ${fam && dr.slot ? `<div class="terms">
      <label>👶 Nombre d'enfants
        <span class="stepper"><button data-act="kids" data-d="-1" ${dis}>−</button><b>${dr.kids}</b><button data-act="kids" data-d="1" ${dis}>+</button></span>
      </label>
      <label>💶 Tarif net proposé
        <span class="euro"><input type="number" id="dr" inputmode="decimal" min="0" max="200" step="0.5" placeholder="ex. 12" value="${dr.rate ?? ''}" ${dis}> €/h</span>
      </label>
    </div>
    <div class="choices"><button class="pill ${dr.meal ? 'on' : ''}" data-act="meal" ${dis}>🍽️ Repas de la nounou inclus : <b>${dr.meal ? 'oui' : 'non'}</b></button></div>
    <div class="contact-form">
      <label>📞 Téléphone<input type="tel" id="dph" maxlength="30" autocomplete="tel" placeholder="06 12 34 56 78" value="${esc(dr.phone)}"></label>
      <label>📍 Adresse de la garde<input id="dad" maxlength="200" autocomplete="street-address" placeholder="N°, rue, ville" value="${esc(dr.address)}"></label>
      <span class="note">🔒 Partagés uniquement avec la nounou qui a confirmé, à partir du jour de la garde. Modifiables à tout moment.</span>
    </div>` : ''}`;
}

const draftParams = dr => ({
  p_slot: dr.slot,
  p_start: dr.slot === 'custom' ? dr.s % 1440 : null,
  p_end: dr.slot === 'custom' ? dr.e % 1440 : null,
  p_kids: isFam() && dr.slot ? dr.kids : null,
  p_rate: isFam() && dr.slot && dr.rate !== '' && dr.rate != null ? +dr.rate : null,
  p_meal: isFam() && dr.slot ? !!dr.meal : null,
  p_phone: isFam() && dr.slot ? (dr.phone || '').trim() : null,
  p_address: isFam() && dr.slot ? (dr.address || '').trim() : null,
});

function draftChanged(dr, mine) {
  if (!mine) return !!dr.slot;
  if (!dr.slot) return true;
  if (dr.slot !== mine.slot) return true;
  if (dr.slot === 'custom' && (dr.s % 1440 !== mine.s % 1440 || dr.e % 1440 !== mine.e % 1440)) return true;
  if (isFam() && (dr.kids !== mine.kids || (dr.rate === '' ? null : +dr.rate) !== (mine.rate == null ? null : +mine.rate))) return true;
  if (isFam() && (!!dr.meal !== !!mine.meal || (dr.phone || '').trim() !== (mine.phone || '') || (dr.address || '').trim() !== (mine.address || ''))) return true;
  return false;
}

function contactLine(date, r) {
  if (isFam() || r.st !== 'confirmed') return '';
  const b = S.bookings.find(x => x.day === date && x.partner === r.id);
  if (!b) return '';
  if (b.contact_day) return '<small>📞📍 Coordonnées visibles le jour de la garde</small>';
  return [b.phone ? `<small>📞 <a href="tel:${esc(b.phone.replace(/[^0-9+]/g, ''))}">${esc(b.phone)}</a></small>` : '',
    b.address ? `<small>📍 <a href="https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(b.address)}" target="_blank" rel="noopener">${esc(b.address)}</a></small>` : ''].join('');
}

function daySheet(date) {
  const fam = isFam(), mine = S.mine[date] || null, dr = sheet.draft;
  const iLocked = S.bookings.some(b => b.day === date && b.mine);
  const rows = partnerRows(date);
  // gardes passées avec un partenaire qui n'est plus dans mes cercles : toujours affichées
  S.bookings.filter(b => b.day === date && !rows.some(r => r.id === b.partner)).forEach(b => {
    rows.push({ id: b.partner, label: plabel(b.partner), slot: b.slot, s: b.s, e: b.e, kids: b.kids, rate: b.rate, meal: b.meal,
      st: b.mine && b.theirs ? 'confirmed' : b.mine ? 'waiting' : 'tovalidate' });
  });
  const txt = {
    confirmed: '✅ Garde confirmée', waiting: '⏳ Tu as validé, en attente de sa réponse', tovalidate: '👉 A validé : à toi de verrouiller !',
    noslot: fam ? 'Enregistre ton besoin pour pouvoir valider' : 'Enregistre ta dispo pour pouvoir valider',
    match: '🎉 Ça matche !', mebusy: 'Tu as déjà une garde confirmée sur ce créneau',
    busy: fam ? 'Déjà prise sur ce créneau' : 'A déjà trouvé une nounou',
    partial: fam ? 'Ne couvre qu\'une partie de ton créneau' : 'Tu ne couvres qu\'une partie de son créneau', nomatch: 'Créneaux différents',
  };
  const position = id => `<button class="primary" data-act="position" data-date="${date}" data-partner="${id}">🙋 Je me positionne</button>`;
  const btn = r => ({
    confirmed: `<button class="danger" data-act="unlock" data-partner="${r.id}">Annuler</button>`,
    waiting: `<button data-act="unlock" data-partner="${r.id}">Retirer</button>`,
    tovalidate: `<button class="primary" data-act="lock" data-partner="${r.id}">🔒 Valider</button>`,
    match: `<button class="primary" data-act="lock" data-partner="${r.id}">🔒 Valider</button>`,
  }[r.st] || (!fam && !iLocked && ['noslot', 'partial', 'nomatch'].includes(r.st) ? position(r.id) : ''));
  const btnFor = r => r.id === 'deleted' ? '' : btn(r);
  const changed = draftChanged(dr, mine);
  const myConf = S.bookings.some(b => b.day === date && b.mine && b.theirs);
  const urgentBox = fam
    ? (mine?.urgent && !myConf ? '<div class="urgent-box">⚠️ <b>Moins de 48 h</b> : les nounous de tes cercles ont reçu une alerte urgente.</div>' : '')
    : (rows.some(r => r.urgent && !r.taken.length && r.st !== 'confirmed') ? '<div class="urgent-box">⚠️ <b>Besoin urgent</b> : la garde commence dans moins de 48 h.</div>' : '');
  return `<h3>${fr(date)}</h3>
    ${urgentBox}
    ${date < S.today ? `<p class="mu">📅 Jour passé : modifiable jusqu'au ${fr(addDays(date, EDIT_DAYS))}.</p>` : ''}
    <strong>${fam ? 'Mon besoin' : 'Ma disponibilité'}</strong>${iLocked ? ' 🔒' : ''}
    ${slotForm(dr, { disabled: iLocked })}
    ${iLocked ? `<p class="mu">Tu as validé une garde ce jour-là : retire ta validation pour changer ton créneau.${fam ? ' Tes coordonnées restent modifiables.' : ''}</p>` : ''}
    ${!iLocked || fam ? `<div class="actions" style="margin-top:0"><button class="primary" data-act="dsave" ${changed ? '' : 'disabled'}>${mine && !dr.slot ? 'Retirer mon créneau' : changed ? 'Enregistrer' : '✓ Enregistré'}</button></div>` : ''}
    <strong class="section-t">${fam ? 'Nounous de mes cercles disponibles ce jour' : 'Familles de mes cercles qui cherchent ce jour'}</strong>
    ${rows.length ? rows.map(r => `<div class="prow st-${r.st}">
        ${avatar(r.id, r.label)}
        <div class="info"><strong>${esc(r.label)}</strong>${!fam && r.urgent && !r.taken?.length && r.st !== 'confirmed' ? ' <span class="role-chip urg">⚠️ URGENT</span>' : ''}
          <small>${slotText(r)}</small>
          ${!fam ? `<small>${[kidsTxt(r.kids), r.rate != null ? `💶 ${price(r.rate)}` : '', r.meal ? '🍽️ repas inclus' : ''].filter(Boolean).join(' · ')}</small>` : ''}
          ${contactLine(date, r)}
          <div class="pst">${txt[r.st]}</div></div>
        ${btnFor(r)}
      </div>`).join('') : `<p class="mu">Personne pour l'instant.</p>`}
    <div class="actions"><button data-act="close">Fermer</button></div>`;
}

function recurSheet() {
  const r = sheet;
  return `<h3>🔁 Créneaux récurrents</h3>
    <strong>Chaque semaine, le…</strong>
    <div class="choices inline">${DOW.map((l, i) => `<button data-act="dow" data-dow="${i + 1}" class="${r.dows.includes(i + 1) ? 'sel' : ''}">${l}</button>`).join('')}</div>
    <strong>${isFam() ? 'Mon besoin' : 'Ma disponibilité'}</strong>
    ${slotForm(r.draft, { allowNone: false })}
    <div class="choices"><button data-act="dslot" data-slot="none" class="${r.draft.slot ? '' : 'sel'}">🗑️ Effacer ces jours-là (rien)</button></div>
    <div class="dates">
      <label>Du<input type="date" id="rfrom" value="${r.from}" min="${S.today}" max="${addDays(S.today, 366)}"></label>
      <label>Au<input type="date" id="rto" value="${r.to}" min="${S.today}" max="${addDays(S.today, 366)}"></label>
    </div>
    <p class="mu">Les jours où tu as déjà validé une garde ne sont pas modifiés.</p>
    <div class="actions"><button data-act="close">Annuler</button><button class="primary" data-act="recur-apply">Appliquer</button></div>`;
}

let hasPassword = true;   // compte e-mail + mot de passe (sinon : compte créé avec Google)
function passwordSheet() {
  return `<h3 style="text-transform:none">🔒 ${hasPassword ? 'Changer mon mot de passe' : 'Définir un mot de passe'}</h3>
    ${hasPassword ? '' : '<p class="mu">Ton compte a été créé avec Google. Un mot de passe te permettra aussi de te connecter avec ton e-mail.</p>'}
    <form data-form="password" class="pwform">
      ${hasPassword ? '<label>Mot de passe actuel<input type="password" name="current" autocomplete="current-password" required></label>' : ''}
      <label>Nouveau mot de passe (8 caractères minimum)<input type="password" name="pw1" autocomplete="new-password" minlength="8" required></label>
      <label>Confirme le nouveau mot de passe<input type="password" name="pw2" autocomplete="new-password" minlength="8" required></label>
      <div class="actions"><button type="button" data-act="profile">Annuler</button><button class="primary">Enregistrer</button></div>
    </form>`;
}

async function changePassword(f) {
  const pw1 = f.pw1.value, pw2 = f.pw2.value;
  if (pw1.length < 8) return toast('Mot de passe : 8 caractères minimum.');
  if (pw1 !== pw2) return toast('Les deux nouveaux mots de passe ne sont pas identiques.');
  if (busy) return;
  busy = true;
  try {
    if (hasPassword) {
      // vérifie le mot de passe actuel avant d'accepter le changement
      const { error } = await sb.auth.signInWithPassword({ email: SESS.user.email, password: f.current.value });
      if (error) return toast(error.code === 'invalid_credentials' ? 'Mot de passe actuel incorrect.' : (AUTH_ERRORS[error.code] || error.message));
    }
    const { error } = await sb.auth.updateUser({ password: pw1 });
    if (error) return authError(error);
    rpc('garde_log_password', {}, { quiet: true }).catch(() => {});
    hasPassword = true;
    sheet = null; render();
    toast('🔒 Mot de passe modifié');
  } finally { busy = false; }
}

function profileSheet() {
  return `<div class="profile">
    ${avatar(S.me.id, S.me.label, 'lg')}
    <h3 style="text-transform:none;margin:10px 0 2px">${esc(S.me.label)}</h3>
    <div class="mu">${roleTxt(S.me.role)}${isAdmin() ? ' · <span class="role-chip admin">admin</span>' : ''} · ${esc(SESS?.user?.email || '')}</div>
    <div class="row-btns">
      <button data-act="rename">✏️ Changer mon nom</button>
      <button data-act="password">🔒 ${hasPassword ? 'Changer mon mot de passe' : 'Définir un mot de passe'}</button>
      <button data-act="photo" data-id="">📷 ${photos[S.me.id]?.photo ? 'Changer' : 'Ajouter'} ma photo</button>
      ${photos[S.me.id]?.photo ? '<button data-act="photo-del">Retirer la photo</button>' : ''}
    </div>
    <div class="rgpd">
      <b>🔒 Mes données</b>
      <p class="note">Récupère toutes tes données dans un fichier, ou supprime définitivement ton compte.</p>
      <div class="row-btns"><button data-act="export">📦 Exporter mes données</button><button class="link" style="color:var(--bad)" data-act="delete-account">🗑️ Supprimer mon compte</button></div>
    </div>
    <p class="legal-foot">${legalLinks()}</p>
    <div class="actions" style="justify-content:center"><button data-act="close">Fermer</button><button class="danger" data-act="logout">Se déconnecter</button></div>
  </div>`;
}

// ---------- Administration ----------
function adminHtml() {
  if (!adminData) return '<p class="mu">Chargement de l\'administration…</p>';
  const st = adminData.stats, f = adminFilter.trim().toLowerCase();
  const accounts = adminData.accounts.filter(a => !f || `${a.label} ${a.email} ${a.role}`.toLowerCase().includes(f));
  const accRow = a => `<div class="acc ${a.active ? '' : 'off'}">
      <button class="avbtn" data-act="photo" data-id="${a.id}" title="Changer la photo">${avatar(a.id, a.label, 'sm')}</button>
      <div class="name"><input data-aname="${a.id}" value="${esc(nameDrafts[a.id] ?? a.label)}" maxlength="60" aria-label="Nom"><button data-act="arename" data-id="${a.id}" title="Enregistrer le nom">💾</button></div>
      <small><span class="role-chip ${a.role}">${roleTxt(a.role)}</span> ${a.is_root ? '<span class="role-chip admin">👑 admin principal</span>' : a.is_admin ? '<span class="role-chip admin">admin</span>' : ''} ${esc(a.email || '')}<br>${a.circles.length ? '👥 ' + a.circles.map(esc).join(', ') : 'Aucun cercle'}</small>
      <div class="row-btns">
        ${a.is_root ? '' : `<button class="${a.active ? 'on-btn' : 'off-btn'}" data-act="aactive" data-id="${a.id}">${a.active ? '✅ Actif' : '⛔ Inactif'}</button>`}
        ${a.is_root ? '' : `<button data-act="aadmin" data-id="${a.id}">${a.is_admin ? 'Retirer admin' : 'Rendre admin'}</button>`}
        <button data-act="jactor" data-id="${a.id}">📜 Journal</button>
      </div>
    </div>`;
  const circleCard = c => {
    const ids = new Set(c.members.map(m => m.id));
    const options = adminData.accounts.filter(a => !ids.has(a.id)).sort(byLabel);
    return `<div class="acc" style="grid-template-columns:1fr">
      <div class="name"><input data-cname="${c.id}" value="${esc(nameDrafts['c' + c.id] ?? c.name)}" maxlength="60" aria-label="Nom du cercle"><button data-act="acrename" data-c="${c.id}">💾</button></div>
      <div>${c.members.map(m => `<span class="chipx">${m.role === 'famille' ? '👪' : '🧑‍🍼'} ${esc(m.label)}<button data-act="acremove" data-c="${c.id}" data-p="${m.id}" title="Retirer">✕</button></span>`).join('') || '<span class="mu">Aucun membre</span>'}</div>
      ${options.length ? `<div class="addrow"><select data-cadd="${c.id}"><option value="">Ajouter un membre…</option>${options.map(a => `<option value="${a.id}">${esc(a.label)} (${roleTxt(a.role).toLowerCase()})</option>`).join('')}</select><button data-act="acadd" data-c="${c.id}">Ajouter</button></div>` : ''}
      <div class="actions" style="margin-top:4px"><button class="link" style="color:var(--bad)" data-act="acdelete" data-c="${c.id}">Supprimer le cercle</button></div>
    </div>`;
  };
  const subs = [['accounts', '👤 Comptes'], ['circles', '👥 Cercles'], ['journal', '📜 Journal'], ['ad', '📣 Encart']];
  const head = `<section class="card"><h3>🛡️ Administration</h3>
      <div class="stats"><div><b>${st.familles}</b>familles</div><div><b>${st.nounous}</b>nounous</div><div><b>${st.gardes_confirmees_30j}</b>gardes (30 j)</div></div>
      <div class="subtabs">${subs.map(([k, l]) => `<button class="${adminSub === k ? 'sel' : ''}" data-act="asub" data-sub="${k}">${l}</button>`).join('')}</div>
    </section>`;
  if (adminSub === 'circles') return head + `<section class="card"><h3>👥 Cercles (${adminData.circles.length})</h3>${adminData.circles.map(circleCard).join('') || '<p class="mu">Aucun cercle.</p>'}</section>`;
  if (adminSub === 'journal') return head + journalHtml();
  if (adminSub === 'ad') return head + adAdminHtml();
  return head + `<section class="card"><h3>👤 Comptes (${adminData.accounts.length})</h3>
      <input id="afilter" placeholder="🔎 Rechercher un nom ou un e-mail" value="${esc(adminFilter)}" style="width:100%">
      ${accounts.map(accRow).join('') || '<p class="mu">Aucun compte.</p>'}
    </section>`;
}

// ---------- Journal des actions (admin) ----------
const ACTIONS = {
  'connexion': '🔑 Connexion',
  'compte.creation': '🆕 Création du compte', 'compte.consentement': '📜 Acceptation des conditions', 'compte.nom': '✏️ Changement de nom',
  'compte.mot_de_passe': '🔒 Mot de passe changé', 'compte.export': '📦 Export des données', 'compte.suppression': '🗑️ Compte supprimé',
  'compte.photo': '📷 Photo de profil',
  'creneau.ajout': '➕ Créneau ajouté', 'creneau.modification': '✏️ Créneau modifié', 'creneau.suppression': '🗑️ Créneau retiré',
  'creneau.recurrence': '🔁 Créneaux récurrents',
  'garde.validation': '👉 Validation', 'garde.confirmation': '✅ Garde confirmée', 'garde.retrait': '↩️ Validation retirée',
  'garde.annulation': '❌ Garde annulée', 'garde.positionnement': '🙋 Positionnement',
  'cercle.creation': '👥 Cercle créé', 'cercle.renommage': '✏️ Cercle renommé', 'cercle.retrait_membre': '🚪 Membre retiré',
  'cercle.depart': '🚪 Départ du cercle', 'cercle.suppression': '🗑️ Cercle supprimé',
  'invitation.creation': '🔗 Invitation créée', 'invitation.acceptation': '💌 Invitation acceptée', 'invitation.annulation': '🚫 Invitation annulée',
  'admin.activation': '✅ Compte réactivé', 'admin.desactivation': '⛔ Compte désactivé', 'admin.droits_donnes': '🛡️ Droits d\'admin donnés',
  'admin.droits_retires': '🛡️ Droits d\'admin retirés', 'admin.renommage': '✏️ Compte renommé', 'admin.photo': '📷 Photo changée',
  'admin.cercle_renommage': '✏️ Cercle renommé', 'admin.cercle_ajout': '➕ Ajout à un cercle', 'admin.cercle_retrait': '🚪 Retrait d\'un cercle',
  'admin.cercle_suppression': '🗑️ Cercle supprimé', 'admin.encart': '📣 Encart modifié', 'admin.idee_suppression': '🗑️ Idée supprimée',
  'systeme.relance': '⏰ Relance automatique', 'systeme.purge': '🧹 Purge automatique',
};
const CATEGORIES = [['', 'Toutes les actions'], ['connexion', '🔑 Connexions'], ['compte', '👤 Comptes'], ['creneau', '📅 Créneaux'],
  ['garde', '🔒 Gardes'], ['cercle', '👥 Cercles'], ['invitation', '🔗 Invitations'], ['admin', '🛡️ Administration'], ['systeme', '⚙️ Système']];
const DETAIL_LABELS = { role: 'rôle', invitation: 'avec invitation', creneau: 'créneau', enfants: 'enfants', tarif: 'tarif (€/h)', repas: 'repas inclus',
  jour: 'jour', besoin: 'besoin', dispo: 'dispo', invite_par: 'invité(e) par', ancien: 'ancien nom', membre: 'membre', expire: 'expire le',
  jours_semaine: 'jours', modifies: 'jours modifiés', ignores: 'jours ignorés', methode: 'méthode', supprimee: 'photo retirée',
  image: 'image', lien: 'lien', auteur: 'auteur', raison: 'raison', cgu: 'CGU', privacy: 'confidentialité',
  gardes: 'gardes', creneaux: 'créneaux', notifications: 'notifications', invitations: 'invitations', journal: 'journal' };
function detailValue(k, v) {
  if (v === true) return 'oui';
  if (v === false) return 'non';
  if (k === 'jours_semaine' && Array.isArray(v)) return v.map(n => ['lun', 'mar', 'mer', 'jeu', 'ven', 'sam', 'dim'][n - 1]).join(', ');
  if (k === 'jour' && /^\d{4}-\d{2}-\d{2}$/.test(v)) return fr(v);
  if (k === 'expire') return frShort(v);
  if (k === 'methode') return { motdepasse: 'mot de passe', google: 'Google', lien: 'lien reçu par e-mail' }[v] || v;
  return String(v);
}
function journalHtml() {
  const accs = [...adminData.accounts].sort(byLabel);
  const filters = `<section class="card"><h3>📜 Journal des actions</h3>
    <p class="note">Toutes les actions importantes, non modifiables, conservées 1 an.</p>
    <div class="jfilters">
      <select id="jcat">${CATEGORIES.map(([k, l]) => `<option value="${k}" ${journal.category === k ? 'selected' : ''}>${l}</option>`).join('')}</select>
      <select id="jactor"><option value="">Tout le monde</option>${accs.map(a => `<option value="${a.id}" ${journal.actor === a.id ? 'selected' : ''}>${esc(a.label)}</option>`).join('')}</select>
      <input id="jsearch" placeholder="🔎 Rechercher (nom, cercle, date…)" value="${esc(journal.search)}">
      <button data-act="jsearch">Rechercher</button>
    </div></section>`;
  if (!journal.items) return filters + '<p class="mu">Chargement du journal…</p>';
  if (!journal.items.length) return filters + '<p class="mu">Aucune action ne correspond.</p>';
  let html = '', lastDay = '';
  for (const it of journal.items) {
    const d = new Date(it.ts), day = d.toLocaleDateString('fr-FR', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });
    if (day !== lastDay) { html += `<div class="day-h">${day}</div>`; lastDay = day; }
    const det = Object.entries(it.details || {}).filter(([k, v]) => !['partner_id', 'invitation_id'].includes(k) && v !== null && v !== '')
      .map(([k, v]) => `${DETAIL_LABELS[k] || k} : ${esc(detailValue(k, v))}`).join(' · ');
    html += `<div class="jrow ${it.is_admin_action ? 'adm' : ''} ${it.action.split('.')[0]}">
      <span class="jt">${d.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}</span>
      <div class="jb"><b>${ACTIONS[it.action] || esc(it.action)}</b>${it.object_label ? ` — ${esc(it.object_label)}` : ''}
        <small>par ${it.actor_id ? `<button class="link jwho" data-act="jactor" data-id="${it.actor_id}">${esc(it.actor_label || '?')}</button>` : esc(it.actor_label || 'Système')}${it.actor_role ? ` (${it.actor_role})` : ''}${it.is_admin_action ? ' <span class="role-chip admin">admin</span>' : ''}</small>
        ${det ? `<small class="jd">${det}</small>` : ''}</div>
    </div>`;
  }
  return filters + `<section class="card">${html}${journal.next ? '<div class="actions"><button data-act="jmore">Charger plus</button></div>' : ''}</section>`;
}

function adAdminHtml() {
  const cur = adCache && S.ad && adCache.v === S.ad.v ? adCache : { image: null, link: null };
  const d = adDraft || {};
  const image = d.image !== undefined ? d.image : cur.image;
  const link = d.link !== undefined ? d.link : (cur.link || '');
  const changed = d.image !== undefined || (d.link !== undefined && d.link !== (cur.link || ''));
  return `<section class="card ad-admin"><h3>📣 Encart publicitaire</h3>
    <p class="mu">Affiché en haut de l'appli pour tout le monde. Image au format bandeau conseillé (ex. 900 × 250).</p>
    <div class="preview">${image ? `<div class="ad-slot ad-on"><img src="${esc(image)}" alt=""><span class="ad-tag">Annonce</span></div>` : '<div class="ad-slot">📣 Espace annonces du quartier (vide)</div>'}</div>
    <div class="row-btns"><button data-act="ad-photo">📷 ${image ? 'Changer l\'image' : 'Choisir une image'}</button>${image ? '<button data-act="ad-noimg">Retirer l\'image</button>' : ''}</div>
    <input id="adlink" type="url" inputmode="url" placeholder="Lien (https://…) ouvert au toucher de l'annonce" value="${esc(link)}">
    <div class="actions"><button class="primary" data-act="ad-save" ${changed ? '' : 'disabled'}>Enregistrer l'encart</button></div>
  </section>`;
}

async function adminCall(fn, params, msg) {
  if (busy) return;
  busy = true;
  try { adminData = await rpc(fn, params); if (msg) toast(msg); loadPhotos(); render(); }
  catch {} finally { busy = false; }
}
async function circleCall(fn, params, msg) {
  if (busy) return false;
  busy = true;
  try { circles = await rpc(fn, params); if (msg) toast(msg); await refresh(); return true; }
  catch { return false; } finally { busy = false; }
}
async function ideaCall(fn, params, msg) {
  if (busy) return false;
  busy = true;
  try { ideas = await rpc(fn, params); if (msg) toast(msg); render(); return true; }
  catch { return false; } finally { busy = false; }
}

// ---------- Changement de mois (boutons et glissement) ----------
function moveMonth(n) {
  cursor.setMonth(cursor.getMonth() + n);
  slide = n > 0 ? 'from-right' : 'from-left';
  render();
}
let touch = null;
document.addEventListener('touchstart', e => {
  if (sheet || !e.target.closest('#grid') || e.touches.length !== 1) { touch = null; return; }
  touch = { x: e.touches[0].clientX, y: e.touches[0].clientY, t: Date.now() };
}, { passive: true });
document.addEventListener('touchend', e => {
  if (!touch) return;
  const dx = e.changedTouches[0].clientX - touch.x, dy = e.changedTouches[0].clientY - touch.y;
  const quick = Date.now() - touch.t < 800;
  touch = null;
  if (quick && Math.abs(dx) > 50 && Math.abs(dx) > 1.5 * Math.abs(dy)) moveMonth(dx < 0 ? 1 : -1);
});

// ---------- Événements ----------
document.addEventListener('change', e => {
  const t = e.target;
  if (t.id === 'pmonth' && sheet?.type === 'pack') { sheet.month = t.value; render(); }
  if (t.id === 'jcat') { journal.category = t.value; journal.items = null; render(); loadJournal(); }
  if (t.id === 'jactor') { journal.actor = t.value; journal.items = null; render(); loadJournal(); }
});
document.addEventListener('keydown', e => {
  if (e.key === 'Enter' && e.target.id === 'jsearch') { e.preventDefault(); journal.items = null; render(); loadJournal(); }
});

document.addEventListener('submit', e => {
  const f = e.target.closest('form[data-form]');
  if (!f) return;
  e.preventDefault();
  if (f.dataset.form === 'auth') authSubmit(f);
  if (f.dataset.form === 'onboarding') profileCreate(f);
  if (f.dataset.form === 'password') changePassword(f);
});

document.addEventListener('input', e => {
  const t = e.target, dr = sheet?.draft;
  if (dr && t.id === 'ds') { const v = parseHm(t.value); if (v != null) dr.s = v; }
  if (dr && t.id === 'de') { const v = parseHm(t.value); if (v != null) dr.e = v; }
  if (dr && t.id === 'dr') dr.rate = t.value;
  if (dr && t.id === 'dph') dr.phone = t.value;
  if (dr && t.id === 'dad') dr.address = t.value;
  if (t.id === 'rfrom') sheet.from = t.value;
  if (t.id === 'rto') sheet.to = t.value;
  if (t.id === 'idea') { ideaDraft = t.value; const c = $('#idea-count'); if (c) c.textContent = `${t.value.length}/200`; }
  if (t.id === 'cname') circleDraft = t.value;
  if (t.id === 'afilter') { adminFilter = t.value; const pos = t.selectionStart; render(); const n = $('#afilter'); if (n) { n.focus(); n.setSelectionRange(pos, pos); } }
  if (t.dataset.aname) nameDrafts[t.dataset.aname] = t.value;
  if (t.id === 'jsearch') journal.search = t.value;
  if (t.dataset.cname) nameDrafts['c' + t.dataset.cname] = t.value;
  if (t.id === 'adlink') {
    adDraft = { ...(adDraft || {}), link: t.value.trim() };
    const b = document.querySelector('[data-act=ad-save]'); if (b) b.disabled = false;
  }
  const save = document.querySelector('[data-act=dsave]');
  if (save && sheet?.type === 'day') {
    const ch = draftChanged(dr, S.mine[sheet.date] || null);
    save.disabled = !ch; save.textContent = ch ? 'Enregistrer' : '✓ Enregistré';
  }
});

document.addEventListener('click', async e => {
  const el = e.target.closest('[data-act]');
  if (!el) return;
  const a = el.dataset.act, d = el.dataset;
  switch (a) {
    case 'noop': return;
    // --- connexion
    case 'auth-mode': authMode = d.mode; return render();
    case 'google': return googleSignIn();
    case 'logout-now': return sb.auth.signOut();
    case 'logout': if (confirm('Se déconnecter de cet appareil ?')) logout(); return;
    case 'consent-accept':
      try { SESS = await rpc('garde_consent', { p_cgu: SESS.legal.cgu, p_privacy: SESS.legal.privacy }); sheet = null; toast('Merci !'); render(); } catch {}
      return;
    case 'invite-accept':
      if (await circleCall('garde_invite_accept', { p_token: invite.token }, `🎉 Bienvenue dans le cercle « ${invite.preview.circle} » !`)) { clearInvite(); sheet = null; tab = 'circles'; render(); }
      return;
    case 'invite-ignore': clearInvite(); sheet = null; return render();
    case 'paste-invite': {
      const v = ($('#pinvite')?.value || '').trim();
      const m = v.match(/invite=([A-Za-z0-9]+)/) || v.match(/^([A-Za-z0-9]{32,})$/);
      if (!m) return toast('Ce n\'est pas un lien d\'invitation : il doit contenir « #invite= ».');
      invite.token = m[1]; store.set(NS + 'invite', m[1]);
      await loadInvitePreview();
      if (!invite.preview?.valid) toast(invite.preview?.reason || 'Lien d\'invitation inconnu.');
      return render();
    }
    // --- navigation
    case 'backdrop': if (sheet?.type === 'consent') return; sheet = null; render(); return refresh();
    case 'close': sheet = null; render(); return refresh();
    case 'prev': return moveMonth(-1);
    case 'next': return moveMonth(1);
    case 'focus': focus = d.id || null; return render();
    case 'tab':
      tab = d.tab; store.set(NS + 'tab', tab); window.scrollTo(0, 0);
      if (tab === 'ideas') loadIdeas();
      if (tab === 'circles') loadCircles();
      if (tab === 'admin') loadAdmin();
      return render();
    case 'profile':
      sheet = { type: 'profile' }; render();
      // compte avec mot de passe, ou créé uniquement avec Google ?
      sb.auth.getUser().then(({ data }) => {
        const providers = data?.user?.app_metadata?.providers || [data?.user?.app_metadata?.provider];
        const had = hasPassword; hasPassword = providers.includes('email');
        if (had !== hasPassword && sheet?.type === 'profile') render();
      }).catch(() => {});
      return;
    case 'password': sheet = { type: 'password' }; return render();
    case 'export': {
      if (busy) return;
      busy = true;
      try {
        const data = await rpc('garde_export_my_data');
        const a = document.createElement('a');
        a.href = URL.createObjectURL(new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' }));
        a.download = `magic-babysitt-mes-donnees-${iso(new Date())}.json`;
        document.body.appendChild(a); a.click(); a.remove();
        setTimeout(() => URL.revokeObjectURL(a.href), 5000);
        toast('📦 Tes données ont été téléchargées');
      } catch {} finally { busy = false; }
      return;
    }
    case 'delete-account': {
      const answer = prompt(`⚠️ Suppression DÉFINITIVE de ton compte.

• Tes gardes à venir seront annulées (les personnes concernées seront prévenues).
• Tes gardes passées resteront chez l'autre partie sous le nom « Compte supprimé ».
• Ton profil, tes créneaux, ta photo, tes notifications et tes idées seront effacés.
• Les cercles dont tu es la dernière famille seront supprimés.

Pense à exporter tes données avant si tu veux les garder.

Écris SUPPRIMER pour confirmer :`);
      if (answer === null) return;
      try { await rpc('garde_delete_account', { p_confirm: answer }); } catch { return; }
      await sb.auth.signOut({ scope: 'local' });
      ['tab', 'photos', 'seen', 'ad', 'invite'].forEach(k => store.del(NS + k));
      authMode = 'sent';
      authMsg = '🗑️ Ton compte a été supprimé. Merci d\'avoir utilisé Magic Babysitt.';
      view = 'auth'; sheet = null; render();
      return;
    }
    case 'rename': {
      const n = prompt('Ton nom affiché :', S.me.label);
      if (n && n.trim() !== S.me.label) { try { SESS = await rpc('garde_profile_rename', { p_label: n }); toast('✏️ Nom modifié'); await refresh(); } catch {} }
      return;
    }
    // --- calendrier
    case 'day':
      if (editable(d.date)) { sheet = { type: 'day', date: d.date, draft: newDraft(S.mine[d.date]) }; render(); }
      else toast(`Les jours de plus de ${EDIT_DAYS} jours ne sont plus modifiables.`);
      return;
    case 'recur':
      sheet = { type: 'recur', draft: { ...newDraft(null), slot: 'sortie' }, dows: [], from: S.today, to: addDays(S.today, 90) };
      return render();
    case 'dow': { const n = +d.dow; sheet.dows = sheet.dows.includes(n) ? sheet.dows.filter(x => x !== n) : [...sheet.dows, n]; return render(); }
    case 'dslot': {
      const dr = sheet.draft;
      dr.slot = d.slot === 'none' ? null : d.slot;
      if (PRESETS[dr.slot]) [dr.s, dr.e] = PRESETS[dr.slot];
      return render();
    }
    case 'kids': { const dr = sheet.draft; dr.kids = Math.min(10, Math.max(1, dr.kids + +d.d)); return render(); }
    case 'meal': sheet.draft.meal = !sheet.draft.meal; return render();
    case 'dsave': {
      const dr = sheet.draft;
      if (dr.slot === 'custom' && dr.e % 1440 === dr.s % 1440) return toast("L'heure de fin doit être différente de l'heure de début");
      const res = await act('garde_set_slot', { p_date: sheet.date, ...draftParams(dr) });
      if (res && sheet?.type === 'day') {
        sheet.draft = newDraft(S.mine[sheet.date]); render();
        toast(!dr.slot ? 'Créneau retiré' : isFam() && S.mine[sheet.date]?.urgent ? '⚠️ Besoin dans moins de 48 h : alerte urgente envoyée aux nounous de tes cercles' : '✓ Créneau enregistré');
      }
      return;
    }
    case 'recur-apply': {
      if (!sheet.dows.length) return toast('Choisis au moins un jour de la semaine');
      const res = await act('garde_set_recurring', { p_weekdays: [...sheet.dows].sort(), p_from: sheet.from, p_to: sheet.to, ...draftParams(sheet.draft) });
      if (res) {
        const { changed, locked } = res.result;
        toast(`${changed} jour${changed > 1 ? 's' : ''} mis à jour${locked ? `, ${locked} ignoré${locked > 1 ? 's' : ''} (garde validée)` : ''}`);
        sheet = null; render();
      }
      return;
    }
    case 'lock': return act('garde_lock', { p_date: sheet.date, p_partner: d.partner });
    case 'pack': sheet = { type: 'pack', month: d.month }; return render();
    case 'pack-open': printView = { month: sheet.month, partner: d.partner }; sheet = null; window.scrollTo(0, 0); return render();
    case 'pack-back': printView = null; render(); return;
    case 'pack-print': {
      const who = printView.partner === 'all' ? 'tous' : plabel(printView.partner);
      const name = `Recap-garde-${printView.month}-${S.me.label}-${who}`.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^A-Za-z0-9-]+/g, '-');
      const old = document.title; document.title = name;    // nom proposé pour le fichier PDF
      setTimeout(() => { window.print(); setTimeout(() => { document.title = old; }, 1000); }, 50);
      return;
    }
    case 'position': {
      const res = await act('garde_position', { p_date: d.date, p_family: d.partner });
      if (res) {
        if (sheet?.type === 'day' && sheet.date === d.date) { sheet.draft = newDraft(S.mine[d.date]); render(); }   // dispo créée ou élargie
        toast(`🙋 C'est noté : ${plabel(d.partner)} est prévenue, il reste à sa validation.`);
      }
      return;
    }
    case 'unlock': {
      const b = S.bookings.find(x => x.day === sheet.date && x.partner === d.partner);
      if (b && b.mine && b.theirs && !confirm(`Annuler la garde confirmée du ${fr(sheet.date)} avec ${plabel(d.partner)} ?\nUne notification d'annulation lui sera envoyée.`)) return;
      return act('garde_unlock', { p_date: sheet.date, p_partner: d.partner });
    }
    // --- notifications
    case 'ack': return act('garde_read', { p_ids: [d.id] });
    case 'readall': return act('garde_read', { p_ids: null });
    case 'bell': {
      if (tab !== 'cal') { tab = 'cal'; render(); }
      $('#notifs')?.scrollIntoView({ behavior: 'smooth' });
      const ids = S.notifications.filter(n => !n.read && n.type !== 'cancel').map(n => n.id);
      if (ids.length) await act('garde_read', { p_ids: ids });
      return;
    }
    // --- cercles
    case 'csugg': circleDraft = d.v; render(); { const i = $('#cname'); if (i) { i.focus(); i.setSelectionRange(i.value.length, i.value.length); } } return;
    case 'ccreate':
      if (!circleDraft.trim()) return toast('Donne un nom au cercle');
      if (await circleCall('garde_circle_create', { p_name: circleDraft }, '👥 Cercle créé')) { circleDraft = ''; render(); }
      return;
    case 'crename': {
      const c = circles.find(x => String(x.id) === d.c);
      const n = prompt('Nouveau nom du cercle :', c.name);
      if (n && n.trim() !== c.name) circleCall('garde_circle_rename', { p_circle: +d.c, p_name: n }, '✏️ Cercle renommé');
      return;
    }
    case 'cremove': {
      const c = circles.find(x => String(x.id) === d.c), m = c.members.find(x => x.id === d.p);
      if (confirm(`Retirer ${m.label} du cercle « ${c.name} » ?\nSes propositions en attente avec les membres du cercle seront retirées (les gardes confirmées sont conservées).`)) {
        circleCall('garde_circle_remove', { p_circle: +d.c, p_profile: d.p }, 'Membre retiré');
      }
      return;
    }
    case 'cleave': {
      const c = circles.find(x => String(x.id) === d.c);
      if (confirm(`Quitter le cercle « ${c.name} » ?${isFam() && c.members.filter(m => m.role === 'famille').length === 1 ? '\nTu es la dernière famille : le cercle sera supprimé.' : ''}`)) {
        circleCall('garde_circle_leave', { p_circle: +d.c }, 'Tu as quitté le cercle');
      }
      return;
    }
    case 'invite': {
      if (busy) return;
      busy = true;
      try {
        const r = await rpc('garde_invite_create', { p_circle: +d.c, p_role: d.role });
        sheet = { type: 'share', link: `${APP_URL}#invite=${r.token}`, role: r.role, circle: r.circle, expires_at: r.expires_at };
        render(); loadCircles();
      } catch {} finally { busy = false; }
      return;
    }
    case 'irevoke': if (confirm('Annuler ce lien d\'invitation ? Il ne fonctionnera plus.')) circleCall('garde_invite_revoke', { p_id: +d.id }, 'Invitation annulée'); return;
    case 'share-native':
      try { await navigator.share({ title: `Invitation ${APP}`, text: `Rejoins notre cercle « ${sheet.circle} » sur ${APP} :`, url: sheet.link }); } catch {}
      return;
    // --- idées
    case 'idea-add': {
      const t = ideaDraft.trim();
      if (!t) return toast('Écris ton idée avant de l\'envoyer');
      if (await ideaCall('garde_idea_add', { p_text: t }, '💡 Merci pour ton idée !')) { ideaDraft = ''; render(); }
      return;
    }
    case 'idea-vote': return ideaCall('garde_idea_vote', { p_id: +d.id });
    case 'idea-del': if (confirm('Supprimer cette idée ?')) ideaCall('garde_idea_delete', { p_id: +d.id }, 'Idée supprimée'); return;
    // --- photos
    case 'photo': uploadTarget = d.id || null; return $('#file').click();
    case 'photo-del':
      try { await rpc('garde_set_photo', { p_photo: null }); toast('Photo retirée'); await refresh(); } catch {}
      return;
    // --- appli et notifications push
    case 'install': if (installEvt) { installEvt.prompt(); installEvt = null; render(); } return;
    case 'push-on': return subscribePush(false);
    case 'push-off': {
      const sub = await currentSub();
      if (sub) { await rpc('garde_push_unsubscribe', { p_endpoint: sub.endpoint }, { quiet: true }).catch(() => {}); await sub.unsubscribe().catch(() => {}); }
      pushOn = false; toast('Notifications désactivées sur cet appareil'); return render();
    }
    case 'push-test': await act('garde_push_test'); return toast('Test envoyé : une notification va arriver');
    case 'copy':
      try { await navigator.clipboard.writeText(d.text); toast('Copié !'); } catch { prompt('Copie ce texte :', d.text); }
      return;
    // --- administration
    case 'asub':
      adminSub = d.sub; window.scrollTo(0, 0);
      if (adminSub === 'journal' && !journal.items) loadJournal();
      return render();
    case 'jactor':
      adminSub = 'journal'; journal.actor = d.id; journal.items = null; window.scrollTo(0, 0); render();
      return loadJournal();
    case 'jsearch': journal.items = null; render(); return loadJournal();
    case 'jmore': return loadJournal(true);
    case 'arename': {
      const acc = adminData.accounts.find(x => x.id === d.id);
      await adminCall('garde_admin_rename', { p_id: d.id, p_label: nameDrafts[d.id] ?? acc.label }, '💾 Nom enregistré');
      delete nameDrafts[d.id]; return render();
    }
    case 'aactive': {
      const acc = adminData.accounts.find(x => x.id === d.id);
      if (acc.active && !confirm(`Désactiver « ${acc.label} » ?\nCette personne ne pourra plus utiliser l'appli, disparaîtra des listes, et ses gardes à venir seront annulées (avec notification).`)) return;
      return adminCall('garde_admin_set_active', { p_id: d.id, p_active: !acc.active }, acc.active ? '⛔ Compte désactivé' : '✅ Compte réactivé');
    }
    case 'aadmin': {
      const acc = adminData.accounts.find(x => x.id === d.id);
      if (!confirm(acc.is_admin ? `Retirer les droits d'administration à « ${acc.label} » ?` : `Donner les droits d'administration à « ${acc.label} » ?\nCette personne pourra gérer tous les comptes et cercles.`)) return;
      await adminCall('garde_admin_set_admin', { p_id: d.id, p_admin: !acc.is_admin }, acc.is_admin ? 'Droits retirés' : '🛡️ Droits d\'admin donnés');
      if (d.id === S.me.id) { SESS = await rpc('garde_session'); render(); }
      return;
    }
    case 'acrename': {
      const c = adminData.circles.find(x => String(x.id) === d.c);
      await adminCall('garde_admin_circle_rename', { p_circle: +d.c, p_name: nameDrafts['c' + d.c] ?? c.name }, '💾 Cercle renommé');
      delete nameDrafts['c' + d.c]; return render();
    }
    case 'acadd': {
      const sel = document.querySelector(`[data-cadd="${d.c}"]`);
      if (!sel || !sel.value) return toast('Choisis un compte à ajouter');
      return adminCall('garde_admin_circle_add', { p_circle: +d.c, p_id: sel.value }, 'Membre ajouté');
    }
    case 'acremove': {
      const c = adminData.circles.find(x => String(x.id) === d.c), m = c.members.find(x => x.id === d.p);
      if (confirm(`Retirer ${m.label} du cercle « ${c.name} » ?`)) adminCall('garde_admin_circle_remove', { p_circle: +d.c, p_id: d.p }, 'Membre retiré');
      return;
    }
    case 'acdelete': {
      const c = adminData.circles.find(x => String(x.id) === d.c);
      if (confirm(`Supprimer le cercle « ${c.name} » ? Ses membres ne partageront plus ce cercle.`)) adminCall('garde_admin_circle_delete', { p_circle: +d.c }, 'Cercle supprimé');
      return;
    }
    case 'ad-photo': uploadTarget = 'ad'; return $('#file').click();
    case 'ad-noimg': adDraft = { ...(adDraft || {}), image: '' }; return render();
    case 'ad-save': {
      const ad = adDraft || {};
      if (ad.link && !/^https?:\/\//i.test(ad.link)) return toast('Le lien doit commencer par https://');
      if (busy) return;
      busy = true;
      try {
        adCache = await rpc('garde_admin_set_ad', { p_image: ad.image === undefined ? null : ad.image, p_link: ad.link === undefined ? null : ad.link });
        store.set(NS + 'ad', adCache); S.ad = { v: adCache.v, link: adCache.link, has_image: adCache.has_image };
        adDraft = null; toast('📣 Encart enregistré'); render();
      } catch {} finally { busy = false; }
      return;
    }
  }
});

window.addEventListener('beforeinstallprompt', e => { e.preventDefault(); installEvt = e; if (view === 'app') render(); });
if ('serviceWorker' in navigator) navigator.serviceWorker.register('sw.js').catch(() => {});

boot();
setInterval(() => {
  // pas de mise à jour automatique pendant qu'un panneau est ouvert, ni pendant une saisie
  if (view !== 'app' || sheet || printView || tab === 'admin' || document.visibilityState !== 'visible') return;
  if (/^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement?.tagName || '')) return;
  refresh();
}, 10000);
document.addEventListener('visibilitychange', () => document.visibilityState === 'visible' && view === 'app' && !sheet && refresh());
