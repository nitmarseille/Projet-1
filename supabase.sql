-- =====================================================================
--  ✨ Magic Babysitt — script Supabase (v4)
--  Installation conseillée : les 3 lignes de supabase-install.sql (SQL Editor > Run).
--  Peut être relancé sans risque : les codes, les noms et les données sont conservés.
--  À la fin, le tableau de résultat affiche tous les codes d'accès.
-- =====================================================================

-- Anciennes versions : tables et fonctions remplacées
drop function if exists garde_set_slot(text, date, text), garde_lock(text, date), garde_unlock(text, date),
  garde_read(text, uuid[]), garde_role(text), garde_notify(text, text, date, text),
  garde_covers(text, text), garde_overlap(text, text),
  garde_set_recurring(text, int[], text, date, date),
  garde_apply_slot(garde_codes, date, text, int, int, int, numeric),
  garde_set_slot(text, date, text, int, int, int, numeric),
  garde_set_recurring(text, int[], text, date, date, int, int, int, numeric);
drop table if exists garde_days, garde_keys, garde_notifications cascade;
do $$ begin
  -- l'ancienne garde_state renvoyait du json (v1) : on la remplace
  if exists (select 1 from pg_proc where proname = 'garde_state' and prorettype = 'json'::regtype) then
    drop function garde_state(text);
  end if;
end $$;

-- Requêtes HTTP sortantes (pour les notifications push)
do $$ begin
  create extension if not exists pg_net;
exception when others then raise notice 'pg_net indisponible : notifications push désactivées';
end $$;

-- ---------------------------------------------------------------------
--  Créneaux : tout est exprimé en minutes depuis minuit (fin > 1440 = après minuit)
-- ---------------------------------------------------------------------
create or replace function garde_preset_start(s text) returns int
language sql immutable as $$ select case s when 'sortie' then 1050 when 'soiree' then 1170 when 'complete' then 1050 end $$;
create or replace function garde_preset_end(s text) returns int
language sql immutable as $$ select case s when 'sortie' then 1170 when 'soiree' then 1410 when 'complete' then 1410 end $$;

-- ---------------------------------------------------------------------
--  Tables
-- ---------------------------------------------------------------------
create table if not exists garde_codes (
  id serial primary key,
  role text not null check (role in ('famille', 'nounou', 'admin')),
  label text not null,
  code text not null unique,
  photo text,                                  -- vignette (image JPEG en data URL, ~10 Ko)
  photo_v int not null default 0               -- version, pour le cache côté appli
);
alter table garde_codes add column if not exists active boolean not null default true;
alter table garde_codes add column if not exists kids_default int;          -- famille : dernier nb d'enfants saisi
alter table garde_codes add column if not exists rate_default numeric(6,2); -- famille : dernier tarif proposé
alter table garde_codes add column if not exists meal_default boolean;      -- famille : repas inclus (dernier choix)
alter table garde_codes add column if not exists phone_default text;        -- famille : dernier téléphone saisi
alter table garde_codes add column if not exists address_default text;      -- famille : dernière adresse saisie

create table if not exists garde_slots (       -- besoin (famille) ou dispo (nounou) d'un jour
  code_id int not null references garde_codes (id) on delete cascade,
  day date not null,
  slot text not null,
  primary key (code_id, day)
);
alter table garde_slots add column if not exists start_min int;
alter table garde_slots add column if not exists end_min int;
alter table garde_slots add column if not exists kids int;               -- famille : nombre d'enfants
alter table garde_slots add column if not exists rate numeric(6,2);      -- famille : tarif horaire proposé
alter table garde_slots add column if not exists meal boolean;           -- famille : repas de la nounou inclus
alter table garde_slots add column if not exists phone text;             -- famille : téléphone (montré à la nounou le jour J)
alter table garde_slots add column if not exists address text;           -- famille : adresse de la garde (idem)
update garde_slots s set meal = false from garde_codes c where c.id = s.code_id and c.role = 'famille' and s.meal is null;
alter table garde_slots drop constraint if exists garde_slots_slot_check;
alter table garde_slots add constraint garde_slots_slot_check check (slot in ('sortie', 'soiree', 'complete', 'custom'));
update garde_slots set start_min = garde_preset_start(slot), end_min = garde_preset_end(slot) where start_min is null;
alter table garde_slots alter column start_min set not null, alter column end_min set not null;

