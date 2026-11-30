-- =====================================================================
--  ✨ Magic Babysitt — script Supabase (v8 : comptes, cercles, alertes, journal, RGPD)
--  Installation : les 3 lignes de supabase-install.sql (SQL Editor > Run).
--  Rejouable sans perte de données. La 1re exécution supprime l'ancien modèle
--  à codes d'accès (v1 à v4) : remise à zéro unique, prévue pour cette version.
--
--  Après la 1re installation, définir l'administrateur principal (une seule fois,
--  hors du dépôt) :
--    insert into garde_config (key, value) values ('root_admin_email', 'adresse@exemple.fr')
--    on conflict (key) do update set value = excluded.value;
-- =====================================================================

-- ---------------------------------------------------------------------
--  0. Remise à zéro unique : suppression de l'ancien modèle à codes d'accès
-- ---------------------------------------------------------------------
do $$
declare f regprocedure;
begin
  if to_regclass('public.garde_codes') is not null then
    for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
             where n.nspname = 'public' and p.proname like 'garde\_%' loop
      execute 'drop function if exists ' || f || ' cascade';
    end loop;
    drop table if exists garde_idea_votes, garde_ideas, garde_push_subs, garde_notifs, garde_bookings,
      garde_slots, garde_codes, garde_days, garde_keys, garde_notifications cascade;
    -- les anciens abonnements push et l'ancien encart ne sont plus valables
    if to_regclass('public.garde_config') is not null then
      delete from garde_config where key in ('vapid_req');
    end if;
  end if;
end $$;

-- Requêtes HTTP sortantes (pour les notifications push)
do $$ begin
  create extension if not exists pg_net;
exception when others then raise notice 'pg_net indisponible : notifications push désactivées';
end $$;

-- ---------------------------------------------------------------------
--  1. Créneaux : minutes depuis minuit (fin > 1440 = après minuit)
-- ---------------------------------------------------------------------
create or replace function garde_preset_start(s text) returns int
language sql immutable as $$ select case s when 'sortie' then 1050 when 'soiree' then 1170 when 'complete' then 1050 end $$;
create or replace function garde_preset_end(s text) returns int
language sql immutable as $$ select case s when 'sortie' then 1170 when 'soiree' then 1410 when 'complete' then 1410 end $$;

-- ---------------------------------------------------------------------
--  2. Tables
-- ---------------------------------------------------------------------
create table if not exists garde_config (key text primary key, value text, updated timestamptz not null default now());

-- Une personne = un compte Supabase Auth = un profil = un rôle (famille OU nounou), définitif
create table if not exists garde_profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  role text not null check (role in ('famille', 'nounou')),
  label text not null check (length(trim(label)) between 1 and 60),   -- nom affiché
  photo text,                                  -- vignette (JPEG en data URL, ~10 Ko)
  photo_v int not null default 0,              -- version, pour le cache côté appli
  active boolean not null default true,
  kids_default int, rate_default numeric(6,2), meal_default boolean,  -- famille : dernières valeurs saisies
  phone_default text, address_default text,
  created_at timestamptz not null default now()
);

