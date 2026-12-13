-- =====================================================================
--  Werklijsten – database-opzet voor Supabase
--  Plak dit hele bestand in Supabase: SQL Editor -> New query -> Run.
--  Je kunt het veilig opnieuw draaien (bijvoorbeeld na een update):
--  bestaande gegevens blijven bewaard.
--
--  Opzet: de tabellen zijn van buitenaf NIET direct te lezen of te
--  wijzigen (row level security zonder policies). De app praat alleen
--  via de functies hieronder, die elke keer de inlog (sessie) en de rol
--  controleren. Pincodes worden alleen versleuteld (bcrypt) opgeslagen.
-- =====================================================================

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

-- ---------- Tabellen -------------------------------------------------

create table if not exists public.wl_medewerkers (
  id               uuid primary key default gen_random_uuid(),
  voornaam         text not null,
  achternaam       text not null,
  pin_hash         text not null,
  rol              text not null default 'medewerker' check (rol in ('hoofdbeheerder','beheerder','medewerker')),
  actief           boolean not null default true,
  fouten           int not null default 0,
  geblokkeerd_tot  timestamptz,
  aangemaakt       timestamptz not null default now()
);
create unique index if not exists wl_medewerkers_naam
  on public.wl_medewerkers (lower(voornaam), lower(achternaam)) where actief;

-- Rollen: hoofdbeheerder (alles), beheerder = leidinggevende (eigen groepen), medewerker
alter table public.wl_medewerkers drop constraint if exists wl_medewerkers_rol_check;
alter table public.wl_medewerkers add constraint wl_medewerkers_rol_check
  check (rol in ('hoofdbeheerder','beheerder','medewerker'));
-- Bestaande installatie: de eerste beheerder wordt hoofdbeheerder
update public.wl_medewerkers set rol = 'hoofdbeheerder'
 where id = (select id from public.wl_medewerkers where actief and rol = 'beheerder' order by aangemaakt limit 1)
   and not exists (select 1 from public.wl_medewerkers where actief and rol = 'hoofdbeheerder');

-- Na aanmaken of resetten (standaardpincode 123456) moet de medewerker eerst een eigen pincode kiezen
alter table public.wl_medewerkers add column if not exists pin_wijzigen boolean not null default false;

create table if not exists public.wl_sessies (
  token          text primary key,
  medewerker_id  uuid not null references public.wl_medewerkers on delete cascade,
  verloopt       timestamptz not null
);

create table if not exists public.wl_groepen (
  id        uuid primary key default gen_random_uuid(),
  naam      text not null,
  alles     boolean not null default false,   -- leden van deze groep zien alle lijsten
  volgorde  int not null default 0
);
create unique index if not exists wl_groepen_naam on public.wl_groepen (lower(naam));

create table if not exists public.wl_medewerker_groepen (
  medewerker_id  uuid not null references public.wl_medewerkers on delete cascade,
  groep_id       uuid not null references public.wl_groepen on delete cascade,
  primary key (medewerker_id, groep_id)
);

create table if not exists public.wl_lijsten (
  id             uuid primary key default gen_random_uuid(),
  naam           text not null,
  categorie      text not null default '',
  frequentie     text not null default 'dagelijks' check (frequentie in ('dagelijks','wekelijks')),
  medewerker_id  uuid references public.wl_medewerkers on delete set null,
  taken          jsonb not null default '[]',
  actief         boolean not null default true,
  aangemaakt     timestamptz not null default now()
);

alter table public.wl_lijsten add column if not exists groep_id uuid references public.wl_groepen on delete set null;

create table if not exists public.wl_aftekeningen (
  lijst_id       uuid not null references public.wl_lijsten on delete cascade,
  taak_id        text not null,
  periode        date not null,           -- de dag, of de maandag van de week bij wekelijkse lijsten
  medewerker_id  uuid references public.wl_medewerkers on delete set null,
  naam           text not null,            -- naam op moment van aftekenen (blijft in de export staan)
  tijd           timestamptz not null default now(),
  opmerking      text,
  primary key (lijst_id, taak_id, periode)
);
create index if not exists wl_aftekeningen_periode on public.wl_aftekeningen (periode);

-- Opmerking bij een hele lijst, per dag (of per week bij wekelijkse lijsten)
create table if not exists public.wl_lijst_opmerkingen (
  lijst_id       uuid not null references public.wl_lijsten on delete cascade,
  periode        date not null,
  tekst          text not null,
  medewerker_id  uuid references public.wl_medewerkers on delete set null,
  naam           text not null,
  tijd           timestamptz not null default now(),
  primary key (lijst_id, periode)
);
create index if not exists wl_lijst_opmerkingen_periode on public.wl_lijst_opmerkingen (periode);