create table if not exists garde_bookings (    -- validation d'une paire famille/nounou sur un jour
  id serial primary key,
  day date not null,
  family_id int not null references garde_codes (id) on delete cascade,
  nanny_id int not null references garde_codes (id) on delete cascade,
  slot text not null,
  lock_family boolean not null default false,
  lock_nanny boolean not null default false,
  unique (day, family_id, nanny_id)
);
alter table garde_bookings add column if not exists start_min int;
alter table garde_bookings add column if not exists end_min int;
alter table garde_bookings add column if not exists kids int;
alter table garde_bookings add column if not exists rate numeric(6,2);
alter table garde_bookings add column if not exists meal boolean;
update garde_bookings set meal = false where meal is null;
alter table garde_bookings drop constraint if exists garde_bookings_slot_check;
alter table garde_bookings add constraint garde_bookings_slot_check check (slot in ('sortie', 'soiree', 'complete', 'custom'));
update garde_bookings set start_min = garde_preset_start(slot), end_min = garde_preset_end(slot) where start_min is null;
alter table garde_bookings alter column start_min set not null, alter column end_min set not null;
create index if not exists garde_bookings_nanny on garde_bookings (nanny_id, day);

create table if not exists garde_notifs (
  id uuid primary key default gen_random_uuid(),
  recipient_id int not null references garde_codes (id) on delete cascade,
  type text not null,          -- lock | unlock | confirmed | change | cancel | test
  day date,
  text text not null,
  ts timestamptz not null default now(),
  read boolean not null default false
);
create index if not exists garde_notifs_recipient on garde_notifs (recipient_id, ts desc);

create table if not exists garde_push_subs (   -- appareils abonnés aux notifications push
  endpoint text primary key,
  code_id int not null references garde_codes (id) on delete cascade,
  p256dh text not null,
  auth text not null,
  last_seen timestamptz not null default now()
);

create table if not exists garde_config (key text primary key, value text, updated timestamptz not null default now());

create table if not exists garde_ideas (       -- boîte à idées
  id serial primary key,
  author_id int not null references garde_codes (id) on delete cascade,
  text text not null check (length(text) between 1 and 200),
  created_at timestamptz not null default now()
);
create table if not exists garde_idea_votes (
  idea_id int not null references garde_ideas (id) on delete cascade,
  code_id int not null references garde_codes (id) on delete cascade,
  primary key (idea_id, code_id)
);

-- Personne n'accède directement aux tables : tout passe par les fonctions ci-dessous.
alter table garde_codes enable row level security;
alter table garde_slots enable row level security;
alter table garde_bookings enable row level security;
alter table garde_notifs enable row level security;
alter table garde_push_subs enable row level security;
alter table garde_config enable row level security;
alter table garde_ideas enable row level security;
alter table garde_idea_votes enable row level security;

insert into garde_config (key, value) values
  ('function_url', 'https://elrirlcfozrgsebhorqj.supabase.co/functions/v1/magic-push'),
  ('push_subject', 'https://nitmarseille.github.io/Projet-1/')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------
--  Codes d'accès : 10 familles, 10 nounous, 1 admin (générés au hasard)
-- ---------------------------------------------------------------------
create or replace function garde_new_code() returns text
language sql volatile as $$ select substr(replace(gen_random_uuid()::text, '-', ''), 1, 10) $$;

do $$
declare n int;
begin
  select count(*) into n from garde_codes where role = 'famille';
  for i in n + 1 .. 10 loop
    insert into garde_codes (role, label, code) values ('famille', 'Famille ' || i, garde_new_code());
  end loop;
  select count(*) into n from garde_codes where role = 'nounou';
  for i in n + 1 .. 10 loop
    insert into garde_codes (role, label, code) values ('nounou', 'Nounou ' || i, garde_new_code());
  end loop;
  if not exists (select 1 from garde_codes where role = 'admin') then
    insert into garde_codes (role, label, code) values ('admin', 'Admin', garde_new_code());
  end if;
end $$;

