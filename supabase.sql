-- =====================================================================
--  Garde des enfants — script Supabase
--  À coller dans Supabase > SQL Editor > New query, puis "Run".
--  Le script peut être collé tel quel, puis relancé sans risque.
--  Ensuite, change les codes d'accès avec une petite requête à part :
--    update garde_keys set code = 'mon-code-parent' where role = 'parent';
--    update garde_keys set code = 'mon-code-nounou' where role = 'nounou';
-- =====================================================================

create table if not exists garde_keys (
  role text primary key check (role in ('parent', 'nounou')),
  code text not null
);

insert into garde_keys (role, code) values
  ('parent', 'CHANGE-MOI-code-parent'),   -- codes provisoires, à changer ensuite
  ('nounou', 'CHANGE-MOI-code-nounou')
on conflict (role) do nothing;           -- relancer le script ne touche pas aux codes déjà changés

-- ---------------------------------------------------------------------
create table if not exists garde_days (
  day date primary key,
  parent text check (parent in ('sortie', 'soiree', 'complete')),  -- besoin
  nounou text check (nounou in ('sortie', 'soiree', 'complete')),  -- disponibilité
  lock_parent boolean not null default false,
  lock_nounou boolean not null default false
);

create table if not exists garde_notifications (
  id uuid primary key default gen_random_uuid(),
  recipient text not null check (recipient in ('parent', 'nounou')),
  type text not null,          -- lock | unlock | confirmed | change | cancel
  day date,
  text text not null,
  ts timestamptz not null default now(),
  read boolean not null default false
);

-- Personne n'accède directement aux tables : tout passe par les fonctions
-- ci-dessous, qui vérifient le code d'accès et les règles.
alter table garde_keys enable row level security;
alter table garde_days enable row level security;
alter table garde_notifications enable row level security;

-- ---------------------------------------------------------------------
--  Fonctions internes
-- ---------------------------------------------------------------------
create or replace function garde_role(p_key text) returns text
language plpgsql stable security definer set search_path = public as $$
declare r text;
begin
  select role into r from garde_keys where code = p_key;
  if r is null then
    perform pg_sleep(1);  -- ralentit les essais au hasard
    raise exception 'Code d''accès invalide' using errcode = '28000';
  end if;
  return r;
end $$;

create or replace function garde_other(r text) returns text
language sql immutable as $$ select case r when 'parent' then 'nounou' else 'parent' end $$;

create or replace function garde_today() returns date
language sql stable as $$ select (now() at time zone 'Europe/Paris')::date $$;

-- besoin du parent vs disponibilité de la nounou
create or replace function garde_match(need text, offer text) returns text
language sql immutable as $$
  select case
    when need is null or offer is null then null
    when need = offer or offer = 'complete' then 'full'   -- la dispo couvre le besoin
    when need = 'complete' then 'partial'                  -- seulement une moitié
    else 'none' end $$;

create or replace function garde_status(d garde_days) returns text
language sql immutable as $$
  select case
    when d.lock_parent and d.lock_nounou then 'confirmed'
    when d.lock_parent or d.lock_nounou then 'pending'
    when garde_match(d.parent, d.nounou) = 'full' then 'match'
    when garde_match(d.parent, d.nounou) = 'partial' then 'partial'
    when garde_match(d.parent, d.nounou) = 'none' then 'nomatch'
    when d.parent is not null then 'need'
    when d.nounou is not null then 'offer'
    else 'empty' end $$;

create or replace function garde_slot_label(s text) returns text
language sql immutable as $$
  select case s
    when 'sortie' then 'Sortie d''école (17h30–19h30)'
    when 'soiree' then 'Soirée (19h30–23h30)'
    when 'complete' then 'Soirée complète (17h30–23h30)' end $$;

create or replace function garde_label(r text) returns text
language sql immutable as $$ select case r when 'parent' then 'Le parent' else 'La nounou' end $$;

create or replace function garde_fr_date(d date) returns text
language sql immutable as $$
  select (array['dimanche','lundi','mardi','mercredi','jeudi','vendredi','samedi'])[extract(dow from d)::int + 1]
    || ' ' || extract(day from d)::int || ' '
    || (array['janvier','février','mars','avril','mai','juin','juillet','août','septembre','octobre','novembre','décembre'])[extract(month from d)::int] $$;

create or replace function garde_notify(p_to text, p_type text, p_day date, p_text text) returns void
language sql security definer set search_path = public as $$
  delete from garde_notifications where ts < now() - interval '90 days';
  insert into garde_notifications (recipient, type, day, text) values (p_to, p_type, p_day, p_text);
$$;

create or replace function garde_check_date(p_date date) returns void
language plpgsql stable as $$
begin
  if p_date is null then raise exception 'Date invalide'; end if;
  if p_date < garde_today() then raise exception 'Ce jour est passé'; end if;
end $$;

-- ---------------------------------------------------------------------
--  Fonctions appelées par l'appli
-- ---------------------------------------------------------------------
create or replace function garde_state(p_key text) returns json
language plpgsql security definer set search_path = public as $$
declare r text := garde_role(p_key);
begin
  return json_build_object(
    'role', r,
    'today', garde_today(),
    'slots', json_build_object('sortie', garde_slot_label('sortie'), 'soiree', garde_slot_label('soiree'), 'complete', garde_slot_label('complete')),
    'days', coalesce((
      select json_object_agg(d.day::text, json_build_object(
        'parent', d.parent, 'nounou', d.nounou,
        'lock', json_build_object('parent', d.lock_parent, 'nounou', d.lock_nounou),
        'status', garde_status(d), 'match', garde_match(d.parent, d.nounou)))
      from garde_days d
      where d.day >= garde_today() - 62
        and (d.parent is not null or d.nounou is not null or d.lock_parent or d.lock_nounou)
    ), '{}'::json),
    'notifications', coalesce((
      select json_agg(x order by x.ts desc) from (
        select n.id, n.type, n.day as date, n.text, (extract(epoch from n.ts) * 1000)::bigint as ts, n.read
        from garde_notifications n where n.recipient = r order by n.ts desc limit 50) x
    ), '[]'::json));
