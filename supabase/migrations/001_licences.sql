-- ALOA PDF : licences, postes, versions, journal.
-- Tout vit dans le schéma aloa, que l'API publique n'expose pas : seuls la fonction « licence »
-- (rôle postgres via SUPABASE_DB_URL) et la console (connecteur Supabase) y touchent.

create extension if not exists pgcrypto with schema extensions;
create schema if not exists aloa;
revoke all on schema aloa from public, anon, authenticated;

create table aloa.clients (
  id uuid primary key default gen_random_uuid(),
  nom text not null check (length(trim(nom)) between 1 and 200),
  contact text, email text, telephone text, notes text,
  cree_le timestamptz not null default now()
);

-- Clé lisible au téléphone : ALOA-XXXX-XXXX-XXXX-XXXX, sans 0/O, 1/I/L.
create or replace function aloa.nouvelle_cle() returns text language plpgsql volatile as $$
declare a constant text := '23456789ABCDEFGHJKMNPQRSTUVWXYZ'; b bytea := extensions.gen_random_bytes(16); s text := 'ALOA';
begin
  for i in 0..15 loop
    if i % 4 = 0 then s := s || '-'; end if;
    s := s || substr(a, 1 + get_byte(b, i) % 31, 1);
  end loop;
  return s;
end $$;

create table aloa.licences (
  id uuid primary key default gen_random_uuid(),
  cle text not null unique default aloa.nouvelle_cle(),
  client_id uuid not null references aloa.clients on delete restrict,
  postes int not null default 1 check (postes between 1 and 500),
  statut text not null default 'active' check (statut in ('active', 'suspendue', 'revoquee')),
  -- Dernier jour d'utilisation (inclus, heure de Paris).
  expire_le date not null default (current_date + interval '1 month')::date,
  prix_mensuel numeric(8, 2) not null default 5,
  note text,
  cree_le timestamptz not null default now()
);
create index on aloa.licences (client_id);

create table aloa.postes (
  id uuid primary key default gen_random_uuid(),
  licence_id uuid not null references aloa.licences on delete cascade,
  empreinte text not null,
  nom text, systeme text, version text, ip text,
  active_le timestamptz not null default now(),
  vu_le timestamptz not null default now(),
  libere_le timestamptz,
  unique (licence_id, empreinte)
);

create table aloa.versions (
  version text primary key check (version ~ '^\d+(\.\d+){1,3}$'),
  fichier text not null,
  sha256 text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  taille bigint,
  base_pdfcraft text,
  notes text,
  publiee boolean not null default false,
  creee_le timestamptz not null default now(),
  publiee_le timestamptz
);

create table aloa.journal (
  id bigserial primary key,
  licence_id uuid references aloa.licences on delete set null,
  poste text, evenement text not null, detail text, version text, ip text,
  le timestamptz not null default now()
);
create index on aloa.journal (le desc);
create index on aloa.journal (licence_id, le desc);

alter table aloa.clients enable row level security;
alter table aloa.licences enable row level security;
alter table aloa.postes enable row level security;
alter table aloa.versions enable row level security;
alter table aloa.journal enable row level security;

create or replace function aloa.num(v text) returns int[] language sql immutable as $$
  select case when v ~ '^\d+(\.\d+){0,3}$' then string_to_array(v, '.')::int[] else '{0}'::int[] end
$$;

-- Graine Ed25519 des jetons : créée dans le coffre de Supabase, jamais lue par personne d'autre
-- que la fonction « licence ».
do $$ begin
  if not exists (select 1 from vault.secrets where name = 'aloa_licence_graine') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'base64'), 'aloa_licence_graine',
      'Graine Ed25519 des jetons ALOA PDF');
  end if;
end $$;

create or replace function aloa.graine() returns text language sql security definer
set search_path = '' as $$
  select decrypted_secret from vault.decrypted_secrets where name = 'aloa_licence_graine'
$$;
revoke all on function aloa.graine() from public, anon, authenticated;

-- Le coeur : activer un poste, ou contrôler une licence déjà activée.
create or replace function aloa.controle(p_action text, p_cle text, p_empreinte text, p_nom text,
  p_systeme text, p_version text, p_ip text) returns jsonb
language plpgsql security definer set search_path = aloa, pg_temp as $$
declare
  l licences; c clients; po postes; v versions; n int; fin timestamptz; ev text;
  refus jsonb;