-- ---------------------------------------------------------------------
--  Fonctions internes
-- ---------------------------------------------------------------------
create or replace function garde_me(p_key text) returns garde_codes
language plpgsql security definer set search_path = public as $$
declare c garde_codes;
begin
  select * into c from garde_codes where code = p_key;
  if not found then
    perform pg_sleep(1);  -- ralentit les essais au hasard
    raise exception 'Code d''accès invalide' using errcode = '28000';
  end if;
  if not c.active then raise exception 'Ce compte est désactivé' using errcode = '28000'; end if;
  return c;
end $$;

create or replace function garde_other_role(r text) returns text
language sql immutable as $$ select case r when 'famille' then 'nounou' else 'famille' end $$;

create or replace function garde_today() returns date
language sql stable as $$ select (now() at time zone 'Europe/Paris')::date $$;

-- la dispo [os, oe] couvre le besoin [ns, ne] ?
create or replace function garde_covers(ns int, ne int, os int, oe int) returns boolean
language sql immutable as $$ select os <= ns and oe >= ne $$;

-- deux plages se chevauchent ?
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

-- " — 2 enfants, 12 €/h, repas inclus"
drop function if exists garde_terms(int, numeric);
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

create or replace function garde_label(p_id int) returns text
language sql stable security definer set search_path = public as $$ select label from garde_codes where id = p_id $$;

create or replace function garde_notify(p_to int, p_type text, p_day date, p_text text) returns void
language sql security definer set search_path = public as $$
  delete from garde_notifs where ts < now() - interval '90 days';
  insert into garde_notifs (recipient_id, type, day, text) values (p_to, p_type, p_day, p_text);
$$;

-- Modifiable de 7 jours en arrière à plus tard
create or replace function garde_check_date(p_date date) returns void
language plpgsql stable as $$
begin
  if p_date is null then raise exception 'Date invalide'; end if;
  if p_date < garde_today() - 7 then raise exception 'Ce jour est trop ancien : un jour reste modifiable 7 jours.'; end if;
end $$;

create or replace function garde_require(me garde_codes, p_roles text[]) returns void
language plpgsql immutable as $$
begin
  if not me.role = any (p_roles) then raise exception 'Action non autorisée pour ce code'; end if;
end $$;

create or replace function garde_has_net() returns boolean
language sql stable as $$
  select exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                 where n.nspname = 'net' and p.proname = 'http_post') $$;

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
    if v_at > now() - interval '1 minute' then return null; end if;  -- réponse pas encore arrivée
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
    into v_subs from garde_push_subs where code_id = new.recipient_id;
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
        else '✨ Magic Babysitt' end,
      'body', new.text,
      'tag', new.id,
      'urgent', new.type = 'cancel');
  exception when others then null;  -- une erreur d'envoi ne bloque jamais l'appli
  end;
  return new;
end $$;

drop trigger if exists garde_notifs_push on garde_notifs;
create trigger garde_notifs_push after insert on garde_notifs for each row execute function garde_push_trigger();