-- Foto bij een afgetekende taak (verkleinde JPEG). Verdwijnt mee als de aftekening wordt ingetrokken.
create table if not exists public.wl_fotos (
  lijst_id       uuid not null,
  taak_id        text not null,
  periode        date not null,
  data           text not null,
  naam           text not null,
  tijd           timestamptz not null default now(),
  primary key (lijst_id, taak_id, periode),
  foreign key (lijst_id, taak_id, periode) references public.wl_aftekeningen on delete cascade
);

-- Wekelijkse controle van een lijst door een beheerder
create table if not exists public.wl_controles (
  lijst_id       uuid not null references public.wl_lijsten on delete cascade,
  week           date not null,            -- maandag van de week
  status         text not null check (status in ('akkoord','niet_akkoord')),
  opmerking      text,
  medewerker_id  uuid references public.wl_medewerkers on delete set null,
  naam           text not null,
  tijd           timestamptz not null default now(),
  primary key (lijst_id, week)
);

alter table public.wl_medewerkers  enable row level security;
alter table public.wl_groepen      enable row level security;
alter table public.wl_medewerker_groepen enable row level security;
alter table public.wl_controles    enable row level security;
alter table public.wl_sessies      enable row level security;
alter table public.wl_lijsten      enable row level security;
alter table public.wl_aftekeningen enable row level security;
alter table public.wl_lijst_opmerkingen enable row level security;
alter table public.wl_fotos enable row level security;
revoke all on public.wl_medewerkers, public.wl_sessies, public.wl_lijsten, public.wl_aftekeningen,
              public.wl_lijst_opmerkingen, public.wl_fotos, public.wl_groepen, public.wl_medewerker_groepen,
              public.wl_controles from anon, authenticated;

-- Oude versies van functies waarvan de parameters zijn veranderd
drop function if exists public.wl_lijst_opslaan(text, uuid, text, text, text, uuid, jsonb);
drop function if exists public.wl_medewerker_opslaan(text, uuid, text, text, text, text);

-- ---------- Hulpfuncties (niet van buitenaf aan te roepen) -------------

create or replace function public.wl_vandaag() returns date
language sql stable set search_path = public, extensions as
$$ select (now() at time zone 'Europe/Amsterdam')::date $$;

create or replace function public.wl_check_pin(p_pin text) returns void
language plpgsql set search_path = public, extensions as $$
begin
  if p_pin is null or p_pin !~ '^[0-9]{6}$' then
    raise exception 'PIN_ONGELDIG';
  end if;
end $$;

create or replace function public.wl_me_json(m public.wl_medewerkers) returns json
language sql stable set search_path = public, extensions as $$
  select json_build_object('id', m.id, 'voornaam', m.voornaam, 'achternaam', m.achternaam,
                           'naam', m.voornaam || ' ' || m.achternaam, 'rol', m.rol,
                           'pin_wijzigen', m.pin_wijzigen)
$$;

create or replace function public.wl_sessie(p_token text) returns public.wl_medewerkers
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers;
begin
  select mw.* into m
    from wl_sessies s join wl_medewerkers mw on mw.id = s.medewerker_id
   where s.token = p_token and s.verloopt > now() and mw.actief;
  if not found then
    raise exception 'SESSIE_VERLOPEN';
  end if;
  if m.pin_wijzigen then
    raise exception 'PIN_WIJZIGEN';
  end if;
  update wl_sessies set verloopt = now() + interval '30 days'
   where token = p_token and verloopt < now() + interval '29 days';
  return m;
end $$;

create or replace function public.wl_beheerder(p_token text) returns public.wl_medewerkers
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers;
begin
  m := wl_sessie(p_token);
  if m.rol not in ('beheerder', 'hoofdbeheerder') then
    raise exception 'GEEN_RECHT';
  end if;
  return m;
end $$;

create or replace function public.wl_hoofd(p_token text) returns public.wl_medewerkers
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers;
begin
  m := wl_sessie(p_token);
  if m.rol <> 'hoofdbeheerder' then
    raise exception 'GEEN_RECHT';
  end if;
  return m;
end $$;