begin
  p_cle := upper(regexp_replace(coalesce(p_cle, ''), '\s', '', 'g'));
  if p_action not in ('activer', 'controler') or coalesce(p_empreinte, '') !~ '^[0-9a-f]{16,64}$' then
    return jsonb_build_object('ok', false, 'code', 'requete', 'message', 'Requête invalide.');
  end if;
  select * into l from licences where cle = p_cle for update;
  if not found then
    insert into journal (poste, evenement, detail, version, ip) values (p_nom, 'refus', 'clé inconnue ' || left(p_cle, 40), p_version, p_ip);
    return jsonb_build_object('ok', false, 'code', 'cle_inconnue',
      'message', 'Cette clé de licence n''existe pas. Vérifiez-la ou contactez ALOA INFORMATIQUE.');
  end if;
  select * into c from clients where id = l.client_id;
  fin := ((l.expire_le + 1)::timestamp at time zone 'Europe/Paris');
  refus := case
    when l.statut = 'revoquee' then jsonb_build_object('ok', false, 'code', 'revoquee',
      'message', 'Cette licence a été résiliée. Contactez ALOA INFORMATIQUE.')
    when l.statut = 'suspendue' then jsonb_build_object('ok', false, 'code', 'suspendue',
      'message', 'Cette licence est suspendue. Contactez ALOA INFORMATIQUE.')
    when fin <= now() then jsonb_build_object('ok', false, 'code', 'expiree',
      'message', 'Votre licence a expiré le ' || to_char(l.expire_le, 'DD/MM/YYYY') || '. Contactez ALOA INFORMATIQUE pour la renouveler.')
  end;
  if refus is not null then
    insert into journal (licence_id, poste, evenement, detail, version, ip) values (l.id, p_nom, 'refus', refus->>'code', p_version, p_ip);
    return refus;
  end if;

  select * into po from postes where licence_id = l.id and empreinte = p_empreinte;
  if found and po.libere_le is null then
    update postes set vu_le = now(), nom = coalesce(p_nom, nom), systeme = coalesce(p_systeme, systeme),
      version = coalesce(p_version, version), ip = p_ip where id = po.id;
    ev := case when p_action = 'activer' then 'reactivation' else 'controle' end;
  elsif p_action = 'controler' then
    insert into journal (licence_id, poste, evenement, detail, version, ip) values (l.id, p_nom, 'refus', 'poste libéré', p_version, p_ip);
    return jsonb_build_object('ok', false, 'code', 'poste_libere',
      'message', 'Ce poste n''est plus rattaché à la licence. Saisissez à nouveau la clé pour le réactiver.');
  else
    select count(*) into n from postes where licence_id = l.id and libere_le is null;
    if n >= l.postes then
      insert into journal (licence_id, poste, evenement, detail, version, ip) values (l.id, p_nom, 'refus', 'postes pleins', p_version, p_ip);
      return jsonb_build_object('ok', false, 'code', 'postes_pleins',
        'message', 'Cette licence est déjà utilisée sur ' || l.postes || ' poste(s). Contactez ALOA INFORMATIQUE pour libérer un poste ou en ajouter.');
    end if;
    insert into postes (licence_id, empreinte, nom, systeme, version, ip) values (l.id, p_empreinte, p_nom, p_systeme, p_version, p_ip)
      on conflict (licence_id, empreinte) do update set libere_le = null, active_le = now(), vu_le = now(),
        nom = excluded.nom, systeme = excluded.systeme, version = excluded.version, ip = excluded.ip;
    ev := 'activation';
  end if;
  -- Un contrôle par jour suffit dans le journal ; le poste garde sa dernière date de passage.
  if ev <> 'controle' or not exists (select 1 from journal where licence_id = l.id and poste is not distinct from p_nom
      and evenement = 'controle' and le > now() - interval '20 hours') then
    insert into journal (licence_id, poste, evenement, version, ip) values (l.id, p_nom, ev, p_version, p_ip);
  end if;

  select * into v from versions where publiee order by num(version) desc limit 1;
  return jsonb_build_object('ok', true,
    'jeton', jsonb_build_object('cle', l.cle, 'poste', p_empreinte, 'client', c.nom, 'expire', l.expire_le,
      'valide_jusqua', floor(extract(epoch from least(now() + interval '7 days', fin)))::bigint,
      'emis', floor(extract(epoch from now()))::bigint),
    'maj', case when v.version is not null and num(v.version) > num(p_version) then
      jsonb_build_object('version', v.version, 'fichier', v.fichier, 'sha256', v.sha256, 'taille', v.taille, 'notes', v.notes) end);
end $$;
revoke all on function aloa.controle(text, text, text, text, text, text, text) from public, anon, authenticated;