-- Changer son créneau d'un jour. Renvoie 'changed', 'same' ou 'locked'.
-- Les coordonnées (téléphone, adresse) peuvent changer même après validation : elles ne remettent pas la garde en cause.
create or replace function garde_apply_slot(me garde_codes, p_date date, p_slot text,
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
      e := case when p_end <= p_start then p_end + 1440 else p_end end;   -- fin après minuit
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

  select * into cur from garde_slots where code_id = me.id and day = p_date;
  if not found and p_slot is null then return 'same'; end if;

  -- mêmes conditions : seules les coordonnées peuvent avoir changé
  if found and p_slot is not null and cur.slot = p_slot and cur.start_min = s and cur.end_min = e
     and cur.kids is not distinct from k and cur.rate is not distinct from r and cur.meal is not distinct from ml then
    if cur.phone is not distinct from ph and cur.address is not distinct from ad then return 'same'; end if;
    update garde_slots set phone = ph, address = ad where code_id = me.id and day = p_date;
    update garde_codes set phone_default = coalesce(ph, phone_default), address_default = coalesce(ad, address_default) where id = me.id;
    return 'changed';
  end if;

  if is_locked then return 'locked'; end if;

  if p_slot is null then
    delete from garde_slots where code_id = me.id and day = p_date;
  else
    insert into garde_slots (code_id, day, slot, start_min, end_min, kids, rate, meal, phone, address)
    values (me.id, p_date, p_slot, s, e, k, r, ml, ph, ad)
    on conflict (code_id, day) do update
      set slot = excluded.slot, start_min = excluded.start_min, end_min = excluded.end_min, kids = excluded.kids,
          rate = excluded.rate, meal = excluded.meal, phone = excluded.phone, address = excluded.address;
    if me.role = 'famille' then
      update garde_codes set kids_default = k, rate_default = coalesce(r, rate_default), meal_default = ml,
        phone_default = coalesce(ph, phone_default), address_default = coalesce(ad, address_default) where id = me.id;
    end if;
  end if;

  -- les validations des autres sur l'ancien créneau tombent
  for b in delete from garde_bookings where day = p_date and (family_id = me.id or nanny_id = me.id) returning * loop
    perform garde_notify(case me.role when 'famille' then b.nanny_id else b.family_id end, 'change', p_date,
      me.label || ' a modifié son créneau du ' || garde_fr_date(p_date) || ' : ta validation a été retirée.');
  end loop;
  return 'changed';
end $$;

-- ---------------------------------------------------------------------
--  Fonctions appelées par l'appli
-- ---------------------------------------------------------------------
create or replace function garde_state(p_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key); orole text := garde_other_role(me.role); t date := garde_today();
begin
  if me.role = 'admin' then
    return jsonb_build_object('me', jsonb_build_object('id', me.id, 'role', me.role, 'label', me.label), 'today', t, 'ad', garde_ad_meta());
  end if;
  return jsonb_build_object(
    'me', jsonb_build_object('id', me.id, 'role', me.role, 'label', me.label, 'pv', me.photo_v,
                             'kids_default', me.kids_default, 'rate_default', me.rate_default, 'meal_default', me.meal_default,
                             'phone_default', me.phone_default, 'address_default', me.address_default),
    'today', t,
    'slots', jsonb_build_object('sortie', garde_slot_label('sortie'), 'soiree', garde_slot_label('soiree'), 'complete', garde_slot_label('complete')),
    'vapid', garde_vapid_public(),
    'ad', garde_ad_meta(),
    -- partenaires : les nounous pour une famille, les familles pour une nounou
    -- (actifs, ou inactifs mais présents dans mon historique de gardes)
    'partners', coalesce((
      select jsonb_object_agg(c.id, jsonb_build_object('label', c.label, 'pv', c.photo_v, 'active', c.active))
      from garde_codes c
      where c.role = orole
        and (c.active or exists (select 1 from garde_bookings b
                                 where (b.family_id = c.id and b.nanny_id = me.id) or (b.nanny_id = c.id and b.family_id = me.id)))
    ), '{}'),
    'mine', coalesce((
      select jsonb_object_agg(day, jsonb_build_object('slot', slot, 's', start_min, 'e', end_min, 'kids', kids, 'rate', rate,
                                                      'meal', meal, 'phone', phone, 'address', address))
      from garde_slots where code_id = me.id and day >= t - 400), '{}'),
    'others', coalesce((
      select jsonb_object_agg(d, arr) from (
        select s.day::text as d, jsonb_agg(jsonb_build_object(
          'id', s.code_id, 'slot', s.slot, 's', s.start_min, 'e', s.end_min, 'kids', s.kids, 'rate', s.rate, 'meal', s.meal,
          -- plages déjà confirmées par ce partenaire avec quelqu'un d'autre (sans dire avec qui)
          'taken', coalesce((select jsonb_agg(jsonb_build_array(b.start_min, b.end_min)) from garde_bookings b
                             where b.day = s.day and b.lock_family and b.lock_nanny
                               and ((orole = 'nounou' and b.nanny_id = s.code_id and b.family_id <> me.id)
                                 or (orole = 'famille' and b.family_id = s.code_id and b.nanny_id <> me.id))), '[]'::jsonb)
        )) as arr
        from garde_slots s join garde_codes c on c.id = s.code_id
        where c.role = orole and c.active and s.day >= t - 7
        group by s.day) x), '{}'),
    'bookings', coalesce((
      select jsonb_agg(jsonb_build_object(
        'day', b.day,
        'partner', case me.role when 'famille' then b.nanny_id else b.family_id end,
        'slot', b.slot, 's', b.start_min, 'e', b.end_min, 'kids', b.kids, 'rate', b.rate, 'meal', b.meal,
        'mine', case me.role when 'famille' then b.lock_family else b.lock_nanny end,
        'theirs', case me.role when 'famille' then b.lock_nanny else b.lock_family end,
        -- coordonnées de la famille : seulement pour la nounou, garde confirmée, à partir du jour même
        'contact_day', case when me.role = 'nounou' and b.lock_family and b.lock_nanny and b.day > t then true end,
        'phone', case when me.role = 'nounou' and b.lock_family and b.lock_nanny and b.day <= t then fs.phone end,
        'address', case when me.role = 'nounou' and b.lock_family and b.lock_nanny and b.day <= t then fs.address end) order by b.day)
      from garde_bookings b
      left join garde_slots fs on fs.code_id = b.family_id and fs.day = b.day
      where (b.family_id = me.id or b.nanny_id = me.id) and b.day >= t - 400), '[]'),
    'notifications', coalesce((
      select jsonb_agg(x order by x.ts desc) from (
        select n.id, n.type, n.day as date, n.text, (extract(epoch from n.ts) * 1000)::bigint as ts, n.read
        from garde_notifs n where n.recipient_id = me.id order by n.ts desc limit 50) x), '[]'));
end $$;

-- Photos (vignettes) : demandées seulement quand leur version change
create or replace function garde_photos(p_key text, p_ids int[]) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key);
begin
  return coalesce((select jsonb_object_agg(id, jsonb_build_object('photo', photo, 'pv', photo_v))
                   from garde_codes
                   where id = any (p_ids)
                     and (me.role = 'admin' or id = me.id or role = garde_other_role(me.role))), '{}');