-- Administrateurs ajoutés par un admin (l'admin principal est défini par garde_config.root_admin_email)
create table if not exists garde_admins (
  profile_id uuid primary key references garde_profiles (id) on delete cascade,
  granted_by uuid references garde_profiles (id) on delete set null,
  granted_at timestamptz not null default now()
);

-- Acceptation des documents légaux (historique : document, version, date)
create table if not exists garde_consents (
  profile_id uuid not null references garde_profiles (id) on delete cascade,
  doc text not null,
  version text not null,
  accepted_at timestamptz not null default now(),
  primary key (profile_id, doc, version)
);

-- Cercles de confiance : toutes les familles d'un cercle en sont co-propriétaires
create table if not exists garde_circles (
  id serial primary key,
  name text not null check (length(trim(name)) between 1 and 60),
  created_by uuid references garde_profiles (id) on delete set null,
  created_at timestamptz not null default now()
);
create table if not exists garde_circle_members (
  circle_id int not null references garde_circles (id) on delete cascade,
  profile_id uuid not null references garde_profiles (id) on delete cascade,
  invited_by uuid references garde_profiles (id) on delete set null,
  joined_at timestamptz not null default now(),
  primary key (circle_id, profile_id)
);
create index if not exists garde_circle_members_profile on garde_circle_members (profile_id);

-- Invitations : lien à usage unique, 7 jours, seul le hachage du jeton est stocké
create table if not exists garde_invites (
  id serial primary key,
  token_hash text not null unique,
  circle_id int not null references garde_circles (id) on delete cascade,
  role text not null check (role in ('famille', 'nounou')),
  created_by uuid references garde_profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  used_by uuid references garde_profiles (id) on delete set null,
  used_at timestamptz,
  revoked_at timestamptz
);

create table if not exists garde_slots (       -- besoin (famille) ou dispo (nounou) d'un jour
  profile_id uuid not null references garde_profiles (id) on delete cascade,
  day date not null,
  slot text not null check (slot in ('sortie', 'soiree', 'complete', 'custom')),
  start_min int not null,
  end_min int not null,
  kids int, rate numeric(6,2), meal boolean,   -- famille : conditions
  phone text, address text,                    -- famille : coordonnées (montrées à la nounou le jour J)
  primary key (profile_id, day)
);

create table if not exists garde_bookings (    -- validation d'une paire famille / nounou sur un jour
  id serial primary key,
  day date not null,
  family_id uuid not null references garde_profiles (id) on delete cascade,
  nanny_id uuid not null references garde_profiles (id) on delete cascade,
  slot text not null check (slot in ('sortie', 'soiree', 'complete', 'custom')),
  start_min int not null,
  end_min int not null,
  kids int, rate numeric(6,2), meal boolean,
  lock_family boolean not null default false,
  lock_nanny boolean not null default false,
  unique (day, family_id, nanny_id)
);
create index if not exists garde_bookings_nanny on garde_bookings (nanny_id, day);
-- Suppression d'un compte : ses gardes passées restent chez l'autre partie (« Compte supprimé »)
alter table garde_bookings alter column family_id drop not null, alter column nanny_id drop not null;
alter table garde_bookings drop constraint if exists garde_bookings_family_id_fkey;
alter table garde_bookings add constraint garde_bookings_family_id_fkey foreign key (family_id) references garde_profiles (id) on delete set null;
alter table garde_bookings drop constraint if exists garde_bookings_nanny_id_fkey;
alter table garde_bookings add constraint garde_bookings_nanny_id_fkey foreign key (nanny_id) references garde_profiles (id) on delete set null;
alter table garde_slots add column if not exists reminded_at timestamptz;   -- famille : alerte « moins de 48 h » déjà envoyée

create table if not exists garde_notifs (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid not null references garde_profiles (id) on delete cascade,
  type text not null,          -- lock | unlock | confirmed | change | cancel | test | circle
  day date,
  text text not null,
  ts timestamptz not null default now(),
  read boolean not null default false
);
create index if not exists garde_notifs_recipient on garde_notifs (recipient_id, ts desc);

create table if not exists garde_push_subs (   -- appareils abonnés aux notifications push
  endpoint text primary key,
  profile_id uuid not null references garde_profiles (id) on delete cascade,
  p256dh text not null,
  auth text not null,
  last_seen timestamptz not null default now()
);

create table if not exists garde_ideas (       -- boîte à idées
  id serial primary key,
  author_id uuid not null references garde_profiles (id) on delete cascade,
  text text not null check (length(text) between 1 and 200),
  created_at timestamptz not null default now()
);
create table if not exists garde_idea_votes (
  idea_id int not null references garde_ideas (id) on delete cascade,
  profile_id uuid not null references garde_profiles (id) on delete cascade,
  primary key (idea_id, profile_id)
);

-- Journal des actions : qui, quoi, quand, sur quel objet. Jamais modifiable (sauf purge après 1 an).
create table if not exists garde_audit (
  id bigserial primary key,
  at timestamptz not null default now(),
  actor_id uuid,                  -- pas de clé étrangère : le journal survit à la suppression d'un compte
  actor_label text,               -- nom (ou e-mail) au moment de l'action ; « Système » pour les tâches planifiées
  actor_role text,
  is_admin_action boolean not null default false,
  action text not null,           -- catégorie.action, ex. garde.confirmation
  object_type text,
  object_id text,
  object_label text,
  details jsonb
);
create index if not exists garde_audit_at on garde_audit (id desc);
create index if not exists garde_audit_actor on garde_audit (actor_id, id desc);
create index if not exists garde_audit_action on garde_audit (action, id desc);

create or replace function garde_audit_guard() returns trigger
language plpgsql as $$
begin
  if coalesce(current_setting('garde.audit_purge', true), '') <> 'on' then
    raise exception 'Le journal des actions ne peut pas être modifié';
  end if;
  return case when tg_op = 'DELETE' then old else new end;   -- autorisé : purge ou anonymisation
end $$;
drop trigger if exists garde_audit_readonly on garde_audit;
create trigger garde_audit_readonly before update or delete on garde_audit for each row execute function garde_audit_guard();
drop trigger if exists garde_audit_no_truncate on garde_audit;
create trigger garde_audit_no_truncate before truncate on garde_audit for each statement execute function garde_audit_guard();

-- Personne n'accède directement aux tables : tout passe par les fonctions ci-dessous.
alter table garde_config enable row level security;
alter table garde_audit enable row level security;
alter table garde_profiles enable row level security;
alter table garde_admins enable row level security;
alter table garde_consents enable row level security;
alter table garde_circles enable row level security;
alter table garde_circle_members enable row level security;
alter table garde_invites enable row level security;
alter table garde_slots enable row level security;
alter table garde_bookings enable row level security;
alter table garde_notifs enable row level security;
alter table garde_push_subs enable row level security;
alter table garde_ideas enable row level security;
alter table garde_idea_votes enable row level security;

insert into garde_config (key, value) values
  ('function_url', 'https://elrirlcfozrgsebhorqj.supabase.co/functions/v1/magic-push'),
  ('push_subject', 'https://nitmarseille.github.io/Projet-1/app/')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------
--  3. Fonctions internes
-- ---------------------------------------------------------------------
-- Versions en vigueur des documents légaux (à changer quand un document change : chacun devra ré-accepter)
create or replace function garde_legal_versions() returns jsonb
language sql immutable as $$ select '{"cgu": "2026-12-01", "privacy": "2026-12-01"}'::jsonb $$;

-- Le profil de la personne connectée (erreurs : 28000 = non connecté, MB001 = profil à créer, MB002 = désactivé)
create or replace function garde_me() returns garde_profiles
language plpgsql security definer set search_path = public as $$
declare c garde_profiles;
begin
  if auth.uid() is null then raise exception 'Connexion requise' using errcode = '28000'; end if;
  select * into c from garde_profiles where id = auth.uid();
  if not found then raise exception 'Profil à créer' using errcode = 'MB001'; end if;
  if not c.active then raise exception 'Ce compte est désactivé' using errcode = 'MB002'; end if;
  return c;
end $$;

create or replace function garde_auth_email(p_id uuid) returns text
language sql stable security definer set search_path = public as $$ select email from auth.users where id = p_id $$;

create or replace function garde_is_root(p_id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from auth.users u join garde_config c on c.key = 'root_admin_email'
                 where u.id = p_id and u.email_confirmed_at is not null and lower(u.email) = lower(trim(c.value))) $$;

create or replace function garde_is_admin(p_id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select p_id is not null and (garde_is_root(p_id) or exists (select 1 from garde_admins where profile_id = p_id)) $$;

create or replace function garde_require_admin() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not garde_is_admin(auth.uid()) then raise exception 'Réservé aux administrateurs'; end if;
end $$;

create or replace function garde_other_role(r text) returns text
language sql immutable as $$ select case r when 'famille' then 'nounou' else 'famille' end $$;

-- Deux personnes partagent-elles au moins un cercle ?
create or replace function garde_share_circle(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from garde_circle_members x join garde_circle_members y on y.circle_id = x.circle_id
                 where x.profile_id = a and y.profile_id = b) $$;

-- Règle centrale de visibilité : partenaire = rôle opposé, actif, au moins un cercle en commun
create or replace function garde_visible(me garde_profiles, other uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from garde_profiles p where p.id = other and p.role <> me.role and p.active)
     and garde_share_circle(me.id, other) $$;

create or replace function garde_today() returns date
language sql stable as $$ select (now() at time zone 'Europe/Paris')::date $$;

-- Un créneau est urgent quand il commence dans moins de 48 h (heure de Paris)
create or replace function garde_is_urgent(d date, s int) returns boolean
language sql stable as $$
  select ((d + make_interval(mins => s)) at time zone 'Europe/Paris') between now() and now() + interval '48 hours' $$;

create or replace function garde_covers(ns int, ne int, os int, oe int) returns boolean
language sql immutable as $$ select os <= ns and oe >= ne $$;

create or replace function garde_overlap(a_s int, a_e int, b_s int, b_e int) returns boolean
language sql immutable as $$ select a_s < b_e and b_s < a_e $$;

create or replace function garde_slot_label(s text) returns text
language sql immutable as $$
  select case s
    when 'sortie' then 'Sortie d''école (17h30–19h30)'
    when 'soiree' then 'Soirée (19h30–23h30)'
    when 'complete' then 'Soirée complète (17h30–23h30)' end $$;

create or replace function garde_hhmm(m int) returns text
language sql immutable as $$ select ((m / 60) % 24)::text || 'h' || case when m % 60 = 0 then '' else lpad((m % 60)::text, 2, '0') end $$;

create or replace function garde_slot_text(s text, a int, b int) returns text
language sql immutable as $$
  select case when s = 'custom' then 'Créneau spécial ' || garde_hhmm(a) || '–' || garde_hhmm(b) else garde_slot_label(s) end $$;

create or replace function garde_price(r numeric) returns text
language sql immutable as $$
  select case when r is null then null
              when r = trunc(r) then trunc(r)::text
              else replace(to_char(r, 'FM9990.00'), '.', ',') end || ' €/h' $$;

create or replace function garde_terms(k int, r numeric, m boolean) returns text
language sql immutable as $$
  select case when k is null then '' else
    ' — ' || k || ' enfant' || case when k > 1 then 's' else '' end || coalesce(', ' || garde_price(r), '')
    || case when m then ', repas inclus' else '' end end $$;

create or replace function garde_fr_date(d date) returns text
language sql immutable as $$
  select (array['dimanche','lundi','mardi','mercredi','jeudi','vendredi','samedi'])[extract(dow from d)::int + 1]
    || ' ' || extract(day from d)::int || ' '
    || (array['janvier','février','mars','avril','mai','juin','juillet','août','septembre','octobre','novembre','décembre'])[extract(month from d)::int] $$;

create or replace function garde_label(p_id uuid) returns text
language sql stable security definer set search_path = public as $$ select label from garde_profiles where id = p_id $$;

create or replace function garde_notify(p_to uuid, p_type text, p_day date, p_text text) returns void
language sql security definer set search_path = public as $$
  delete from garde_notifs where ts < now() - interval '90 days';
  insert into garde_notifs (recipient_id, type, day, text) values (p_to, p_type, p_day, p_text);
$$;

-- Écrire dans le journal (l'auteur est la personne connectée, ou « Système » pour les tâches planifiées)
create or replace function garde_log(p_action text, p_object_type text default null, p_object_id text default null,
  p_object_label text default null, p_details jsonb default null, p_admin boolean default false) returns void
language plpgsql security definer set search_path = public as $$
declare p garde_profiles;
begin
  select * into p from garde_profiles where id = auth.uid();
  insert into garde_audit (actor_id, actor_label, actor_role, is_admin_action, action, object_type, object_id, object_label, details)
  values (auth.uid(), coalesce(p.label, garde_auth_email(auth.uid()), case when auth.uid() is null then 'Système' end),
          p.role, p_admin, p_action, p_object_type, p_object_id, p_object_label, p_details);
end $$;

-- Garde « famille ↔ nounou » pour le libellé d'un objet du journal
create or replace function garde_pair_label(fam uuid, nan uuid) returns text
language sql stable security definer set search_path = public as $$ select garde_label(fam) || ' ↔ ' || garde_label(nan) $$;

create or replace function garde_check_date(p_date date) returns void
language plpgsql stable as $$
begin
  if p_date is null then raise exception 'Date invalide'; end if;
  if p_date < garde_today() - 7 then raise exception 'Ce jour est trop ancien : un jour reste modifiable 7 jours.'; end if;
end $$;

create or replace function garde_clean_name(p text, what text) returns text
language plpgsql immutable as $$
declare t text := trim(regexp_replace(coalesce(p, ''), '\s+', ' ', 'g'));
begin
  if length(t) = 0 or length(t) > 60 then raise exception '% invalide (1 à 60 caractères)', what; end if;
  return t;
end $$;

create or replace function garde_has_net() returns boolean
language sql stable as $$
  select exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                 where n.nspname = 'net' and p.proname = 'http_post') $$;

-- Quand deux personnes ne partagent plus de cercle : leurs propositions en attente tombent
-- (les gardes confirmées sont conservées).
create or replace function garde_drop_orphan_pending(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare b garde_bookings; other uuid;
begin
  for b in delete from garde_bookings bk
           where (bk.family_id = p_id or bk.nanny_id = p_id) and not (bk.lock_family and bk.lock_nanny)
             and not garde_share_circle(bk.family_id, bk.nanny_id)
           returning * loop
    other := case when b.family_id = p_id then b.nanny_id else b.family_id end;
    perform garde_notify(other, 'unlock', b.day, garde_label(p_id) || ' ne fait plus partie de vos cercles communs : la proposition du '
      || garde_fr_date(b.day) || ' est retirée.');
    perform garde_notify(p_id, 'unlock', b.day, 'Vous ne partagez plus de cercle avec ' || garde_label(other) || ' : la proposition du '
      || garde_fr_date(b.day) || ' est retirée.');
  end loop;
end $$;

-- Clé publique des notifications push (générée une fois par la fonction "magic-push")
create or replace function garde_vapid_public() returns text
language plpgsql security definer set search_path = public as $$
declare v_pub text; v_url text; v_req bigint; v_at timestamptz; v_status int; v_content text; v_json jsonb;
begin
  select value into v_pub from garde_config where key = 'vapid_public';
  if v_pub is not null then return v_pub; end if;
  select value into v_url from garde_config where key = 'function_url';
  if v_url is null or not garde_has_net() then return null; end if;

  select value::bigint, updated into v_req, v_at from garde_config where key = 'vapid_req';
  if v_req is not null then
    begin
      execute 'select status_code, content from net._http_response where id = $1' into v_status, v_content using v_req;
    exception when others then v_status := null;
    end;
    if v_status = 200 then
      begin v_json := v_content::jsonb; exception when others then v_json := null; end;
      if v_json ? 'publicKey' and v_json ? 'privateKey' then
        insert into garde_config (key, value) values
          ('vapid_public', v_json ->> 'publicKey'), ('vapid_private', (v_json -> 'privateKey')::text)
        on conflict (key) do update set value = excluded.value, updated = now();
        delete from garde_config where key = 'vapid_req';
        return v_json ->> 'publicKey';
      end if;
    end if;
    if v_at > now() - interval '1 minute' then return null; end if;
  end if;

  execute 'select net.http_post(url := $1, body := $2)' into v_req using v_url, '{"action":"keys"}'::jsonb;
  insert into garde_config (key, value) values ('vapid_req', v_req::text)
  on conflict (key) do update set value = excluded.value, updated = now();
  return null;
exception when others then return null;
end $$;

-- Envoi push à chaque nouvelle notification (si la personne a activé les notifications)
create or replace function garde_push_trigger() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_pub text; v_priv text; v_url text; v_subject text; v_subs jsonb;
begin
  select value into v_pub from garde_config where key = 'vapid_public';
  select value into v_priv from garde_config where key = 'vapid_private';
  select value into v_url from garde_config where key = 'function_url';
  select value into v_subject from garde_config where key = 'push_subject';
  if v_pub is null or v_priv is null or v_url is null or not garde_has_net() then return new; end if;
  select jsonb_agg(jsonb_build_object('endpoint', endpoint, 'keys', jsonb_build_object('p256dh', p256dh, 'auth', auth)))
    into v_subs from garde_push_subs where profile_id = new.recipient_id;
  if v_subs is null then return new; end if;
  begin
    execute 'select net.http_post(url := $1, body := $2)' using v_url, jsonb_build_object(
      'action', 'send',
      'vapid', jsonb_build_object('publicKey', v_pub, 'privateKey', v_priv::jsonb),
      'subject', v_subject,
      'subs', v_subs,
      'title', case new.type
        when 'cancel' then '❌ Garde annulée'
        when 'confirmed' then '✅ Garde confirmée'
        when 'lock' then '👉 Garde à valider'
        when 'urgent' then '⚠️ Besoin urgent (moins de 48 h)'
        when 'need' then '🆕 Nouveau besoin dans tes cercles'
        else '✨ Magic Babysitt' end,
      'body', new.text,
      'tag', new.id,
      'urgent', new.type in ('cancel', 'urgent'));
  exception when others then null;
  end;
  return new;
end $$;

drop trigger if exists garde_notifs_push on garde_notifs;
create trigger garde_notifs_push after insert on garde_notifs for each row execute function garde_push_trigger();

-- Changer son créneau d'un jour. Renvoie 'created' (nouveau créneau), 'changed', 'same' ou 'locked'.
-- Les coordonnées (téléphone, adresse) peuvent changer même après validation.
create or replace function garde_apply_slot(me garde_profiles, p_date date, p_slot text,
  p_start int, p_end int, p_kids int, p_rate numeric, p_meal boolean, p_phone text, p_address text) returns text
language plpgsql security definer set search_path = public as $$
declare cur garde_slots; s int; e int; k int; r numeric; ml boolean; ph text; ad text; b garde_bookings; is_locked boolean;
begin
  is_locked := exists (select 1 from garde_bookings where day = p_date
             and ((me.role = 'famille' and family_id = me.id and lock_family)
               or (me.role = 'nounou' and nanny_id = me.id and lock_nanny)));

  if p_slot is not null then
    if p_slot = 'custom' then
      if p_start is null or p_end is null or p_start not between 0 and 1439 or p_end not between 0 and 1439 then
        raise exception 'Heures invalides';
      end if;
      s := p_start;
      e := case when p_end <= p_start then p_end + 1440 else p_end end;
      if e - s > 16 * 60 then raise exception 'Créneau trop long (16 h maximum)'; end if;
    else
      s := garde_preset_start(p_slot); e := garde_preset_end(p_slot);
    end if;
    if me.role = 'famille' then
      k := coalesce(p_kids, me.kids_default, 1);
      if k not between 1 and 10 then raise exception 'Nombre d''enfants invalide (1 à 10)'; end if;
      r := p_rate;
      if r is not null and r not between 0 and 200 then raise exception 'Tarif horaire invalide'; end if;
      ml := coalesce(p_meal, me.meal_default, false);
      ph := nullif(trim(coalesce(p_phone, me.phone_default, '')), '');
      ad := nullif(trim(coalesce(p_address, me.address_default, '')), '');
      if ph is not null and (length(ph) > 30 or ph !~ '^[0-9 +().-]+$') then raise exception 'Numéro de téléphone invalide'; end if;
      if ad is not null and length(ad) > 200 then raise exception 'Adresse trop longue (200 caractères maximum)'; end if;
    end if;
  end if;

  select * into cur from garde_slots where profile_id = me.id and day = p_date;
  if not found and p_slot is null then return 'same'; end if;

  if found and p_slot is not null and cur.slot = p_slot and cur.start_min = s and cur.end_min = e
     and cur.kids is not distinct from k and cur.rate is not distinct from r and cur.meal is not distinct from ml then
    if cur.phone is not distinct from ph and cur.address is not distinct from ad then return 'same'; end if;
    update garde_slots set phone = ph, address = ad where profile_id = me.id and day = p_date;
    update garde_profiles set phone_default = coalesce(ph, phone_default), address_default = coalesce(ad, address_default) where id = me.id;
    return 'changed';
  end if;

  if is_locked then return 'locked'; end if;

  if p_slot is null then
    delete from garde_slots where profile_id = me.id and day = p_date;
  else
    insert into garde_slots (profile_id, day, slot, start_min, end_min, kids, rate, meal, phone, address)
    values (me.id, p_date, p_slot, s, e, k, r, ml, ph, ad)
    on conflict (profile_id, day) do update
      set slot = excluded.slot, start_min = excluded.start_min, end_min = excluded.end_min, kids = excluded.kids,
          rate = excluded.rate, meal = excluded.meal, phone = excluded.phone, address = excluded.address, reminded_at = null;
    if me.role = 'famille' then
      update garde_profiles set kids_default = k, rate_default = coalesce(r, rate_default), meal_default = ml,
        phone_default = coalesce(ph, phone_default), address_default = coalesce(ad, address_default) where id = me.id;
    end if;
  end if;

  for b in delete from garde_bookings where day = p_date and (family_id = me.id or nanny_id = me.id) returning * loop
    perform garde_notify(case me.role when 'famille' then b.nanny_id else b.family_id end, 'change', p_date,
      me.label || ' a modifié son créneau du ' || garde_fr_date(p_date) || ' : ta validation a été retirée.');
  end loop;
  return case when cur.profile_id is null and p_slot is not null then 'created' else 'changed' end;
end $$;

-- Prévenir les nounous des cercles d'une famille de nouveaux besoins (une seule notification pour plusieurs dates)
create or replace function garde_notify_new_needs(me garde_profiles, p_days date[]) returns void
language plpgsql security definer set search_path = public as $$
declare n int := coalesce(cardinality(p_days), 0); d0 date; d1 date; s garde_slots; urg boolean; txt text; nanny uuid; dows text;
begin
  if me.role <> 'famille' or n = 0 then return; end if;
  select min(x), max(x) into d0, d1 from unnest(p_days) x;
  select * into s from garde_slots where profile_id = me.id and day = d0;
  if not found then return; end if;
  urg := exists (select 1 from garde_slots gs where gs.profile_id = me.id and gs.day = any (p_days) and garde_is_urgent(gs.day, gs.start_min));
  if n = 1 then
    txt := me.label || ' cherche une nounou le ' || garde_fr_date(d0) || ' : '
        || garde_slot_text(s.slot, s.start_min, s.end_min) || garde_terms(s.kids, s.rate, s.meal) || '.';
  else
    select string_agg(w, ', ' order by k) into dows from (
      select distinct extract(isodow from x)::int as k,
        (array['lundis','mardis','mercredis','jeudis','vendredis','samedis','dimanches'])[extract(isodow from x)::int] as w
      from unnest(p_days) x) t;
    txt := me.label || ' cherche une nounou pour ' || n || ' dates (les ' || dows || ', du ' || garde_fr_date(d0)
        || ' au ' || garde_fr_date(d1) || ') : ' || garde_slot_text(s.slot, s.start_min, s.end_min) || garde_terms(s.kids, s.rate, s.meal) || '.';
  end if;
  txt := case when urg then '⚠️ URGENT, moins de 48 h ! ' else '🆕 ' end || txt;
  for nanny in select p.id from garde_profiles p where p.role = 'nounou' and p.active and garde_share_circle(me.id, p.id) loop
    perform garde_notify(nanny, case when urg then 'urgent' else 'need' end, d0, txt);
  end loop;
  if urg then
    update garde_slots set reminded_at = now() where profile_id = me.id and day = any (p_days) and garde_is_urgent(day, start_min);
  end if;
end $$;

-- Encart publicitaire (métadonnées légères, l'image est demandée à part)
create or replace function garde_ad_meta() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'v', coalesce((select value::int from garde_config where key = 'ad_v'), 0),
    'link', (select value from garde_config where key = 'ad_link'),
    'has_image', exists (select 1 from garde_config where key = 'ad_image' and value is not null)) $$;

-- ---------------------------------------------------------------------
--  4. Compte : session, inscription, consentements, profil
-- ---------------------------------------------------------------------
-- État de la session (ne lève pas d'erreur si le profil n'existe pas encore)
create or replace function garde_session() returns jsonb
language plpgsql security definer set search_path = public as $$
declare p garde_profiles; v jsonb := garde_legal_versions(); missing jsonb;
begin
  if auth.uid() is null or not exists (select 1 from auth.users where id = auth.uid()) then
    raise exception 'Connexion requise' using errcode = '28000';   -- compte supprimé : la session tombe
  end if;
  select * into p from garde_profiles where id = auth.uid();
  if found then
    select coalesce(jsonb_agg(d.key), '[]') into missing from jsonb_each_text(v) d
    where not exists (select 1 from garde_consents c where c.profile_id = p.id and c.doc = d.key and c.version = d.value);
  end if;
  return jsonb_build_object(
    'user', jsonb_build_object('id', auth.uid(), 'email', garde_auth_email(auth.uid())),
    'profile', case when p.id is null then null else jsonb_build_object('id', p.id, 'role', p.role, 'label', p.label, 'active', p.active) end,
    'is_admin', garde_is_admin(auth.uid()),
    'is_root', garde_is_root(auth.uid()),
    'legal', v,
    'missing_consents', coalesce(missing, '[]'));
end $$;

-- Aperçu d'une invitation (accessible avant connexion)
create or replace function garde_invite_preview(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare i garde_invites;
begin
  select * into i from garde_invites where token_hash = encode(sha256(convert_to(coalesce(p_token, ''), 'UTF8')), 'hex');
  if not found then return jsonb_build_object('valid', false, 'reason', 'Lien d''invitation inconnu.'); end if;
  return jsonb_build_object(
    'valid', i.used_at is null and i.revoked_at is null and i.expires_at > now(),
    'reason', case when i.used_at is not null then 'Ce lien a déjà été utilisé.'
                   when i.revoked_at is not null then 'Ce lien a été annulé.'
                   when i.expires_at <= now() then 'Ce lien a expiré.' end,
    'role', i.role,
    'circle', (select name from garde_circles where id = i.circle_id),
    'inviter', garde_label(i.created_by),
    'expires_at', i.expires_at);
end $$;

-- Utilise une invitation : ajoute la personne au cercle (interne)
create or replace function garde_use_invite(me garde_profiles, p_token text) returns int
language plpgsql security definer set search_path = public as $$
declare i garde_invites;
begin
  select * into i from garde_invites where token_hash = encode(sha256(convert_to(coalesce(p_token, ''), 'UTF8')), 'hex') for update;
  if not found then raise exception 'Lien d''invitation inconnu'; end if;
  if i.used_at is not null then raise exception 'Ce lien d''invitation a déjà été utilisé'; end if;
  if i.revoked_at is not null then raise exception 'Ce lien d''invitation a été annulé'; end if;
  if i.expires_at <= now() then raise exception 'Ce lien d''invitation a expiré : demande un nouveau lien'; end if;
  if i.role <> me.role then
    raise exception 'Cette invitation est destinée à une %, or ton compte est un compte %', i.role, me.role;
  end if;
  insert into garde_circle_members (circle_id, profile_id, invited_by) values (i.circle_id, me.id, i.created_by)
  on conflict do nothing;
  update garde_invites set used_by = me.id, used_at = now() where id = i.id;
  perform garde_log('invitation.acceptation', 'cercle', i.circle_id::text, (select name from garde_circles where id = i.circle_id),
    jsonb_build_object('role', i.role, 'invite_par', garde_label(i.created_by), 'invitation_id', i.id));
  if i.created_by is not null and i.created_by <> me.id then
    perform garde_notify(i.created_by, 'circle', null, me.label || ' a rejoint le cercle « ' ||
      (select name from garde_circles where id = i.circle_id) || ' » grâce à ton invitation.');
  end if;
  return i.circle_id;
end $$;

-- Inscription : crée le profil (rôle définitif), enregistre l'acceptation des documents légaux.
-- Nounou : invitation obligatoire. Famille : invitation facultative ; sans invitation, un cercle personnel est créé.
create or replace function garde_profile_create(p_role text, p_label text, p_cgu text, p_privacy text,
  p_invite text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles; v jsonb := garde_legal_versions(); c int; lbl text := garde_clean_name(p_label, 'Nom');
begin
  if auth.uid() is null then raise exception 'Connexion requise' using errcode = '28000'; end if;
  if exists (select 1 from garde_profiles where id = auth.uid()) then
    raise exception 'Ce compte a déjà un profil : une personne = un compte = un rôle';
  end if;
  if p_role not in ('famille', 'nounou') then raise exception 'Rôle inconnu'; end if;
  if p_cgu is distinct from v ->> 'cgu' or p_privacy is distinct from v ->> 'privacy' then
    raise exception 'Merci d''accepter les conditions d''utilisation et la politique de confidentialité en vigueur';
  end if;
  if p_role = 'nounou' and coalesce(p_invite, '') = '' then
    raise exception 'Une nounou ne peut s''inscrire qu''avec le lien d''invitation d''une famille';
  end if;

  insert into garde_profiles (id, role, label) values (auth.uid(), p_role, lbl) returning * into me;
  insert into garde_consents (profile_id, doc, version) values (me.id, 'cgu', v ->> 'cgu'), (me.id, 'privacy', v ->> 'privacy');

  if coalesce(p_invite, '') <> '' then
    perform garde_use_invite(me, p_invite);
  else
    insert into garde_circles (name, created_by) values ('🏠 Les nounous de ' || lbl, me.id) returning id into c;
    insert into garde_circle_members (circle_id, profile_id) values (c, me.id);
  end if;
  perform garde_log('compte.creation', 'compte', me.id::text, lbl,
    jsonb_build_object('role', p_role, 'invitation', coalesce(p_invite, '') <> '', 'cgu', v ->> 'cgu', 'privacy', v ->> 'privacy'));
  return garde_session();
end $$;

-- Ré-acceptation quand un document légal change de version
create or replace function garde_consent(p_cgu text, p_privacy text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); v jsonb := garde_legal_versions();
begin
  if p_cgu is distinct from v ->> 'cgu' or p_privacy is distinct from v ->> 'privacy' then
    raise exception 'Versions des documents incorrectes : recharge la page';
  end if;
  insert into garde_consents (profile_id, doc, version) values (me.id, 'cgu', v ->> 'cgu'), (me.id, 'privacy', v ->> 'privacy')
  on conflict do nothing;
  perform garde_log('compte.consentement', 'compte', me.id::text, me.label, v);
  return garde_session();
end $$;

create or replace function garde_profile_rename(p_label text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me();
begin
  update garde_profiles set label = garde_clean_name(p_label, 'Nom') where id = me.id;
  perform garde_log('compte.nom', 'compte', me.id::text, garde_label(me.id), jsonb_build_object('ancien', me.label));
  return garde_session();
end $$;

-- ---------------------------------------------------------------------
--  5. Calendrier et gardes
-- ---------------------------------------------------------------------
create or replace function garde_state() returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); orole text := garde_other_role(me.role); t date := garde_today();
begin
  return jsonb_build_object(
    'me', jsonb_build_object('id', me.id, 'role', me.role, 'label', me.label, 'pv', me.photo_v,
                             'kids_default', me.kids_default, 'rate_default', me.rate_default, 'meal_default', me.meal_default,
                             'phone_default', me.phone_default, 'address_default', me.address_default,
                             'is_admin', garde_is_admin(me.id)),
    'today', t,
    'slots', jsonb_build_object('sortie', garde_slot_label('sortie'), 'soiree', garde_slot_label('soiree'), 'complete', garde_slot_label('complete')),
    'vapid', garde_vapid_public(),
    'ad', garde_ad_meta(),
    -- partenaires visibles (cercle commun), plus ceux de mon historique de gardes ; « deleted » = compte supprimé
    'partners', jsonb_build_object('deleted', jsonb_build_object('label', 'Compte supprimé', 'pv', 0, 'active', false)) || coalesce((
      select jsonb_object_agg(p.id, jsonb_build_object('label', p.label, 'pv', p.photo_v, 'active', p.active and garde_share_circle(me.id, p.id)))
      from garde_profiles p
      where p.role = orole
        and ((p.active and garde_share_circle(me.id, p.id))
          or exists (select 1 from garde_bookings b
                     where (b.family_id = p.id and b.nanny_id = me.id) or (b.nanny_id = p.id and b.family_id = me.id)))
    ), '{}'),
    'mine', coalesce((
      select jsonb_object_agg(day, jsonb_build_object('slot', slot, 's', start_min, 'e', end_min, 'kids', kids, 'rate', rate,
                                                      'meal', meal, 'phone', phone, 'address', address,
                                                      'urgent', me.role = 'famille' and garde_is_urgent(day, start_min)))
      from garde_slots where profile_id = me.id and day >= t - 400), '{}'),
    'others', coalesce((
      select jsonb_object_agg(d, arr) from (
        select s.day::text as d, jsonb_agg(jsonb_build_object(
          'id', s.profile_id, 'slot', s.slot, 's', s.start_min, 'e', s.end_min, 'kids', s.kids, 'rate', s.rate, 'meal', s.meal,
          'urgent', orole = 'famille' and garde_is_urgent(s.day, s.start_min),
          'taken', coalesce((select jsonb_agg(jsonb_build_array(b.start_min, b.end_min)) from garde_bookings b
                             where b.day = s.day and b.lock_family and b.lock_nanny
                               and ((orole = 'nounou' and b.nanny_id = s.profile_id and b.family_id <> me.id)
                                 or (orole = 'famille' and b.family_id = s.profile_id and b.nanny_id <> me.id))), '[]'::jsonb)
        )) as arr
        from garde_slots s join garde_profiles p on p.id = s.profile_id
        where p.role = orole and p.active and s.day >= t - 7 and garde_share_circle(me.id, p.id)
        group by s.day) x), '{}'),
    'bookings', coalesce((
      select jsonb_agg(jsonb_build_object(
        'day', b.day,
        'partner', coalesce((case me.role when 'famille' then b.nanny_id else b.family_id end)::text, 'deleted'),
        'slot', b.slot, 's', b.start_min, 'e', b.end_min, 'kids', b.kids, 'rate', b.rate, 'meal', b.meal,
        'mine', case me.role when 'famille' then b.lock_family else b.lock_nanny end,
        'theirs', case me.role when 'famille' then b.lock_nanny else b.lock_family end,
        'contact_day', case when me.role = 'nounou' and b.lock_family and b.lock_nanny and b.day > t then true end,
        'phone', case when me.role = 'nounou' and b.lock_family and b.lock_nanny and b.day <= t then fs.phone end,
        'address', case when me.role = 'nounou' and b.lock_family and b.lock_nanny and b.day <= t then fs.address end) order by b.day)
      from garde_bookings b
      left join garde_slots fs on fs.profile_id = b.family_id and fs.day = b.day
      where (b.family_id = me.id or b.nanny_id = me.id) and b.day >= t - 400), '[]'),
    'notifications', coalesce((
      select jsonb_agg(x order by x.ts desc) from (
        select n.id, n.type, n.day as date, n.text, (extract(epoch from n.ts) * 1000)::bigint as ts, n.read
        from garde_notifs n where n.recipient_id = me.id order by n.ts desc limit 50) x), '[]'));
end $$;

-- Photos (vignettes) : soi-même, ses partenaires visibles ou historiques, les membres de ses cercles, tout pour l'admin
create or replace function garde_photos(p_ids uuid[]) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); adm boolean := garde_is_admin(me.id);
begin
  return coalesce((select jsonb_object_agg(p.id, jsonb_build_object('photo', p.photo, 'pv', p.photo_v))
                   from garde_profiles p
                   where p.id = any (p_ids)
                     and (adm or p.id = me.id
                          or (p.role <> me.role and garde_share_circle(me.id, p.id))
                          or (me.role = 'famille' and garde_share_circle(me.id, p.id))   -- co-propriétaires de cercle
                          or exists (select 1 from garde_bookings b where (b.family_id = p.id and b.nanny_id = me.id)
                                                                      or (b.nanny_id = p.id and b.family_id = me.id)))), '{}');
end $$;

-- Changer sa photo (ou celle de n'importe qui pour un admin). p_photo null = supprimer.
create or replace function garde_set_photo(p_photo text, p_id uuid default null) returns boolean
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); target uuid := coalesce(p_id, me.id);
begin
  if target <> me.id then perform garde_require_admin(); end if;
  if p_photo is not null and (p_photo not like 'data:image/%' or length(p_photo) > 200000) then
    raise exception 'Image invalide ou trop lourde';
  end if;
  update garde_profiles set photo = p_photo, photo_v = photo_v + 1 where id = target;
  perform garde_log(case when target <> me.id then 'admin.photo' else 'compte.photo' end, 'compte', target::text, garde_label(target),
    jsonb_build_object('supprimee', p_photo is null), target <> me.id);
  return true;
end $$;

create or replace function garde_set_slot(p_date date, p_slot text,
  p_start int default null, p_end int default null, p_kids int default null, p_rate numeric default null,
  p_meal boolean default null, p_phone text default null, p_address text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); r text;
begin
  perform garde_check_date(p_date);
  if p_slot is not null and p_slot not in ('sortie', 'soiree', 'complete', 'custom') then raise exception 'Créneau inconnu'; end if;
  r := garde_apply_slot(me, p_date, p_slot, p_start, p_end, p_kids, p_rate, p_meal, p_phone, p_address);
  if r = 'locked' then raise exception 'Tu as validé une garde ce jour-là : retire ta validation d''abord.'; end if;
  if r = 'created' and p_date >= garde_today() then perform garde_notify_new_needs(me, array[p_date]); end if;
  if r <> 'same' then
    perform garde_log(case when r = 'created' then 'creneau.ajout' when p_slot is null then 'creneau.suppression' else 'creneau.modification' end,
      'jour', p_date::text, garde_fr_date(p_date),
      case when p_slot is null then null else (select jsonb_build_object('creneau', garde_slot_text(slot, start_min, end_min),
        'enfants', kids, 'tarif', rate, 'repas', meal) from garde_slots where profile_id = me.id and day = p_date) end);
  end if;
  return garde_state();
end $$;

create or replace function garde_set_recurring(p_weekdays int[], p_slot text, p_from date, p_to date,
  p_start int default null, p_end int default null, p_kids int default null, p_rate numeric default null,
  p_meal boolean default null, p_phone text default null, p_address text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); d date; r text; n_changed int := 0; n_locked int := 0; created date[] := '{}';
  d_from date := greatest(p_from, garde_today());
begin
  if p_slot is not null and p_slot not in ('sortie', 'soiree', 'complete', 'custom') then raise exception 'Créneau inconnu'; end if;
  if p_weekdays is null or cardinality(p_weekdays) = 0 then raise exception 'Choisis au moins un jour de la semaine'; end if;
  if p_to is null or p_to < d_from then raise exception 'Période invalide'; end if;
  if p_to > d_from + 366 then raise exception 'Période limitée à un an'; end if;
  for d in select g::date from generate_series(d_from, p_to, interval '1 day') g loop
    if extract(isodow from d)::int = any (p_weekdays) then
      r := garde_apply_slot(me, d, p_slot, p_start, p_end, p_kids, p_rate, p_meal, p_phone, p_address);
      if r in ('changed', 'created') then n_changed := n_changed + 1; elsif r = 'locked' then n_locked := n_locked + 1; end if;
      if r = 'created' then created := created || d; end if;
      select * into me from garde_profiles where id = me.id;
    end if;
  end loop;
  perform garde_notify_new_needs(me, created);   -- une seule notification groupée
  perform garde_log('creneau.recurrence', 'periode', p_from::text || '/' || p_to::text, garde_fr_date(d_from) || ' → ' || garde_fr_date(p_to),
    jsonb_build_object('jours_semaine', p_weekdays, 'creneau', case when p_slot is null then 'effacement' when p_slot = 'custom'
      then garde_slot_text(p_slot, p_start, p_end) else garde_slot_label(p_slot) end, 'modifies', n_changed, 'ignores', n_locked));
  return garde_state() || jsonb_build_object('result', jsonb_build_object('changed', n_changed, 'locked', n_locked));
end $$;

create or replace function garde_lock(p_date date, p_partner uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); p garde_profiles; fam uuid; nan uuid; fs garde_slots; ns garde_slots;
  b garde_bookings; x garde_bookings; msg text;
begin
  perform garde_check_date(p_date);
  if not garde_visible(me, p_partner) then raise exception 'Interlocuteur inconnu, désactivé ou hors de tes cercles'; end if;
  select * into p from garde_profiles where id = p_partner;
  fam := case me.role when 'famille' then me.id else p.id end;
  nan := case me.role when 'famille' then p.id else me.id end;

  select * into fs from garde_slots where profile_id = fam and day = p_date;
  if not found then raise exception 'Pas de correspondance ce jour-là.'; end if;
  select * into ns from garde_slots where profile_id = nan and day = p_date;
  if not found or not garde_covers(fs.start_min, fs.end_min, ns.start_min, ns.end_min) then
    raise exception 'Pas de correspondance complète ce jour-là.';
  end if;
  if exists (select 1 from garde_bookings where day = p_date and family_id = fam and nanny_id <> nan and lock_family and lock_nanny) then
    raise exception 'La famille a déjà une garde confirmée ce jour-là.';
  end if;
  if exists (select 1 from garde_bookings bb where bb.day = p_date and bb.nanny_id = nan and bb.family_id <> fam
             and bb.lock_family and bb.lock_nanny and garde_overlap(bb.start_min, bb.end_min, fs.start_min, fs.end_min)) then
    raise exception 'La nounou est déjà prise sur ce créneau.';
  end if;

  insert into garde_bookings (day, family_id, nanny_id, slot, start_min, end_min, kids, rate, meal)
  values (p_date, fam, nan, fs.slot, fs.start_min, fs.end_min, fs.kids, fs.rate, fs.meal)
  on conflict (day, family_id, nanny_id) do update
    set slot = excluded.slot, start_min = excluded.start_min, end_min = excluded.end_min, kids = excluded.kids,
        rate = excluded.rate, meal = excluded.meal
  returning * into b;
  if (me.role = 'famille' and b.lock_family) or (me.role = 'nounou' and b.lock_nanny) then return garde_state(); end if;

  update garde_bookings
     set lock_family = lock_family or me.role = 'famille', lock_nanny = lock_nanny or me.role = 'nounou'
   where id = b.id returning * into b;

  if b.lock_family and b.lock_nanny then
    msg := '✅ Garde confirmée le ' || garde_fr_date(p_date) || ' : ' || garde_slot_text(b.slot, b.start_min, b.end_min)
        || garde_terms(b.kids, b.rate, b.meal) || ' — ' || garde_label(fam) || ' avec ' || garde_label(nan) || '.';
    perform garde_notify(fam, 'confirmed', p_date, msg);
    perform garde_notify(nan, 'confirmed', p_date, msg);
    perform garde_log('garde.confirmation', 'garde', b.id::text, garde_pair_label(fam, nan),
      jsonb_build_object('jour', p_date, 'creneau', garde_slot_text(b.slot, b.start_min, b.end_min), 'enfants', b.kids, 'tarif', b.rate,
                         'repas', b.meal, 'partner_id', p.id));
    for x in delete from garde_bookings where day = p_date and family_id = fam and nanny_id <> nan returning * loop
      if x.lock_nanny then
        perform garde_notify(x.nanny_id, 'unlock', p_date, garde_label(fam) || ' a confirmé avec une autre nounou le ' || garde_fr_date(p_date) || '.');
      end if;
    end loop;
    for x in delete from garde_bookings bb where bb.day = p_date and bb.nanny_id = nan and bb.family_id <> fam
             and not (bb.lock_family and bb.lock_nanny) and garde_overlap(bb.start_min, bb.end_min, b.start_min, b.end_min) returning * loop
      if x.lock_family then
        perform garde_notify(x.family_id, 'unlock', p_date, garde_label(nan) || ' n''est plus disponible le ' || garde_fr_date(p_date)
          || ' (' || garde_slot_text(x.slot, x.start_min, x.end_min) || ').');
      end if;
    end loop;
  else
    perform garde_notify(p.id, 'lock', p_date, me.label || ' a validé le ' || garde_fr_date(p_date)
      || ' (' || garde_slot_text(b.slot, b.start_min, b.end_min) || garde_terms(b.kids, b.rate, b.meal) || ') avec toi. À toi de verrouiller !');
    perform garde_log('garde.validation', 'garde', b.id::text, garde_pair_label(fam, nan),
      jsonb_build_object('jour', p_date, 'creneau', garde_slot_text(b.slot, b.start_min, b.end_min), 'partner_id', p.id));
  end if;
  return garde_state();
end $$;

-- Retirer sa validation, ou annuler une garde confirmée (possible même hors cercle commun)
create or replace function garde_unlock(p_date date, p_partner uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); b garde_bookings;
begin
  perform garde_check_date(p_date);
  select * into b from garde_bookings where day = p_date
     and family_id = case me.role when 'famille' then me.id else p_partner end
     and nanny_id = case me.role when 'famille' then p_partner else me.id end;
  if not found or not (case me.role when 'famille' then b.lock_family else b.lock_nanny end) then
    return garde_state();
  end if;
  delete from garde_bookings where id = b.id;
  perform garde_log(case when b.lock_family and b.lock_nanny then 'garde.annulation' else 'garde.retrait' end, 'garde', b.id::text,
    garde_pair_label(b.family_id, b.nanny_id),
    jsonb_build_object('jour', p_date, 'creneau', garde_slot_text(b.slot, b.start_min, b.end_min), 'partner_id', p_partner));
  if b.lock_family and b.lock_nanny then
    perform garde_notify(p_partner, 'cancel', p_date, '❌ ANNULATION : ' || me.label || ' a annulé la garde confirmée du '
      || garde_fr_date(p_date) || ' (' || garde_slot_text(b.slot, b.start_min, b.end_min) || ').');
  else
    perform garde_notify(p_partner, 'unlock', p_date, me.label || ' a retiré sa validation du ' || garde_fr_date(p_date) || '.');
  end if;
  return garde_state();
end $$;

create or replace function garde_read(p_ids uuid[] default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me();
begin
  update garde_notifs set read = true where recipient_id = me.id and (p_ids is null or id = any (p_ids));
  return garde_state();
end $$;

-- « Je me positionne » (nounou) : crée ou élargit sa dispo pour couvrir le besoin de la famille, puis valide.
create or replace function garde_position(p_date date, p_family uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); fs garde_slots; ns garde_slots; s int; e int; sl text;
begin
  if me.role <> 'nounou' then raise exception 'Réservé aux nounous'; end if;
  perform garde_check_date(p_date);
  if not garde_visible(me, p_family) then raise exception 'Famille inconnue, désactivée ou hors de tes cercles'; end if;
  select * into fs from garde_slots where profile_id = p_family and day = p_date;
  if not found then raise exception 'Cette famille n''a pas de besoin ce jour-là'; end if;
  select * into ns from garde_slots where profile_id = me.id and day = p_date;
  if not found then
    perform garde_apply_slot(me, p_date, fs.slot,
      case when fs.slot = 'custom' then fs.start_min end, case when fs.slot = 'custom' then fs.end_min % 1440 end,
      null, null, null, null, null);
  elsif not garde_covers(fs.start_min, fs.end_min, ns.start_min, ns.end_min) then
    if exists (select 1 from garde_bookings where day = p_date and nanny_id = me.id and lock_nanny) then
      raise exception 'Tu as déjà validé une garde ce jour-là : élargis ta disponibilité toi-même si tu peux assurer les deux.';
    end if;
    s := least(fs.start_min, ns.start_min); e := greatest(fs.end_min, ns.end_min);
    if e - s > 16 * 60 then raise exception 'Créneau trop long (16 h maximum)'; end if;
    sl := case when s = 1050 and e = 1410 then 'complete' when s = 1050 and e = 1170 then 'sortie'
               when s = 1170 and e = 1410 then 'soiree' else 'custom' end;
    -- élargissement : la nouvelle dispo englobe l'ancienne, les validations en cours restent valables
    update garde_slots set slot = sl, start_min = s, end_min = e where profile_id = me.id and day = p_date;
  end if;
  perform garde_log('garde.positionnement', 'jour', p_date::text, garde_pair_label(p_family, me.id),
    jsonb_build_object('jour', p_date, 'besoin', garde_slot_text(fs.slot, fs.start_min, fs.end_min), 'partner_id', p_family,
                       'dispo', case when ns.profile_id is null then 'créée' when garde_covers(fs.start_min, fs.end_min, ns.start_min, ns.end_min)
                                     then 'inchangée' else 'élargie' end));
  return garde_lock(p_date, p_family);
end $$;

-- Tâche planifiée : relance des besoins à moins de 48 h toujours sans nounou confirmée
create or replace function garde_cron_reminders() returns int
language plpgsql security definer set search_path = public as $$
declare s record; nanny uuid; n int := 0; txt text;
begin
  for s in select gs.*, p.label from garde_slots gs join garde_profiles p on p.id = gs.profile_id
           where p.role = 'famille' and p.active and gs.reminded_at is null
             and gs.day between garde_today() and garde_today() + 2 and garde_is_urgent(gs.day, gs.start_min)
             and not exists (select 1 from garde_bookings b where b.family_id = gs.profile_id and b.day = gs.day and b.lock_family and b.lock_nanny)
  loop
    txt := '⚠️ URGENT, moins de 48 h ! ' || s.label || ' cherche toujours une nounou le ' || garde_fr_date(s.day) || ' : '
        || garde_slot_text(s.slot, s.start_min, s.end_min) || garde_terms(s.kids, s.rate, s.meal) || '.';
    for nanny in select p.id from garde_profiles p where p.role = 'nounou' and p.active and garde_share_circle(s.profile_id, p.id) loop
      perform garde_notify(nanny, 'urgent', s.day, txt);
    end loop;
    perform garde_notify(s.profile_id, 'urgent', s.day, '⚠️ Ton besoin du ' || garde_fr_date(s.day) || ' ('
      || garde_slot_text(s.slot, s.start_min, s.end_min) || ') n''a pas encore de nounou confirmée : les nounous de tes cercles ont été relancées.');
    update garde_slots set reminded_at = now() where profile_id = s.profile_id and day = s.day;
    perform garde_log('systeme.relance', 'jour', s.day::text, s.label || ' — ' || garde_fr_date(s.day),
      jsonb_build_object('creneau', garde_slot_text(s.slot, s.start_min, s.end_min), 'partner_id', s.profile_id));
    n := n + 1;
  end loop;
  return n;
end $$;

-- Tâche planifiée : durées de conservation (politique de confidentialité)
drop function if exists garde_cron_purge();
create or replace function garde_cron_purge() returns jsonb
language plpgsql security definer set search_path = public as $$
declare nb int; ns int; nn int; ni int; na int;
begin
  delete from garde_bookings where day < garde_today() - 730; get diagnostics nb = row_count;
  delete from garde_slots where day < garde_today() - 730; get diagnostics ns = row_count;
  delete from garde_notifs where ts < now() - interval '90 days'; get diagnostics nn = row_count;
  delete from garde_invites where expires_at < now() - interval '30 days'; get diagnostics ni = row_count;
  perform set_config('garde.audit_purge', 'on', true);
  delete from garde_audit where at < now() - interval '1 year'; get diagnostics na = row_count;
  perform set_config('garde.audit_purge', 'off', true);
  if nb + ns + nn + ni + na > 0 then
    perform garde_log('systeme.purge', null, null, null,
      jsonb_build_object('gardes', nb, 'creneaux', ns, 'notifications', nn, 'invitations', ni, 'journal', na));
  end if;
  return jsonb_build_object('gardes', nb, 'creneaux', ns, 'notifications', nn, 'invitations', ni, 'journal', na);
end $$;

do $$ begin
  create extension if not exists pg_cron;
  execute $c$select cron.schedule('magic-babysitt-relances', '*/15 * * * *', 'select public.garde_cron_reminders()')$c$;
  execute $c$select cron.schedule('magic-babysitt-purge', '17 3 * * *', 'select public.garde_cron_purge()')$c$;
exception when others then raise notice 'pg_cron indisponible : relances et purge automatiques désactivées (%)', sqlerrm;
end $$;

-- ---------------------------------------------------------------------
--  6. Cercles et invitations
-- ---------------------------------------------------------------------
-- Mes cercles. Les familles (co-propriétaires) voient tous les membres et les invitations en cours ;
-- les nounous voient seulement les familles (les nounous restent invisibles entre elles).
create or replace function garde_circles() returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', c.id, 'name', c.name, 'created_at', c.created_at,
      'members', (select coalesce(jsonb_agg(jsonb_build_object(
                    'id', p.id, 'label', p.label, 'role', p.role, 'pv', p.photo_v, 'active', p.active, 'me', p.id = me.id,
                    'invited_by', garde_label(m.invited_by), 'joined_at', m.joined_at) order by p.role, p.label), '[]')
                  from garde_circle_members m join garde_profiles p on p.id = m.profile_id
                  where m.circle_id = c.id and (me.role = 'famille' or p.role = 'famille' or p.id = me.id)),
      'invites', case when me.role = 'famille' then (select coalesce(jsonb_agg(jsonb_build_object(
                    'id', i.id, 'role', i.role, 'by', garde_label(i.created_by), 'created_at', i.created_at, 'expires_at', i.expires_at)
                    order by i.created_at desc), '[]')
                  from garde_invites i where i.circle_id = c.id and i.used_at is null and i.revoked_at is null and i.expires_at > now())
                  else '[]'::jsonb end
    ) order by c.name)
    from garde_circles c
    where exists (select 1 from garde_circle_members m where m.circle_id = c.id and m.profile_id = me.id)), '[]');
end $$;

create or replace function garde_require_circle_family(me garde_profiles, p_circle int) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if me.role <> 'famille' or not exists (select 1 from garde_circle_members where circle_id = p_circle and profile_id = me.id) then
    raise exception 'Seules les familles membres de ce cercle peuvent le gérer';
  end if;
end $$;

create or replace function garde_circle_create(p_name text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); c int;
begin
  if me.role <> 'famille' then raise exception 'Seules les familles peuvent créer un cercle'; end if;
  if (select count(*) from garde_circles where created_by = me.id and created_at > now() - interval '1 day') >= 10 then
    raise exception 'Trop de cercles créés aujourd''hui';
  end if;
  insert into garde_circles (name, created_by) values (garde_clean_name(p_name, 'Nom du cercle'), me.id) returning id into c;
  insert into garde_circle_members (circle_id, profile_id) values (c, me.id);
  perform garde_log('cercle.creation', 'cercle', c::text, (select name from garde_circles where id = c));
  return garde_circles();
end $$;

create or replace function garde_circle_rename(p_circle int, p_name text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me();
begin
  perform garde_require_circle_family(me, p_circle);
  perform garde_log('cercle.renommage', 'cercle', p_circle::text, garde_clean_name(p_name, 'Nom du cercle'),
    jsonb_build_object('ancien', (select name from garde_circles where id = p_circle)));
  update garde_circles set name = garde_clean_name(p_name, 'Nom du cercle') where id = p_circle;
  return garde_circles();
end $$;

-- Retirer un membre (famille co-propriétaire du cercle)
create or replace function garde_circle_remove(p_circle int, p_profile uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); cname text;
begin
  perform garde_require_circle_family(me, p_circle);
  if p_profile = me.id then raise exception 'Pour partir toi-même, utilise « Quitter le cercle »'; end if;
  delete from garde_circle_members where circle_id = p_circle and profile_id = p_profile;
  if not found then raise exception 'Ce membre ne fait pas partie du cercle'; end if;
  select name into cname from garde_circles where id = p_circle;
  perform garde_log('cercle.retrait_membre', 'cercle', p_circle::text, cname,
    jsonb_build_object('membre', garde_label(p_profile), 'partner_id', p_profile));
  perform garde_notify(p_profile, 'circle', null, me.label || ' t''a retiré(e) du cercle « ' || cname || ' ».');
  perform garde_drop_orphan_pending(p_profile);
  return garde_circles();
end $$;

-- Quitter un cercle (un cercle sans famille est supprimé)
create or replace function garde_circle_leave(p_circle int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); m uuid; cname text := (select name from garde_circles where id = p_circle);
begin
  delete from garde_circle_members where circle_id = p_circle and profile_id = me.id;
  if not found then raise exception 'Tu ne fais pas partie de ce cercle'; end if;
  perform garde_log('cercle.depart', 'cercle', p_circle::text, cname);
  if not exists (select 1 from garde_circle_members cm join garde_profiles p on p.id = cm.profile_id
                 where cm.circle_id = p_circle and p.role = 'famille') then
    for m in delete from garde_circle_members where circle_id = p_circle returning profile_id loop
      perform garde_drop_orphan_pending(m);
    end loop;
    delete from garde_circles where id = p_circle;
    perform garde_log('cercle.suppression', 'cercle', p_circle::text, cname, jsonb_build_object('raison', 'plus aucune famille'));
  end if;
  perform garde_drop_orphan_pending(me.id);
  return garde_circles();
end $$;

-- Créer un lien d'invitation (famille co-propriétaire) : renvoie le jeton une seule fois
create or replace function garde_invite_create(p_circle int, p_role text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); tok text; exp timestamptz := now() + interval '7 days';
begin
  perform garde_require_circle_family(me, p_circle);
  if p_role not in ('famille', 'nounou') then raise exception 'Rôle inconnu'; end if;
  if (select count(*) from garde_invites where created_by = me.id and created_at > now() - interval '1 day') >= 30 then
    raise exception 'Trop d''invitations créées aujourd''hui';
  end if;
  tok := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  insert into garde_invites (token_hash, circle_id, role, created_by, expires_at)
  values (encode(sha256(convert_to(tok, 'UTF8')), 'hex'), p_circle, p_role, me.id, exp);
  perform garde_log('invitation.creation', 'cercle', p_circle::text, (select name from garde_circles where id = p_circle),
    jsonb_build_object('role', p_role, 'expire', exp));
  return jsonb_build_object('token', tok, 'expires_at', exp, 'role', p_role,
                            'circle', (select name from garde_circles where id = p_circle));
end $$;

create or replace function garde_invite_revoke(p_id int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); c int;
begin
  select circle_id into c from garde_invites where id = p_id;
  if not found then raise exception 'Invitation introuvable'; end if;
  perform garde_require_circle_family(me, c);
  update garde_invites set revoked_at = now() where id = p_id and used_at is null;
  perform garde_log('invitation.annulation', 'cercle', c::text, (select name from garde_circles where id = c), jsonb_build_object('invitation_id', p_id));
  return garde_circles();
end $$;

-- Accepter une invitation avec un compte qui a déjà un profil
create or replace function garde_invite_accept(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me();
begin
  perform garde_use_invite(me, p_token);
  return garde_circles();
end $$;

-- ---------------------------------------------------------------------
--  7. Notifications push, idées, encart
-- ---------------------------------------------------------------------
create or replace function garde_push_subscribe(p_endpoint text, p_p256dh text, p_auth text) returns boolean
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me();
begin
  if p_endpoint not like 'https://%' or length(p_endpoint) > 1000 or length(p_p256dh) > 200 or length(p_auth) > 100 then
    raise exception 'Abonnement invalide';
  end if;
  insert into garde_push_subs (endpoint, profile_id, p256dh, auth) values (p_endpoint, me.id, p_p256dh, p_auth)
  on conflict (endpoint) do update set profile_id = excluded.profile_id, p256dh = excluded.p256dh, auth = excluded.auth, last_seen = now();
  delete from garde_push_subs where last_seen < now() - interval '60 days';
  return true;
end $$;

create or replace function garde_push_unsubscribe(p_endpoint text) returns boolean
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me();
begin
  delete from garde_push_subs where endpoint = p_endpoint and profile_id = me.id;
  return true;
end $$;

create or replace function garde_push_test() returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me();
begin
  perform garde_notify(me.id, 'test', null, '🔔 Test : les notifications fonctionnent sur cet appareil !');
  return garde_state();
end $$;

create or replace function garde_ad() returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me();
begin
  return garde_ad_meta() || jsonb_build_object('image', (select value from garde_config where key = 'ad_image'));
end $$;

create or replace function garde_idea_list() returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); adm boolean := garde_is_admin(me.id);
begin
  return coalesce((
    select jsonb_agg(x order by x.votes desc, x.ts desc) from (
      select i.id, i.text, (extract(epoch from i.created_at) * 1000)::bigint as ts,
        (select count(*) from garde_idea_votes v where v.idea_id = i.id)::int as votes,
        exists (select 1 from garde_idea_votes v where v.idea_id = i.id and v.profile_id = me.id) as voted,
        i.author_id = me.id as mine,
        case when adm then p.label || ' (' || p.role || ')'   -- seuls les admins voient l'auteur
             when p.role = 'famille' then 'Une famille'
             else 'Une nounou' end as author
      from garde_ideas i join garde_profiles p on p.id = i.author_id) x), '[]');
end $$;

create or replace function garde_idea_add(p_text text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); t text := trim(regexp_replace(coalesce(p_text, ''), '\s+', ' ', 'g'));
begin
  if length(t) = 0 then raise exception 'Écris ton idée avant de l''envoyer'; end if;
  if length(t) > 200 then raise exception 'Idée trop longue (200 caractères maximum)'; end if;
  if (select count(*) from garde_ideas where author_id = me.id and created_at > now() - interval '1 hour') >= 5 then
    raise exception 'Doucement ! 5 idées par heure maximum.';
  end if;
  insert into garde_ideas (author_id, text) values (me.id, t);
  return garde_idea_list();
end $$;

create or replace function garde_idea_vote(p_id int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); a uuid;
begin
  select author_id into a from garde_ideas where id = p_id;
  if not found then raise exception 'Idée introuvable'; end if;
  if a = me.id then raise exception 'Tu ne peux pas voter pour ta propre idée'; end if;
  if exists (select 1 from garde_idea_votes where idea_id = p_id and profile_id = me.id) then
    delete from garde_idea_votes where idea_id = p_id and profile_id = me.id;
  else
    insert into garde_idea_votes (idea_id, profile_id) values (p_id, me.id);
  end if;
  return garde_idea_list();
end $$;

create or replace function garde_idea_delete(p_id int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me(); i garde_ideas;
begin
  delete from garde_ideas where id = p_id and (author_id = me.id or garde_is_admin(me.id)) returning * into i;
  if not found then raise exception 'Tu ne peux supprimer que tes propres idées'; end if;
  if i.author_id <> me.id then
    perform garde_log('admin.idee_suppression', 'idee', i.id::text, left(i.text, 80), jsonb_build_object('auteur', garde_label(i.author_id)), true);
  end if;
  return garde_idea_list();
end $$;

-- ---------------------------------------------------------------------
--  7 bis. RGPD : export de mes données, suppression de mon compte
--  (accessibles même à un compte désactivé)
-- ---------------------------------------------------------------------
create or replace function garde_me_any() returns garde_profiles
language plpgsql security definer set search_path = public as $$
declare c garde_profiles;
begin
  if auth.uid() is null then raise exception 'Connexion requise' using errcode = '28000'; end if;
  select * into c from garde_profiles where id = auth.uid();
  if not found then raise exception 'Profil à créer' using errcode = 'MB001'; end if;
  return c;
end $$;

create or replace function garde_export_my_data() returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me_any(); u record; res jsonb;
begin
  select id, email, created_at, last_sign_in_at, email_confirmed_at into u from auth.users where id = me.id;
  res := jsonb_build_object(
    'export', jsonb_build_object('application', 'Magic Babysitt', 'date', now(), 'format', 'JSON'),
    'compte', jsonb_build_object('id', me.id, 'email', u.email, 'cree_le', u.created_at, 'email_confirme_le', u.email_confirmed_at,
                                 'derniere_connexion', u.last_sign_in_at, 'admin', garde_is_admin(me.id)),
    'profil', to_jsonb(me),
    'consentements', coalesce((select jsonb_agg(to_jsonb(c) - 'profile_id' order by c.accepted_at) from garde_consents c where c.profile_id = me.id), '[]'),
    'cercles', coalesce((select jsonb_agg(jsonb_build_object('cercle', ci.name, 'rejoint_le', m.joined_at, 'invite_par', garde_label(m.invited_by)) order by ci.name)
                         from garde_circle_members m join garde_circles ci on ci.id = m.circle_id where m.profile_id = me.id), '[]'),
    'invitations_creees', coalesce((select jsonb_agg(jsonb_build_object('cercle', (select name from garde_circles where id = i.circle_id), 'role', i.role,
                         'creee_le', i.created_at, 'expire_le', i.expires_at, 'utilisee_le', i.used_at, 'utilisee_par', garde_label(i.used_by),
                         'annulee_le', i.revoked_at) order by i.created_at) from garde_invites i where i.created_by = me.id), '[]'),
    'creneaux', coalesce((select jsonb_agg(to_jsonb(sl) - 'profile_id' order by sl.day) from garde_slots sl where sl.profile_id = me.id), '[]'),
    'gardes', coalesce((select jsonb_agg(jsonb_build_object('jour', b.day, 'famille', coalesce(garde_label(b.family_id), 'Compte supprimé'),
                         'nounou', coalesce(garde_label(b.nanny_id), 'Compte supprimé'), 'creneau', garde_slot_text(b.slot, b.start_min, b.end_min),
                         'enfants', b.kids, 'tarif', b.rate, 'repas', b.meal, 'validee_famille', b.lock_family, 'validee_nounou', b.lock_nanny) order by b.day)
                         from garde_bookings b where b.family_id = me.id or b.nanny_id = me.id), '[]'),
    'notifications', coalesce((select jsonb_agg(jsonb_build_object('date', n.ts, 'type', n.type, 'texte', n.text, 'lue', n.read) order by n.ts)
                         from garde_notifs n where n.recipient_id = me.id), '[]'),
    'appareils_notifies', coalesce((select jsonb_agg(jsonb_build_object('service', split_part(ps.endpoint, '/', 3), 'derniere_activite', ps.last_seen))
                         from garde_push_subs ps where ps.profile_id = me.id), '[]'),
    'idees', coalesce((select jsonb_agg(jsonb_build_object('texte', i.text, 'date', i.created_at)) from garde_ideas i where i.author_id = me.id), '[]'),
    'votes', coalesce((select jsonb_agg(jsonb_build_object('idee', i.text)) from garde_idea_votes v join garde_ideas i on i.id = v.idea_id
                         where v.profile_id = me.id), '[]'),
    'journal_de_mes_actions', coalesce((select jsonb_agg(jsonb_build_object('date', a.at, 'action', a.action, 'objet', a.object_label, 'details', a.details - 'partner_id') order by a.id)
                         from garde_audit a where a.actor_id = me.id), '[]'));
  perform garde_log('compte.export', 'compte', me.id::text, me.label);
  return res;
end $$;

-- Suppression définitive de mon compte
create or replace function garde_delete_account(p_confirm text) returns boolean
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me_any(); b garde_bookings; other uuid; c int; m uuid;
begin
  if upper(trim(coalesce(p_confirm, ''))) <> 'SUPPRIMER' then raise exception 'Pour confirmer, écris SUPPRIMER'; end if;

  -- 1. gardes à venir : annulées, l'autre partie est prévenue
  for b in delete from garde_bookings where day >= garde_today() and (family_id = me.id or nanny_id = me.id) returning * loop
    other := case when b.family_id = me.id then b.nanny_id else b.family_id end;
    continue when other is null;
    if b.lock_family and b.lock_nanny then
      perform garde_notify(other, 'cancel', b.day, '❌ ANNULATION : ' || me.label || ' a supprimé son compte. La garde du '
        || garde_fr_date(b.day) || ' (' || garde_slot_text(b.slot, b.start_min, b.end_min) || ') est annulée.');
    elsif (b.family_id = other and b.lock_family) or (b.nanny_id = other and b.lock_nanny) then
      perform garde_notify(other, 'unlock', b.day, me.label || ' a supprimé son compte : la proposition du ' || garde_fr_date(b.day) || ' est retirée.');
    end if;
  end loop;

  -- 2. cercles dont je suis la dernière famille : supprimés
  if me.role = 'famille' then
    for c in select cm.circle_id from garde_circle_members cm where cm.profile_id = me.id
             and not exists (select 1 from garde_circle_members o join garde_profiles p on p.id = o.profile_id
                             where o.circle_id = cm.circle_id and o.profile_id <> me.id and p.role = 'famille') loop
      for m in delete from garde_circle_members where circle_id = c and profile_id <> me.id returning profile_id loop
        perform garde_notify(m, 'circle', null, 'Le cercle « ' || (select name from garde_circles where id = c) || ' » a été supprimé (plus aucune famille).');
        perform garde_drop_orphan_pending(m);
      end loop;
      delete from garde_circles where id = c;
    end loop;
  end if;

  -- 3. journal : nom remplacé par « Compte supprimé »
  perform set_config('garde.audit_purge', 'on', true);
  update garde_audit set actor_label = 'Compte supprimé' where actor_id = me.id;
  update garde_audit set object_label = replace(object_label, me.label, 'Compte supprimé') where object_label like '%' || me.label || '%';
  update garde_audit set details = replace(details::text, me.label, 'Compte supprimé')::jsonb where details::text like '%' || me.label || '%';
  perform set_config('garde.audit_purge', 'off', true);
  insert into garde_audit (actor_id, actor_label, actor_role, action, object_type, object_id)
  values (me.id, 'Compte supprimé', me.role, 'compte.suppression', 'compte', me.id::text);

  -- 4. suppression du compte : profil, créneaux, notifications, cercles, idées… ; gardes passées anonymisées
  delete from auth.users where id = me.id;
  delete from garde_bookings where family_id is null and nanny_id is null;
  return true;
end $$;

-- ---------------------------------------------------------------------
--  8. Administration (droits d'admin en plus d'un profil famille ou nounou)
-- ---------------------------------------------------------------------
create or replace function garde_admin_overview() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform garde_require_admin();
  return jsonb_build_object(
    'accounts', coalesce((select jsonb_agg(jsonb_build_object(
        'id', p.id, 'label', p.label, 'role', p.role, 'email', garde_auth_email(p.id), 'active', p.active, 'pv', p.photo_v,
        'is_admin', garde_is_admin(p.id), 'is_root', garde_is_root(p.id), 'created_at', p.created_at,
        'circles', (select coalesce(jsonb_agg(c.name order by c.name), '[]') from garde_circle_members m
                    join garde_circles c on c.id = m.circle_id where m.profile_id = p.id)) order by p.role, p.label)
      from garde_profiles p), '[]'),
    'circles', coalesce((select jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'created_at', c.created_at,
        'members', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'label', p.label, 'role', p.role) order by p.role, p.label), '[]')
                    from garde_circle_members m join garde_profiles p on p.id = m.profile_id where m.circle_id = c.id)) order by c.name)
      from garde_circles c), '[]'),
    'stats', jsonb_build_object(
      'familles', (select count(*) from garde_profiles where role = 'famille' and active),
      'nounous', (select count(*) from garde_profiles where role = 'nounou' and active),
      'gardes_confirmees_30j', (select count(*) from garde_bookings where lock_family and lock_nanny and day >= garde_today() - 30)));