-- Console : une seule porte, un objet JSON par action (le connecteur n'envoie que du SQL).
create or replace function aloa.console(p jsonb) returns jsonb
language plpgsql security definer set search_path = aloa, pg_temp as $$
declare a text := p->>'action'; r jsonb; v_id uuid;
begin
  case a
  when 'etat' then
    select jsonb_build_object(
      'clients', coalesce((select jsonb_agg(to_jsonb(c) order by c.nom) from clients c), '[]'),
      'licences', coalesce((select jsonb_agg(to_jsonb(l) || jsonb_build_object(
          'postes_actifs', (select count(*) from postes po where po.licence_id = l.id and po.libere_le is null),
          'vu_le', (select max(vu_le) from postes po where po.licence_id = l.id and po.libere_le is null))
        order by l.cree_le desc) from licences l), '[]'),
      'postes', coalesce((select jsonb_agg(to_jsonb(po) order by po.vu_le desc) from postes po), '[]'),
      'versions', coalesce((select jsonb_agg(to_jsonb(v) order by num(v.version) desc) from versions v), '[]'),
      'journal', coalesce((select jsonb_agg(to_jsonb(j) order by j.le desc) from
        (select * from journal order by le desc limit 300) j), '[]'),
      'aujourdhui', (now() at time zone 'Europe/Paris')::date) into r;
    return r;
  when 'client' then
    if p ? 'id' then
      update clients set nom = p->>'nom', contact = p->>'contact', email = p->>'email', telephone = p->>'telephone', notes = p->>'notes'
        where clients.id = (p->>'id')::uuid returning clients.id into v_id;
    else
      insert into clients (nom, contact, email, telephone, notes)
        values (p->>'nom', p->>'contact', p->>'email', p->>'telephone', p->>'notes') returning clients.id into v_id;
    end if;
    return jsonb_build_object('ok', true, 'id', v_id);
  when 'licence' then
    insert into licences (client_id, postes, expire_le, prix_mensuel, note)
      values ((p->>'client_id')::uuid, coalesce((p->>'postes')::int, 1),
        coalesce((p->>'expire_le')::date, (current_date + make_interval(months => coalesce((p->>'mois')::int, 1)))::date),
        coalesce((p->>'prix_mensuel')::numeric, 5), p->>'note')
      returning to_jsonb(licences.*) into r;
    insert into journal (licence_id, evenement, detail) values ((r->>'id')::uuid, 'creation', 'console');
    return jsonb_build_object('ok', true, 'licence', r);
  when 'prolonger' then
    update licences set expire_le = (greatest(expire_le, (now() at time zone 'Europe/Paris')::date)
        + make_interval(months => coalesce((p->>'mois')::int, 1)))::date
      where licences.id = (p->>'id')::uuid returning to_jsonb(licences.*) into r;
    insert into journal (licence_id, evenement, detail) values ((p->>'id')::uuid, 'prolongation', 'jusqu''au ' || (r->>'expire_le'));
    return jsonb_build_object('ok', true, 'licence', r);
  when 'modifier_licence' then
    update licences set postes = coalesce((p->>'postes')::int, postes), expire_le = coalesce((p->>'expire_le')::date, expire_le),
        prix_mensuel = coalesce((p->>'prix_mensuel')::numeric, prix_mensuel), note = coalesce(p->>'note', note),
        statut = coalesce(p->>'statut', statut)
      where licences.id = (p->>'id')::uuid returning to_jsonb(licences.*) into r;
    insert into journal (licence_id, evenement, detail) values ((p->>'id')::uuid, 'modification', p::text);
    return jsonb_build_object('ok', true, 'licence', r);
  when 'liberer' then
    update postes set libere_le = now() where postes.id = (p->>'id')::uuid and libere_le is null returning licence_id into v_id;
    insert into journal (licence_id, evenement, detail) values (v_id, 'liberation', p->>'id');
    return jsonb_build_object('ok', true);
  when 'publier' then
    update versions set publiee = (p->>'publiee')::boolean, publiee_le = case when (p->>'publiee')::boolean then now() end
      where version = p->>'version';
    return jsonb_build_object('ok', true);
  else
    raise exception 'action inconnue : %', a;
  end case;
end $$;
revoke all on function aloa.console(jsonb) from public, anon, authenticated;

-- Publication par la compilation automatique (GitHub Actions, clé secrète de service).
create or replace function public.aloa_nouvelle_version(p_version text, p_fichier text, p_sha256 text, p_taille bigint,
  p_base text, p_notes text) returns void language sql security definer set search_path = aloa, pg_temp as $$
  insert into versions (version, fichier, sha256, taille, base_pdfcraft, notes) values (p_version, p_fichier, p_sha256, p_taille, p_base, p_notes)
  on conflict (version) do update set fichier = excluded.fichier, sha256 = excluded.sha256, taille = excluded.taille,
    base_pdfcraft = excluded.base_pdfcraft, notes = excluded.notes, publiee = false, publiee_le = null;
$$;
revoke all on function public.aloa_nouvelle_version(text, text, text, bigint, text, text) from public, anon, authenticated;
grant execute on function public.aloa_nouvelle_version(text, text, text, bigint, text, text) to service_role;

-- Installeurs : privés, téléchargés par lien temporaire remis aux seules licences valides.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('versions', 'versions', false, 314572800, null)
on conflict (id) do nothing;