end $$;

-- Changer sa photo (ou celle de n'importe qui pour l'admin). p_photo null = supprimer.
create or replace function garde_set_photo(p_key text, p_photo text, p_id int default null) returns boolean
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key); target int := coalesce(p_id, me.id);
begin
  if target <> me.id then perform garde_require(me, array['admin']); end if;
  if p_photo is not null and (p_photo not like 'data:image/%' or length(p_photo) > 200000) then
    raise exception 'Image invalide ou trop lourde';
  end if;
  update garde_codes set photo = p_photo, photo_v = photo_v + 1 where id = target;
  return true;
end $$;

-- Choisir / modifier / retirer (p_slot = null) son créneau d'un jour.
-- p_slot : sortie | soiree | complete | custom (avec p_start / p_end en minutes depuis minuit)
-- Familles : p_kids (nombre d'enfants), p_rate (tarif horaire proposé, en €), p_meal (repas inclus),
-- p_phone / p_address (coordonnées, montrées à la nounou le jour de la garde)
create or replace function garde_set_slot(p_key text, p_date date, p_slot text,
  p_start int default null, p_end int default null, p_kids int default null, p_rate numeric default null,
  p_meal boolean default null, p_phone text default null, p_address text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key);
begin
  perform garde_require(me, array['famille', 'nounou']);
  perform garde_check_date(p_date);
  if p_slot is not null and p_slot not in ('sortie', 'soiree', 'complete', 'custom') then raise exception 'Créneau inconnu'; end if;
  if garde_apply_slot(me, p_date, p_slot, p_start, p_end, p_kids, p_rate, p_meal, p_phone, p_address) = 'locked' then
    raise exception 'Tu as validé une garde ce jour-là : retire ta validation d''abord.';
  end if;
  return garde_state(p_key);
end $$;

-- Créneaux récurrents : p_weekdays = jours ISO (1 = lundi … 7 = dimanche)
create or replace function garde_set_recurring(p_key text, p_weekdays int[], p_slot text, p_from date, p_to date,
  p_start int default null, p_end int default null, p_kids int default null, p_rate numeric default null,
  p_meal boolean default null, p_phone text default null, p_address text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key); d date; r text; n_changed int := 0; n_locked int := 0;
  d_from date := greatest(p_from, garde_today());
begin
  perform garde_require(me, array['famille', 'nounou']);
  if p_slot is not null and p_slot not in ('sortie', 'soiree', 'complete', 'custom') then raise exception 'Créneau inconnu'; end if;
  if p_weekdays is null or cardinality(p_weekdays) = 0 then raise exception 'Choisis au moins un jour de la semaine'; end if;
  if p_to is null or p_to < d_from then raise exception 'Période invalide'; end if;
  if p_to > d_from + 366 then raise exception 'Période limitée à un an'; end if;
  for d in select g::date from generate_series(d_from, p_to, interval '1 day') g loop
    if extract(isodow from d)::int = any (p_weekdays) then
      r := garde_apply_slot(me, d, p_slot, p_start, p_end, p_kids, p_rate, p_meal, p_phone, p_address);
      if r = 'changed' then n_changed := n_changed + 1; elsif r = 'locked' then n_locked := n_locked + 1; end if;
      select * into me from garde_codes where id = me.id;  -- valeurs par défaut à jour
    end if;
  end loop;
  return garde_state(p_key) || jsonb_build_object('result', jsonb_build_object('changed', n_changed, 'locked', n_locked));
end $$;

-- Valider / verrouiller une garde avec un partenaire
create or replace function garde_lock(p_key text, p_date date, p_partner int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key); p garde_codes; fam int; nan int; fs garde_slots; ns garde_slots;
  b garde_bookings; x garde_bookings; msg text;
begin
  perform garde_require(me, array['famille', 'nounou']);
  perform garde_check_date(p_date);
  select * into p from garde_codes where id = p_partner and role = garde_other_role(me.role) and active;
  if not found then raise exception 'Interlocuteur inconnu ou désactivé'; end if;
  fam := case me.role when 'famille' then me.id else p.id end;
  nan := case me.role when 'famille' then p.id else me.id end;

  select * into fs from garde_slots where code_id = fam and day = p_date;
  if not found then raise exception 'Pas de correspondance ce jour-là.'; end if;
  select * into ns from garde_slots where code_id = nan and day = p_date;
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
  if (me.role = 'famille' and b.lock_family) or (me.role = 'nounou' and b.lock_nanny) then return garde_state(p_key); end if;

  update garde_bookings
     set lock_family = lock_family or me.role = 'famille', lock_nanny = lock_nanny or me.role = 'nounou'
   where id = b.id returning * into b;

  if b.lock_family and b.lock_nanny then
    msg := '✅ Garde confirmée le ' || garde_fr_date(p_date) || ' : ' || garde_slot_text(b.slot, b.start_min, b.end_min)
        || garde_terms(b.kids, b.rate, b.meal) || ' — ' || garde_label(fam) || ' avec ' || garde_label(nan) || '.';
    perform garde_notify(fam, 'confirmed', p_date, msg);
    perform garde_notify(nan, 'confirmed', p_date, msg);
    -- les autres propositions devenues impossibles tombent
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
  end if;
  return garde_state(p_key);
end $$;

-- Retirer sa validation, ou annuler une garde confirmée
create or replace function garde_unlock(p_key text, p_date date, p_partner int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key); p garde_codes; b garde_bookings;
begin
  perform garde_require(me, array['famille', 'nounou']);
  perform garde_check_date(p_date);
  select * into p from garde_codes where id = p_partner and role = garde_other_role(me.role);
  if not found then raise exception 'Interlocuteur inconnu'; end if;
  select * into b from garde_bookings where day = p_date
     and family_id = case me.role when 'famille' then me.id else p.id end
     and nanny_id = case me.role when 'famille' then p.id else me.id end;
  if not found or not (case me.role when 'famille' then b.lock_family else b.lock_nanny end) then
    return garde_state(p_key);
  end if;

  delete from garde_bookings where id = b.id;
  if b.lock_family and b.lock_nanny then
    perform garde_notify(p.id, 'cancel', p_date, '❌ ANNULATION : ' || me.label || ' a annulé la garde confirmée du '
      || garde_fr_date(p_date) || ' (' || garde_slot_text(b.slot, b.start_min, b.end_min) || ').');
  else
    perform garde_notify(p.id, 'unlock', p_date, me.label || ' a retiré sa validation du ' || garde_fr_date(p_date) || '.');
  end if;
  return garde_state(p_key);
end $$;

-- Marquer des notifications comme lues (toutes si p_ids est null)
create or replace function garde_read(p_key text, p_ids uuid[] default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key);
begin
  update garde_notifs set read = true where recipient_id = me.id and (p_ids is null or id = any (p_ids));
  return garde_state(p_key);
end $$;

-- Notifications push : abonner / désabonner cet appareil, envoyer un test
create or replace function garde_push_subscribe(p_key text, p_endpoint text, p_p256dh text, p_auth text) returns boolean
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key);
begin
  if p_endpoint not like 'https://%' or length(p_endpoint) > 1000 or length(p_p256dh) > 200 or length(p_auth) > 100 then
    raise exception 'Abonnement invalide';
  end if;
  insert into garde_push_subs (endpoint, code_id, p256dh, auth) values (p_endpoint, me.id, p_p256dh, p_auth)
  on conflict (endpoint) do update set code_id = excluded.code_id, p256dh = excluded.p256dh, auth = excluded.auth, last_seen = now();
  delete from garde_push_subs where last_seen < now() - interval '60 days';
  return true;