-- Mag deze persoon lijsten in deze groep beheren? (null = 'geen groep')
create or replace function public.wl_mag_groep(m public.wl_medewerkers, p_groep uuid) returns boolean
language sql stable security definer set search_path = public, extensions as $$
  select m.rol = 'hoofdbeheerder'
      or exists (select 1 from wl_medewerker_groepen mg join wl_groepen g on g.id = mg.groep_id
                  where mg.medewerker_id = m.id and (g.alles or g.id = p_groep))
$$;

-- Mag deze medewerker deze lijst zien en aftekenen?
-- Beheerders en leden van een groep met 'alles' zien alles; lijsten zonder groep ziet iedereen.
create or replace function public.wl_mag_lijst(m public.wl_medewerkers, p_lijst uuid) returns boolean
language sql stable security definer set search_path = public, extensions as $$
  select exists (
    select 1 from wl_lijsten l
     where l.id = p_lijst and l.actief
       and (l.groep_id is null or m.rol = 'hoofdbeheerder'
            or exists (select 1 from wl_medewerker_groepen mg join wl_groepen g on g.id = mg.groep_id
                        where mg.medewerker_id = m.id and (g.alles or g.id = l.groep_id))))
$$;

create or replace function public.wl_groepen_json() returns json
language sql stable security definer set search_path = public, extensions as $$
  select coalesce(json_agg(json_build_object('id', id, 'naam', naam, 'alles', alles, 'volgorde', volgorde)
                           order by volgorde, naam), '[]') from wl_groepen
$$;

create or replace function public.wl_lijsten_json(m public.wl_medewerkers) returns json
language sql stable security definer set search_path = public, extensions as $$
  select coalesce(json_agg(json_build_object('id', l.id, 'naam', l.naam, 'categorie', l.categorie, 'frequentie', l.frequentie,
                                             'medewerker_id', l.medewerker_id, 'groep_id', l.groep_id, 'taken', l.taken)
                           order by l.categorie, l.naam), '[]')
    from wl_lijsten l where l.actief and (m is null or wl_mag_lijst(m, l.id))
$$;

-- ---------- Inloggen -------------------------------------------------

create or replace function public.wl_status() returns json
language sql stable security definer set search_path = public, extensions as $$
  select json_build_object('ingericht', exists (select 1 from wl_medewerkers where actief))
$$;