end $$;

-- Activer / désactiver un compte. Désactiver : plus d'accès, disparaît des listes, gardes à venir annulées.
create or replace function garde_admin_set_active(p_id uuid, p_active boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c garde_profiles; b garde_bookings; other uuid;
begin
  perform garde_require_admin();
  select * into c from garde_profiles where id = p_id;
  if not found then raise exception 'Compte introuvable'; end if;
  if not p_active and garde_is_root(p_id) then raise exception 'L''administrateur principal ne peut pas être désactivé'; end if;
  if c.active = p_active then return garde_admin_overview(); end if;
  update garde_profiles set active = p_active where id = p_id;
  perform garde_log(case when p_active then 'admin.activation' else 'admin.desactivation' end, 'compte', p_id::text, c.label,
    jsonb_build_object('partner_id', p_id), true);
  if not p_active then
    for b in delete from garde_bookings where day >= garde_today() and (family_id = p_id or nanny_id = p_id) returning * loop
      other := case when b.family_id = p_id then b.nanny_id else b.family_id end;
      if b.lock_family and b.lock_nanny then
        perform garde_notify(other, 'cancel', b.day, '❌ ANNULATION : la garde du ' || garde_fr_date(b.day) || ' ('
          || garde_slot_text(b.slot, b.start_min, b.end_min) || ') avec ' || c.label || ' est annulée (compte désactivé).');
      elsif (b.family_id = other and b.lock_family) or (b.nanny_id = other and b.lock_nanny) then
        perform garde_notify(other, 'unlock', b.day, c.label || ' n''est plus disponible le ' || garde_fr_date(b.day) || '.');
      end if;
    end loop;
    delete from garde_push_subs where profile_id = p_id;
  end if;
  return garde_admin_overview();
end $$;

-- Donner / retirer les droits d'administration (l'admin principal ne peut pas être retiré)
create or replace function garde_admin_set_admin(p_id uuid, p_admin boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform garde_require_admin();
  if not exists (select 1 from garde_profiles where id = p_id) then raise exception 'Compte introuvable'; end if;
  if p_admin then
    insert into garde_admins (profile_id, granted_by) values (p_id, auth.uid()) on conflict do nothing;
  else
    if garde_is_root(p_id) then raise exception 'L''administrateur principal est défini dans la configuration du serveur'; end if;
    delete from garde_admins where profile_id = p_id;
  end if;
  perform garde_log(case when p_admin then 'admin.droits_donnes' else 'admin.droits_retires' end, 'compte', p_id::text, garde_label(p_id),
    jsonb_build_object('partner_id', p_id), true);
  return garde_admin_overview();
end $$;

create or replace function garde_admin_rename(p_id uuid, p_label text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform garde_require_admin();
  perform garde_log('admin.renommage', 'compte', p_id::text, garde_clean_name(p_label, 'Nom'),
    jsonb_build_object('ancien', garde_label(p_id), 'partner_id', p_id), true);
  update garde_profiles set label = garde_clean_name(p_label, 'Nom') where id = p_id;
  return garde_admin_overview();
end $$;

create or replace function garde_admin_circle_rename(p_circle int, p_name text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform garde_require_admin();
  perform garde_log('admin.cercle_renommage', 'cercle', p_circle::text, garde_clean_name(p_name, 'Nom du cercle'),
    jsonb_build_object('ancien', (select name from garde_circles where id = p_circle)), true);
  update garde_circles set name = garde_clean_name(p_name, 'Nom du cercle') where id = p_circle;
  return garde_admin_overview();
end $$;

create or replace function garde_admin_circle_add(p_circle int, p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform garde_require_admin();
  insert into garde_circle_members (circle_id, profile_id, invited_by) values (p_circle, p_id, auth.uid()) on conflict do nothing;
  perform garde_log('admin.cercle_ajout', 'cercle', p_circle::text, (select name from garde_circles where id = p_circle),
    jsonb_build_object('membre', garde_label(p_id), 'partner_id', p_id), true);
  return garde_admin_overview();
end $$;

create or replace function garde_admin_circle_remove(p_circle int, p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform garde_require_admin();
  delete from garde_circle_members where circle_id = p_circle and profile_id = p_id;
  perform garde_log('admin.cercle_retrait', 'cercle', p_circle::text, (select name from garde_circles where id = p_circle),
    jsonb_build_object('membre', garde_label(p_id), 'partner_id', p_id), true);
  perform garde_drop_orphan_pending(p_id);
  return garde_admin_overview();
end $$;

create or replace function garde_admin_circle_delete(p_circle int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m uuid;
begin
  perform garde_require_admin();
  perform garde_log('admin.cercle_suppression', 'cercle', p_circle::text, (select name from garde_circles where id = p_circle), null, true);
  for m in delete from garde_circle_members where circle_id = p_circle returning profile_id loop
    perform garde_drop_orphan_pending(m);
  end loop;
  delete from garde_circles where id = p_circle;
  return garde_admin_overview();
end $$;

-- p_image : null = inchangée, '' = retirer ; p_link : null = inchangé, '' = retirer
create or replace function garde_admin_set_ad(p_image text default null, p_link text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform garde_require_admin();
  if p_image is not null then
    if p_image = '' then delete from garde_config where key = 'ad_image';
    elsif p_image not like 'data:image/%' or length(p_image) > 600000 then raise exception 'Image invalide ou trop lourde';
    else insert into garde_config (key, value) values ('ad_image', p_image) on conflict (key) do update set value = excluded.value, updated = now();
    end if;
  end if;
  if p_link is not null then
    if trim(p_link) = '' then delete from garde_config where key = 'ad_link';
    elsif trim(p_link) !~* '^https?://[^\s<>"'']+$' or length(p_link) > 500 then raise exception 'Lien invalide (il doit commencer par https://)';
    else insert into garde_config (key, value) values ('ad_link', trim(p_link)) on conflict (key) do update set value = excluded.value, updated = now();
    end if;
  end if;
  insert into garde_config (key, value) values ('ad_v', '1')
  on conflict (key) do update set value = (garde_config.value::int + 1)::text, updated = now();
  perform garde_log('admin.encart', 'encart', null, null,
    jsonb_build_object('image', case when p_image is null then 'inchangée' when p_image = '' then 'retirée' else 'nouvelle' end,
                       'lien', case when p_link is null then null else nullif(trim(p_link), '') end), true);
  return garde_ad_meta() || jsonb_build_object('image', (select value from garde_config where key = 'ad_image'));
end $$;

-- ---------------------------------------------------------------------
--  8 bis. Journal des actions : connexions et consultation par les admins
-- ---------------------------------------------------------------------
-- Appelée par l'appli juste après une connexion (mot de passe, lien de confirmation, Google)
create or replace function garde_log_login(p_method text) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise' using errcode = '28000'; end if;
  if exists (select 1 from garde_audit where actor_id = auth.uid() and action = 'connexion' and at > now() - interval '10 minutes') then
    return false;
  end if;
  perform garde_log('connexion', 'compte', auth.uid()::text, null,
    jsonb_build_object('methode', case when p_method in ('motdepasse', 'google', 'lien') then p_method else 'autre' end));
  return true;
end $$;

-- Appelée par l'appli après un changement de mot de passe depuis le profil
create or replace function garde_log_password() returns boolean
language plpgsql security definer set search_path = public as $$
declare me garde_profiles := garde_me_any();
begin
  perform garde_log('compte.mot_de_passe', 'compte', me.id::text, me.label);
  return true;
end $$;

-- Consultation (admins) : du plus récent au plus ancien, par pages de 50 ; filtres catégorie, personne, recherche
create or replace function garde_admin_journal(p_before bigint default null, p_category text default null,
  p_actor uuid default null, p_search text default null, p_limit int default 50) returns jsonb
language plpgsql security definer set search_path = public as $$
declare lim int := least(greatest(coalesce(p_limit, 50), 1), 200); res jsonb;
begin
  perform garde_require_admin();
  select jsonb_build_object('items', coalesce(jsonb_agg(x order by x.id desc), '[]'),
                            'next', case when count(*) = lim then min(x.id) end)
  into res from (
    select a.id, (extract(epoch from a.at) * 1000)::bigint as ts, a.actor_id, a.actor_label, a.actor_role, a.is_admin_action,
           a.action, a.object_type, a.object_id, a.object_label, a.details
    from garde_audit a
    where (p_before is null or a.id < p_before)
      and (p_category is null or a.action = p_category or a.action like p_category || '.%')
      and (p_actor is null or a.actor_id = p_actor or a.details ->> 'partner_id' = p_actor::text or a.object_id = p_actor::text)
      and (coalesce(trim(p_search), '') = '' or (coalesce(a.actor_label, '') || ' ' || coalesce(a.object_label, '') || ' ' || a.action
           || ' ' || coalesce(a.details::text, '')) ilike '%' || trim(p_search) || '%')
    order by a.id desc limit lim) x;
  return res;
end $$;

-- ---------------------------------------------------------------------
--  9. Droits : seules les fonctions de l'appli sont appelables, par un utilisateur connecté
-- ---------------------------------------------------------------------
revoke all on table garde_audit from anon, authenticated;
revoke all on table garde_config, garde_profiles, garde_admins, garde_consents, garde_circles, garde_circle_members,
  garde_invites, garde_slots, garde_bookings, garde_notifs, garde_push_subs, garde_ideas, garde_idea_votes
  from anon, authenticated;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname like 'garde\_%' loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;
grant execute on function
  garde_session(), garde_profile_create(text, text, text, text, text), garde_consent(text, text), garde_profile_rename(text),
  garde_state(), garde_photos(uuid[]), garde_set_photo(text, uuid),
  garde_set_slot(date, text, int, int, int, numeric, boolean, text, text),
  garde_set_recurring(int[], text, date, date, int, int, int, numeric, boolean, text, text),
  garde_lock(date, uuid), garde_unlock(date, uuid), garde_read(uuid[]), garde_position(date, uuid),
  garde_circles(), garde_circle_create(text), garde_circle_rename(int, text), garde_circle_remove(int, uuid),
  garde_circle_leave(int), garde_invite_create(int, text), garde_invite_revoke(int), garde_invite_accept(text),
  garde_invite_preview(text),
  garde_push_subscribe(text, text, text), garde_push_unsubscribe(text), garde_push_test(),
  garde_ad(), garde_idea_list(), garde_idea_add(text), garde_idea_vote(int), garde_idea_delete(int),
  garde_admin_overview(), garde_admin_set_active(uuid, boolean), garde_admin_set_admin(uuid, boolean),
  garde_admin_rename(uuid, text), garde_admin_circle_rename(int, text), garde_admin_circle_add(int, uuid),
  garde_admin_circle_remove(int, uuid), garde_admin_circle_delete(int), garde_admin_set_ad(text, text),
  garde_log_login(text), garde_admin_journal(bigint, text, uuid, text, int),
  garde_export_my_data(), garde_delete_account(text), garde_log_password()
  to authenticated;
grant execute on function garde_invite_preview(text) to anon;   -- aperçu d'invitation avant connexion

-- Résumé
select (select count(*) from garde_profiles) as comptes, (select count(*) from garde_circles) as cercles,
       coalesce((select value from garde_config where key = 'root_admin_email'), '⚠️ admin principal à définir') as admin_principal;