end $$;

create or replace function garde_push_unsubscribe(p_key text, p_endpoint text) returns boolean
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key);
begin
  delete from garde_push_subs where endpoint = p_endpoint and code_id = me.id;
  return true;
end $$;

create or replace function garde_push_test(p_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key);
begin
  perform garde_notify(me.id, 'test', null, '🔔 Test : les notifications fonctionnent sur cet appareil !');
  return garde_state(p_key);
end $$;

-- Administration des codes
create or replace function garde_admin_codes(p_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key);
begin
  perform garde_require(me, array['admin']);
  return (select jsonb_agg(jsonb_build_object('id', id, 'role', role, 'label', label, 'code', code, 'pv', photo_v, 'active', active)
                           order by case role when 'famille' then 1 when 'nounou' then 2 else 3 end, id)
          from garde_codes);
end $$;

create or replace function garde_admin_save(p_key text, p_id int, p_label text, p_regen boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key);
begin
  perform garde_require(me, array['admin']);
  if coalesce(trim(p_label), '') = '' or length(p_label) > 60 then raise exception 'Nom invalide (1 à 60 caractères)'; end if;
  update garde_codes set label = trim(p_label), code = case when p_regen then garde_new_code() else code end where id = p_id;
  return garde_admin_codes(case when p_regen and p_id = me.id then (select code from garde_codes where id = me.id) else p_key end);