create or replace function public.wl_login(p_voornaam text, p_achternaam text, p_pin text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers; t text;
begin
  select * into m from wl_medewerkers
   where actief
     and lower(trim(voornaam))   = lower(trim(p_voornaam))
     and lower(trim(achternaam)) = lower(trim(p_achternaam));
  if not found then
    perform pg_sleep(0.4);
    return json_build_object('fout', 'LOGIN_ONJUIST');
  end if;
  if m.geblokkeerd_tot > now() then
    return json_build_object('fout', 'GEBLOKKEERD');
  end if;
  if p_pin is null or m.pin_hash <> crypt(p_pin, m.pin_hash) then
    -- 5 foute pogingen achter elkaar: 15 minuten geblokkeerd
    update wl_medewerkers
       set fouten = case when fouten + 1 >= 5 then 0 else fouten + 1 end,
           geblokkeerd_tot = case when fouten + 1 >= 5 then now() + interval '15 minutes' else geblokkeerd_tot end
     where id = m.id;
    return json_build_object('fout', case when m.fouten + 1 >= 5 then 'GEBLOKKEERD' else 'LOGIN_ONJUIST' end);
  end if;
  update wl_medewerkers set fouten = 0, geblokkeerd_tot = null where id = m.id;
  delete from wl_sessies where verloopt < now();
  t := encode(gen_random_bytes(32), 'hex');
  insert into wl_sessies (token, medewerker_id, verloopt) values (t, m.id, now() + interval '30 days');
  return json_build_object('token', t, 'me', wl_me_json(m));
end $$;

-- Alleen te gebruiken zolang er nog niemand bestaat: maakt de eerste beheerder.
create or replace function public.wl_eerste_beheerder(p_voornaam text, p_achternaam text, p_pin text) returns json
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform pg_advisory_xact_lock(424242);
  if exists (select 1 from wl_medewerkers where actief) then
    raise exception 'AL_INGERICHT';
  end if;
  perform wl_check_pin(p_pin);
  if p_pin = '123456' then
    raise exception 'PIN_STANDAARD';
  end if;
  if coalesce(trim(p_voornaam), '') = '' or coalesce(trim(p_achternaam), '') = '' then
    raise exception 'NAAM_LEEG';
  end if;
  insert into wl_medewerkers (voornaam, achternaam, pin_hash, rol)
  values (trim(p_voornaam), trim(p_achternaam), crypt(p_pin, gen_salt('bf')), 'hoofdbeheerder');
  return wl_login(p_voornaam, p_achternaam, p_pin);
end $$;

create or replace function public.wl_logout(p_token text) returns void
language sql security definer set search_path = public, extensions as $$
  delete from wl_sessies where token = p_token
$$;

create or replace function public.wl_pin_wijzigen(p_token text, p_oud text, p_nieuw text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers;
begin
  -- Geen wl_sessie: dit moet ook werken als de pincode nog gewijzigd moet worden
  select mw.* into m
    from wl_sessies s join wl_medewerkers mw on mw.id = s.medewerker_id
   where s.token = p_token and s.verloopt > now() and mw.actief;
  if not found then
    raise exception 'SESSIE_VERLOPEN';
  end if;
  if m.pin_hash <> crypt(coalesce(p_oud, ''), m.pin_hash) then
    raise exception 'PIN_ONJUIST';
  end if;
  perform wl_check_pin(p_nieuw);
  if p_nieuw = '123456' then
    raise exception 'PIN_STANDAARD';
  end if;
  update wl_medewerkers set pin_hash = crypt(p_nieuw, gen_salt('bf')), pin_wijzigen = false where id = m.id;
end $$;

-- ---------- Gegevens ophalen -----------------------------------------

create or replace function public.wl_data(p_token text, p_datum date) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers;
begin
  m := wl_sessie(p_token);
  return json_build_object(
    'me', wl_me_json(m),
    'vandaag', wl_vandaag(),
    'groepen', wl_groepen_json(),
    'lijsten', wl_lijsten_json(m),
    'medewerkers', coalesce((
      select json_agg(json_build_object('id', mw.id, 'voornaam', mw.voornaam, 'achternaam', mw.achternaam, 'rol', mw.rol,
                                        'geblokkeerd', coalesce(mw.geblokkeerd_tot > now(), false), 'pin_wijzigen', mw.pin_wijzigen,
                                        'groepen', coalesce((select json_agg(mg.groep_id) from wl_medewerker_groepen mg where mg.medewerker_id = mw.id), '[]'))
                      order by mw.voornaam, mw.achternaam)
        from wl_medewerkers mw where mw.actief), '[]'),
    'aftekeningen', coalesce((
      select json_agg(json_build_object('lijst_id', lijst_id, 'taak_id', taak_id, 'periode', periode,
                                        'medewerker_id', a.medewerker_id, 'naam', a.naam, 'tijd', a.tijd, 'opmerking', a.opmerking,
                                        'foto', exists (select 1 from wl_fotos f where f.lijst_id = a.lijst_id and f.taak_id = a.taak_id and f.periode = a.periode)))
        from wl_aftekeningen a
       where a.periode in (p_datum, date_trunc('week', p_datum)::date)), '[]'),
    'lijstopmerkingen', coalesce((
      select json_agg(json_build_object('lijst_id', lijst_id, 'periode', periode, 'tekst', tekst,
                                        'medewerker_id', medewerker_id, 'naam', naam, 'tijd', tijd))
        from wl_lijst_opmerkingen
       where periode in (p_datum, date_trunc('week', p_datum)::date)), '[]')
  );
end $$;

-- ---------- Aftekenen ------------------------------------------------

create or replace function public.wl_aftekenen(p_token text, p_lijst uuid, p_taak text, p_periode date) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers; r public.wl_aftekeningen;
begin
  m := wl_sessie(p_token);
  if p_periode > wl_vandaag() then
    raise exception 'TOEKOMST';
  end if;
  if not exists (select 1 from wl_lijsten l, jsonb_array_elements(l.taken) t
                  where l.id = p_lijst and l.actief and t->>'id' = p_taak) then
    raise exception 'ONBEKENDE_TAAK';
  end if;
  if not wl_mag_lijst(m, p_lijst) then
    raise exception 'GEEN_RECHT';
  end if;
  insert into wl_aftekeningen (lijst_id, taak_id, periode, medewerker_id, naam)
  values (p_lijst, p_taak, p_periode, m.id, m.voornaam || ' ' || m.achternaam)
  on conflict do nothing;
  select * into r from wl_aftekeningen where lijst_id = p_lijst and taak_id = p_taak and periode = p_periode;
  return row_to_json(r);
end $$;

create or replace function public.wl_intrekken(p_token text, p_lijst uuid, p_taak text, p_periode date) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers;
begin
  m := wl_sessie(p_token);
  delete from wl_aftekeningen
   where lijst_id = p_lijst and taak_id = p_taak and periode = p_periode
     and (medewerker_id = m.id or (m.rol <> 'medewerker' and wl_mag_lijst(m, p_lijst)));
  if not found then
    raise exception 'GEEN_RECHT';
  end if;
end $$;

create or replace function public.wl_opmerking(p_token text, p_lijst uuid, p_taak text, p_periode date, p_tekst text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers;
begin
  m := wl_sessie(p_token);
  update wl_aftekeningen set opmerking = nullif(left(trim(p_tekst), 500), '')
   where lijst_id = p_lijst and taak_id = p_taak and periode = p_periode
     and (medewerker_id = m.id or (m.rol <> 'medewerker' and wl_mag_lijst(m, p_lijst)));
  if not found then
    raise exception 'GEEN_RECHT';
  end if;
end $$;

-- ---------- Opmerking per lijst --------------------------------------

create or replace function public.wl_lijst_opmerking(p_token text, p_lijst uuid, p_periode date, p_tekst text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers;
begin
  m := wl_sessie(p_token);
  if p_periode > wl_vandaag() then
    raise exception 'TOEKOMST';
  end if;
  if not wl_mag_lijst(m, p_lijst) then
    raise exception 'GEEN_RECHT';
  end if;
  if coalesce(trim(p_tekst), '') = '' then
    delete from wl_lijst_opmerkingen where lijst_id = p_lijst and periode = p_periode;
  else
    insert into wl_lijst_opmerkingen (lijst_id, periode, tekst, medewerker_id, naam)
    values (p_lijst, p_periode, left(trim(p_tekst), 1000), m.id, m.voornaam || ' ' || m.achternaam)
    on conflict (lijst_id, periode) do update
      set tekst = excluded.tekst, medewerker_id = excluded.medewerker_id, naam = excluded.naam, tijd = now();
  end if;
end $$;

-- ---------- Foto's ---------------------------------------------------

create or replace function public.wl_foto_opslaan(p_token text, p_lijst uuid, p_taak text, p_periode date, p_data text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers;
begin
  m := wl_sessie(p_token);
  if p_data is null or p_data !~ '^data:image/jpeg;base64,[A-Za-z0-9+/=]+$' or length(p_data) > 400000 then
    raise exception 'FOTO_ONGELDIG';
  end if;
  if not exists (select 1 from wl_aftekeningen
                  where lijst_id = p_lijst and taak_id = p_taak and periode = p_periode
                    and (medewerker_id = m.id or (m.rol <> 'medewerker' and wl_mag_lijst(m, p_lijst)))) then
    raise exception 'GEEN_RECHT';
  end if;
  insert into wl_fotos (lijst_id, taak_id, periode, data, naam)
  values (p_lijst, p_taak, p_periode, p_data, m.voornaam || ' ' || m.achternaam)
  on conflict (lijst_id, taak_id, periode) do update set data = excluded.data, naam = excluded.naam, tijd = now();
end $$;

create or replace function public.wl_foto(p_token text, p_lijst uuid, p_taak text, p_periode date) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare v text;
begin
  perform wl_sessie(p_token);
  select data into v from wl_fotos where lijst_id = p_lijst and taak_id = p_taak and periode = p_periode;
  return v;
end $$;

create or replace function public.wl_foto_verwijderen(p_token text, p_lijst uuid, p_taak text, p_periode date) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers;
begin
  m := wl_sessie(p_token);
  if not exists (select 1 from wl_aftekeningen
                  where lijst_id = p_lijst and taak_id = p_taak and periode = p_periode
                    and (medewerker_id = m.id or (m.rol <> 'medewerker' and wl_mag_lijst(m, p_lijst)))) then
    raise exception 'GEEN_RECHT';
  end if;
  delete from wl_fotos where lijst_id = p_lijst and taak_id = p_taak and periode = p_periode;
end $$;

-- ---------- Beheer: lijsten ------------------------------------------

create or replace function public.wl_lijst_opslaan(p_token text, p_id uuid, p_naam text, p_categorie text,
                                                   p_frequentie text, p_medewerker uuid, p_taken jsonb,
                                                   p_groep uuid default null) returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers; v_id uuid;
begin
  m := wl_beheerder(p_token);
  if not wl_mag_groep(m, p_groep) or (p_id is not null and not wl_mag_lijst(m, p_id)) then
    raise exception 'GEEN_RECHT';
  end if;
  if coalesce(trim(p_naam), '') = '' or jsonb_typeof(p_taken) <> 'array' or jsonb_array_length(p_taken) = 0 then
    raise exception 'LIJST_ONVOLLEDIG';
  end if;
  if p_id is null then
    insert into wl_lijsten (naam, categorie, frequentie, medewerker_id, taken, groep_id)
    values (trim(p_naam), coalesce(trim(p_categorie), ''), p_frequentie, p_medewerker, p_taken, p_groep)
    returning id into v_id;
  else
    update wl_lijsten set naam = trim(p_naam), categorie = coalesce(trim(p_categorie), ''), frequentie = p_frequentie,
                          medewerker_id = p_medewerker, taken = p_taken, groep_id = p_groep
     where id = p_id and actief
    returning id into v_id;
    if v_id is null then raise exception 'NIET_GEVONDEN'; end if;
  end if;
  return v_id;
end $$;

create or replace function public.wl_lijst_verwijderen(p_token text, p_id uuid) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform wl_hoofd(p_token);
  update wl_lijsten set actief = false where id = p_id;   -- geschiedenis blijft bewaard
end $$;

-- ---------- Beheer: medewerkers --------------------------------------

create or replace function public.wl_medewerker_opslaan(p_token text, p_id uuid, p_voornaam text, p_achternaam text,
                                                        p_rol text, p_pin text, p_groepen uuid[] default '{}') returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers; v_id uuid;
begin
  m := wl_beheerder(p_token);
  if coalesce(trim(p_voornaam), '') = '' or coalesce(trim(p_achternaam), '') = '' then
    raise exception 'NAAM_LEEG';
  end if;
  if p_rol not in ('hoofdbeheerder', 'beheerder', 'medewerker') then
    raise exception 'ROL_ONGELDIG';
  end if;
  -- Een leidinggevende beheert alleen medewerkers
  if m.rol <> 'hoofdbeheerder' and (p_rol <> 'medewerker'
     or (p_id is not null and not exists (select 1 from wl_medewerkers where id = p_id and rol = 'medewerker'))) then
    raise exception 'GEEN_RECHT';
  end if;
  if p_id is null then
    p_pin := coalesce(nullif(p_pin, ''), '123456');
    perform wl_check_pin(p_pin);
    insert into wl_medewerkers (voornaam, achternaam, pin_hash, rol, pin_wijzigen)
    values (trim(p_voornaam), trim(p_achternaam), crypt(p_pin, gen_salt('bf')), p_rol, true)
    returning id into v_id;
  else
    if p_id = m.id and p_rol <> m.rol then
      raise exception 'EIGEN_ROL';
    end if;
    if coalesce(p_pin, '') <> '' and p_id = m.id then
      raise exception 'GEEN_RECHT';   -- eigen pincode alleen via wl_pin_wijzigen
    end if;
    if coalesce(p_pin, '') <> '' then
      perform wl_check_pin(p_pin);
      update wl_medewerkers set pin_hash = crypt(p_pin, gen_salt('bf')), fouten = 0, geblokkeerd_tot = null, pin_wijzigen = true
       where id = p_id and actief;
    end if;
    update wl_medewerkers set voornaam = trim(p_voornaam), achternaam = trim(p_achternaam), rol = p_rol
     where id = p_id and actief
    returning id into v_id;
    if v_id is null then raise exception 'NIET_GEVONDEN'; end if;
  end if;
  -- Alleen groepen waar de beheerder zelf over gaat worden aangepast
  delete from wl_medewerker_groepen mg where mg.medewerker_id = v_id and wl_mag_groep(m, mg.groep_id);
  insert into wl_medewerker_groepen (medewerker_id, groep_id)
  select v_id, g.id from wl_groepen g where g.id = any (coalesce(p_groepen, '{}')) and wl_mag_groep(m, g.id)
  on conflict do nothing;
  return v_id;
exception when unique_violation then
  raise exception 'NAAM_BESTAAT';
end $$;

create or replace function public.wl_medewerker_verwijderen(p_token text, p_id uuid) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers;
begin
  m := wl_beheerder(p_token);
  if p_id = m.id then
    raise exception 'EIGEN_ACCOUNT';
  end if;
  if m.rol <> 'hoofdbeheerder' and not exists (select 1 from wl_medewerkers where id = p_id and rol = 'medewerker') then
    raise exception 'GEEN_RECHT';
  end if;
  update wl_medewerkers set actief = false where id = p_id;   -- eerdere aftekeningen blijven bewaard
  update wl_lijsten set medewerker_id = null where medewerker_id = p_id;
  delete from wl_sessies where medewerker_id = p_id;
end $$;

-- ---------- Beheer: groepen ------------------------------------------

create or replace function public.wl_groep_opslaan(p_token text, p_id uuid, p_naam text, p_alles boolean, p_volgorde int default 0) returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid;
begin
  perform wl_hoofd(p_token);
  if coalesce(trim(p_naam), '') = '' then
    raise exception 'NAAM_LEEG';
  end if;
  if p_id is null then
    insert into wl_groepen (naam, alles, volgorde) values (trim(p_naam), coalesce(p_alles, false), coalesce(p_volgorde, 0))
    returning id into v_id;
  else
    update wl_groepen set naam = trim(p_naam), alles = coalesce(p_alles, false), volgorde = coalesce(p_volgorde, volgorde)
     where id = p_id returning id into v_id;
    if v_id is null then raise exception 'NIET_GEVONDEN'; end if;
  end if;
  return v_id;
exception when unique_violation then
  raise exception 'GROEP_BESTAAT';
end $$;

create or replace function public.wl_groep_verwijderen(p_token text, p_id uuid) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform wl_hoofd(p_token);
  delete from wl_groepen where id = p_id;   -- lijsten van deze groep worden 'zonder groep'
end $$;

-- ---------- Controle (beheerders, per week) ---------------------------

create or replace function public.wl_controle_data(p_token text, p_week date) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers; w date := date_trunc('week', p_week)::date;
begin
  m := wl_beheerder(p_token);
  return json_build_object(
    'week', w,
    'vandaag', wl_vandaag(),
    'groepen', wl_groepen_json(),
    'lijsten', wl_lijsten_json(m),
    'aftekeningen', coalesce((
      select json_agg(json_build_object('lijst_id', a.lijst_id, 'taak_id', a.taak_id, 'periode', a.periode,
                                        'naam', a.naam, 'tijd', a.tijd, 'opmerking', a.opmerking,
                                        'foto', exists (select 1 from wl_fotos f where f.lijst_id = a.lijst_id and f.taak_id = a.taak_id and f.periode = a.periode)))
        from wl_aftekeningen a where a.periode between w and w + 6 and wl_mag_lijst(m, a.lijst_id)), '[]'),
    'lijstopmerkingen', coalesce((
      select json_agg(json_build_object('lijst_id', lijst_id, 'periode', periode, 'tekst', tekst, 'naam', naam, 'tijd', tijd))
        from wl_lijst_opmerkingen where periode between w and w + 6 and wl_mag_lijst(m, lijst_id)), '[]'),
    'controles', coalesce((
      select json_agg(json_build_object('lijst_id', lijst_id, 'week', week, 'status', status, 'opmerking', opmerking,
                                        'naam', naam, 'tijd', tijd))
        from wl_controles where week = w and wl_mag_lijst(m, lijst_id)), '[]')
  );
end $$;

create or replace function public.wl_controle_opslaan(p_token text, p_lijst uuid, p_week date, p_status text, p_opmerking text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers; w date := date_trunc('week', p_week)::date;
begin
  m := wl_beheerder(p_token);
  if w > wl_vandaag() then
    raise exception 'TOEKOMST';
  end if;
  if not wl_mag_lijst(m, p_lijst) then
    raise exception 'GEEN_RECHT';
  end if;
  if coalesce(p_status, '') = '' then
    delete from wl_controles where lijst_id = p_lijst and week = w;
    return;
  end if;
  if p_status not in ('akkoord', 'niet_akkoord') then
    raise exception 'STATUS_ONGELDIG';
  end if;
  insert into wl_controles (lijst_id, week, status, opmerking, medewerker_id, naam)
  values (p_lijst, w, p_status, nullif(left(trim(p_opmerking), 1000), ''), m.id, m.voornaam || ' ' || m.achternaam)
  on conflict (lijst_id, week) do update
    set status = excluded.status, opmerking = excluded.opmerking, medewerker_id = excluded.medewerker_id,
        naam = excluded.naam, tijd = now();
end $$;

-- ---------- Export ---------------------------------------------------

create or replace function public.wl_export(p_token text, p_van date, p_tot date) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare m public.wl_medewerkers;
begin
  m := wl_beheerder(p_token);
  if p_tot < p_van or p_tot - p_van > 400 then
    raise exception 'PERIODE_ONGELDIG';
  end if;
  return json_build_object(
    'groepen', wl_groepen_json(),
    'lijsten', wl_lijsten_json(m),
    'controles', coalesce((
      select json_agg(json_build_object('lijst_id', lijst_id, 'week', week, 'status', status, 'opmerking', opmerking, 'naam', naam, 'tijd', tijd))
        from wl_controles where week between date_trunc('week', p_van)::date and p_tot and wl_mag_lijst(m, lijst_id)), '[]'),
    'aftekeningen', coalesce((
      select json_agg(json_build_object('lijst_id', a.lijst_id, 'taak_id', a.taak_id, 'periode', a.periode,
                                        'naam', a.naam, 'tijd', a.tijd, 'opmerking', a.opmerking,
                                        'foto', exists (select 1 from wl_fotos f where f.lijst_id = a.lijst_id and f.taak_id = a.taak_id and f.periode = a.periode)))
        from wl_aftekeningen a
       where a.periode between date_trunc('week', p_van)::date and p_tot and wl_mag_lijst(m, a.lijst_id)), '[]'),
    'lijstopmerkingen', coalesce((
      select json_agg(json_build_object('lijst_id', lijst_id, 'periode', periode, 'tekst', tekst, 'naam', naam, 'tijd', tijd))
        from wl_lijst_opmerkingen
       where periode between date_trunc('week', p_van)::date and p_tot and wl_mag_lijst(m, lijst_id)), '[]')
  );
end $$;

-- ---------- Rechten --------------------------------------------------

revoke all on function public.wl_vandaag(), public.wl_check_pin(text), public.wl_me_json(public.wl_medewerkers),
                       public.wl_sessie(text), public.wl_beheerder(text), public.wl_hoofd(text),
                       public.wl_mag_groep(public.wl_medewerkers, uuid),
                       public.wl_mag_lijst(public.wl_medewerkers, uuid), public.wl_groepen_json(),
                       public.wl_lijsten_json(public.wl_medewerkers)
  from public, anon, authenticated;

revoke all on function
  public.wl_status(), public.wl_login(text, text, text), public.wl_eerste_beheerder(text, text, text),
  public.wl_logout(text), public.wl_pin_wijzigen(text, text, text), public.wl_data(text, date),
  public.wl_aftekenen(text, uuid, text, date), public.wl_intrekken(text, uuid, text, date),
  public.wl_opmerking(text, uuid, text, date, text),
  public.wl_lijst_opslaan(text, uuid, text, text, text, uuid, jsonb, uuid), public.wl_lijst_verwijderen(text, uuid),
  public.wl_medewerker_opslaan(text, uuid, text, text, text, text, uuid[]), public.wl_medewerker_verwijderen(text, uuid),
  public.wl_groep_opslaan(text, uuid, text, boolean, int), public.wl_groep_verwijderen(text, uuid),
  public.wl_controle_data(text, date), public.wl_controle_opslaan(text, uuid, date, text, text),
  public.wl_lijst_opmerking(text, uuid, date, text), public.wl_foto_opslaan(text, uuid, text, date, text),
  public.wl_foto(text, uuid, text, date), public.wl_foto_verwijderen(text, uuid, text, date),
  public.wl_export(text, date, date)
  from public;

grant execute on function
  public.wl_status(), public.wl_login(text, text, text), public.wl_eerste_beheerder(text, text, text),
  public.wl_logout(text), public.wl_pin_wijzigen(text, text, text), public.wl_data(text, date),
  public.wl_aftekenen(text, uuid, text, date), public.wl_intrekken(text, uuid, text, date),
  public.wl_opmerking(text, uuid, text, date, text),
  public.wl_lijst_opslaan(text, uuid, text, text, text, uuid, jsonb, uuid), public.wl_lijst_verwijderen(text, uuid),
  public.wl_medewerker_opslaan(text, uuid, text, text, text, text, uuid[]), public.wl_medewerker_verwijderen(text, uuid),
  public.wl_groep_opslaan(text, uuid, text, boolean, int), public.wl_groep_verwijderen(text, uuid),
  public.wl_controle_data(text, date), public.wl_controle_opslaan(text, uuid, date, text, text),
  public.wl_lijst_opmerking(text, uuid, date, text), public.wl_foto_opslaan(text, uuid, text, date, text),
  public.wl_foto(text, uuid, text, date), public.wl_foto_verwijderen(text, uuid, text, date),
  public.wl_export(text, date, date)
  to anon, authenticated;

notify pgrst, 'reload schema';