end $$;

-- Choisir / modifier / retirer (p_slot = null) son créneau
create or replace function garde_set_slot(p_key text, p_date date, p_slot text) returns json
language plpgsql security definer set search_path = public as $$
declare r text := garde_role(p_key); o text := garde_other(r); d garde_days;
begin
  perform garde_check_date(p_date);
  if p_slot is not null and p_slot not in ('sortie', 'soiree', 'complete') then raise exception 'Créneau inconnu'; end if;
  insert into garde_days (day) values (p_date) on conflict do nothing;
  select * into d from garde_days where day = p_date for update;

  if (r = 'parent' and d.lock_parent) or (r = 'nounou' and d.lock_nounou) then
    raise exception 'Tu as verrouillé ce créneau : déverrouille-le d''abord.';
  end if;
  if (case r when 'parent' then d.parent else d.nounou end) is not distinct from p_slot then
    return garde_state(p_key);
  end if;

  -- changer son créneau fait tomber la validation de l'autre
  if r = 'parent' then update garde_days set parent = p_slot, lock_nounou = false where day = p_date;
  else update garde_days set nounou = p_slot, lock_parent = false where day = p_date;
  end if;
  if (o = 'parent' and d.lock_parent) or (o = 'nounou' and d.lock_nounou) then
    perform garde_notify(o, 'change', p_date,
      garde_label(r) || ' a modifié le ' || garde_fr_date(p_date) || ' : ta validation a été retirée.');
  end if;
  return garde_state(p_key);
end $$;

-- Valider / verrouiller le créneau
create or replace function garde_lock(p_key text, p_date date) returns json
language plpgsql security definer set search_path = public as $$
declare r text := garde_role(p_key); o text := garde_other(r); d garde_days; mine boolean; theirs boolean; msg text;
begin
  perform garde_check_date(p_date);
  select * into d from garde_days where day = p_date for update;
  if not found or garde_match(d.parent, d.nounou) is distinct from 'full' then
    raise exception 'Pas de correspondance complète sur ce jour.';
  end if;
  mine   := case r when 'parent' then d.lock_parent else d.lock_nounou end;
  theirs := case r when 'parent' then d.lock_nounou else d.lock_parent end;
  if mine then return garde_state(p_key); end if;

  if r = 'parent' then update garde_days set lock_parent = true where day = p_date;
  else update garde_days set lock_nounou = true where day = p_date;
  end if;

  if theirs then
    msg := '✅ Rendez-vous confirmé le ' || garde_fr_date(p_date) || ' : ' || garde_slot_label(d.parent) || '.';
    perform garde_notify(o, 'confirmed', p_date, msg);
    perform garde_notify(r, 'confirmed', p_date, msg);
  else
    perform garde_notify(o, 'lock', p_date, garde_label(r) || ' a validé le ' || garde_fr_date(p_date)
      || ' (' || garde_slot_label(d.parent) || '). À toi de verrouiller !');
  end if;
  return garde_state(p_key);
end $$;

-- Retirer sa validation / annuler un rendez-vous confirmé
create or replace function garde_unlock(p_key text, p_date date) returns json
language plpgsql security definer set search_path = public as $$
declare r text := garde_role(p_key); o text := garde_other(r); d garde_days; mine boolean; theirs boolean;
begin
  perform garde_check_date(p_date);
  select * into d from garde_days where day = p_date for update;
  if not found then return garde_state(p_key); end if;
  mine   := case r when 'parent' then d.lock_parent else d.lock_nounou end;
  theirs := case r when 'parent' then d.lock_nounou else d.lock_parent end;
  if not mine then return garde_state(p_key); end if;

  if theirs then
    -- ANNULATION d'un rendez-vous confirmé : les deux verrous tombent
    update garde_days set lock_parent = false, lock_nounou = false where day = p_date;
    perform garde_notify(o, 'cancel', p_date, '❌ ANNULATION : ' || lower(garde_label(r))
      || ' a annulé le rendez-vous confirmé du ' || garde_fr_date(p_date) || ' (' || garde_slot_label(d.parent) || ').');
  else
    if r = 'parent' then update garde_days set lock_parent = false where day = p_date;
    else update garde_days set lock_nounou = false where day = p_date;
    end if;
    perform garde_notify(o, 'unlock', p_date, garde_label(r) || ' a retiré sa validation du ' || garde_fr_date(p_date) || '.');
  end if;
  return garde_state(p_key);
end $$;

-- Marquer des notifications comme lues (toutes si p_ids est null)
create or replace function garde_read(p_key text, p_ids uuid[] default null) returns json
language plpgsql security definer set search_path = public as $$
declare r text := garde_role(p_key);
begin
  update garde_notifications set read = true
  where recipient = r and (p_ids is null or id = any (p_ids));
  return garde_state(p_key);
end $$;

-- ---------------------------------------------------------------------
--  Droits : seules les 5 fonctions de l'appli sont appelables depuis le web
-- ---------------------------------------------------------------------
revoke all on table garde_keys, garde_days, garde_notifications from anon, authenticated;
revoke execute on function
  garde_role(text), garde_notify(text, text, date, text), garde_check_date(date)
  from public, anon, authenticated;
grant execute on function
  garde_state(text), garde_set_slot(text, date, text), garde_lock(text, date),
  garde_unlock(text, date), garde_read(text, uuid[])
  to anon;