end $$;

create or replace function garde_admin_add(p_key text, p_role text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key); n int;
begin
  perform garde_require(me, array['admin']);
  if p_role not in ('famille', 'nounou') then raise exception 'Rôle inconnu'; end if;
  select count(*) + 1 into n from garde_codes where role = p_role;
  insert into garde_codes (role, label, code)
  values (p_role, case p_role when 'famille' then 'Famille ' else 'Nounou ' end || n, garde_new_code());
  return garde_admin_codes(p_key);
end $$;

-- Activer / désactiver une famille ou une nounou.
-- Désactiver : la personne ne peut plus se connecter, disparaît des listes, et ses gardes à venir sont annulées.
create or replace function garde_admin_set_active(p_key text, p_id int, p_active boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key); c garde_codes; b garde_bookings; other int;
begin
  perform garde_require(me, array['admin']);
  select * into c from garde_codes where id = p_id and role in ('famille', 'nounou');
  if not found then raise exception 'Code introuvable'; end if;
  if c.active = p_active then return garde_admin_codes(p_key); end if;
  update garde_codes set active = p_active where id = p_id;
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
    delete from garde_push_subs where code_id = p_id;
  end if;
  return garde_admin_codes(p_key);
end $$;

-- ---------------------------------------------------------------------
--  Encart publicitaire (image + lien), géré par l'admin
-- ---------------------------------------------------------------------
create or replace function garde_ad_meta() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'v', coalesce((select value::int from garde_config where key = 'ad_v'), 0),
    'link', (select value from garde_config where key = 'ad_link'),
    'has_image', exists (select 1 from garde_config where key = 'ad_image' and value is not null)) $$;

create or replace function garde_ad(p_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key);
begin
  return garde_ad_meta() || jsonb_build_object('image', (select value from garde_config where key = 'ad_image'));
end $$;

-- p_image : null = inchangée, '' = retirer ; p_link : null = inchangé, '' = retirer
create or replace function garde_admin_set_ad(p_key text, p_image text default null, p_link text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key);
begin
  perform garde_require(me, array['admin']);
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
  return garde_ad(p_key);
end $$;

-- ---------------------------------------------------------------------
--  Boîte à idées : propositions anonymes (200 caractères) et votes "+"
-- ---------------------------------------------------------------------
create or replace function garde_idea_list(p_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key);
begin
  return coalesce((
    select jsonb_agg(x order by x.votes desc, x.ts desc) from (
      select i.id, i.text, (extract(epoch from i.created_at) * 1000)::bigint as ts,
        (select count(*) from garde_idea_votes v where v.idea_id = i.id)::int as votes,
        exists (select 1 from garde_idea_votes v where v.idea_id = i.id and v.code_id = me.id) as voted,
        i.author_id = me.id as mine,
        case when me.role = 'admin' then c.label        -- seul l'admin voit le nom de l'auteur
             when c.role = 'famille' then 'Une famille'
             when c.role = 'nounou' then 'Une nounou'
             else 'L''équipe' end as author
      from garde_ideas i join garde_codes c on c.id = i.author_id) x), '[]');
end $$;

create or replace function garde_idea_add(p_key text, p_text text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key); t text := trim(regexp_replace(coalesce(p_text, ''), '\s+', ' ', 'g'));
begin
  if length(t) = 0 then raise exception 'Écris ton idée avant de l''envoyer'; end if;
  if length(t) > 200 then raise exception 'Idée trop longue (200 caractères maximum)'; end if;
  if (select count(*) from garde_ideas where author_id = me.id and created_at > now() - interval '1 hour') >= 5 then
    raise exception 'Doucement ! 5 idées par heure maximum.';
  end if;
  insert into garde_ideas (author_id, text) values (me.id, t);
  return garde_idea_list(p_key);
end $$;

-- Voter "+" (ou retirer son vote) sur l'idée de quelqu'un d'autre
create or replace function garde_idea_vote(p_key text, p_id int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key); a int;
begin
  select author_id into a from garde_ideas where id = p_id;
  if not found then raise exception 'Idée introuvable'; end if;
  if a = me.id then raise exception 'Tu ne peux pas voter pour ta propre idée'; end if;
  if exists (select 1 from garde_idea_votes where idea_id = p_id and code_id = me.id) then
    delete from garde_idea_votes where idea_id = p_id and code_id = me.id;
  else
    insert into garde_idea_votes (idea_id, code_id) values (p_id, me.id);
  end if;
  return garde_idea_list(p_key);
end $$;

create or replace function garde_idea_delete(p_key text, p_id int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me garde_codes := garde_me(p_key);
begin
  delete from garde_ideas where id = p_id and (author_id = me.id or me.role = 'admin');
  if not found then raise exception 'Tu ne peux supprimer que tes propres idées'; end if;
  return garde_idea_list(p_key);
end $$;

-- ---------------------------------------------------------------------
--  Droits : seules les fonctions de l'appli sont appelables depuis le web
-- ---------------------------------------------------------------------
revoke all on table garde_codes, garde_slots, garde_bookings, garde_notifs, garde_push_subs, garde_config,
  garde_ideas, garde_idea_votes from anon, authenticated;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname like 'garde\_%' loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;
grant execute on function
  garde_state(text), garde_photos(text, int[]), garde_set_photo(text, text, int),
  garde_set_slot(text, date, text, int, int, int, numeric, boolean, text, text),
  garde_set_recurring(text, int[], text, date, date, int, int, int, numeric, boolean, text, text),
  garde_lock(text, date, int), garde_unlock(text, date, int), garde_read(text, uuid[]),
  garde_push_subscribe(text, text, text, text), garde_push_unsubscribe(text, text), garde_push_test(text),
  garde_admin_codes(text), garde_admin_save(text, int, text, boolean), garde_admin_add(text, text),
  garde_admin_set_active(text, int, boolean),
  garde_ad(text), garde_admin_set_ad(text, text, text),
  garde_idea_list(text), garde_idea_add(text, text), garde_idea_vote(text, int), garde_idea_delete(text, int)
  to anon;

-- ---------------------------------------------------------------------
--  Résultat : la liste des codes d'accès
-- ---------------------------------------------------------------------
select role as "rôle", label as "nom", code as "code d'accès", case when active then 'oui' else 'non' end as "actif"
from garde_codes order by case role when 'admin' then 0 when 'famille' then 1 else 2 end, id;
