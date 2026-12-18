-- =====================================================================
--  Base de données du programme apporteur d'affaires
--  À coller dans Supabase > SQL Editor > New query, puis "Run".
-- =====================================================================

-- 1. Tables -------------------------------------------------------------
create table if not exists public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  email       text,
  nom         text,
  tel         text,
  statut      text,
  pays        text check (pays in ('FR','CH','ES')),
  role        text not null default 'apporteur' check (role in ('apporteur','admin')),
  created_at  timestamptz not null default now()
);

create table if not exists public.leads (
  id             uuid primary key default gen_random_uuid(),
  apporteur_id   uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  created_at     timestamptz not null default now(),
  vendeur_nom    text not null,
  vendeur_tel    text not null,
  vendeur_email  text,
  pays           text not null default 'FR' check (pays in ('FR','CH','ES')),
  ville          text not null,
  type_bien      text,
  prix_estime    numeric,
  infos          text,
  accord_vendeur boolean not null default false
);

-- Suivi de la vente : rempli uniquement par le conseiller (admin),
-- lisible par l'apporteur concerné.
create table if not exists public.suivi (
  lead_id      uuid primary key references public.leads(id) on delete cascade,
  etape        text not null default 'recue',
  scenario     text not null default 'A' check (scenario in ('A','B')),
  annonce_url  text,
  prix_affiche numeric,
  prix_vente   numeric,
  taux_ttc     numeric,
  tva          numeric,
  split        numeric default 70,
  partage      numeric default 50,
  taux_apport  numeric default 10,
  note         text,
  historique   jsonb not null default '[]'::jsonb,
  updated_at   timestamptz not null default now()
);

create table if not exists public.reglages (
  id           int primary key default 1 check (id = 1),
  nom          text,
  tel          text,
  email        text,
  mentions     text,
  split_defaut numeric default 70,
  titre        text,
  zone         text,
  whatsapp     text,
  instagram    text,
  linkedin     text
);
-- (si la table existait déjà avant cette version)
alter table public.reglages add column if not exists titre text;
alter table public.reglages add column if not exists zone text;
alter table public.reglages add column if not exists whatsapp text;
alter table public.reglages add column if not exists instagram text;
alter table public.reglages add column if not exists linkedin text;
insert into public.reglages (id, nom, tel, email, whatsapp, instagram, linkedin, titre, zone)
values (1, 'Axel Binder Dubois', '+33 6 10 50 12 85', 'axel.immopro@gmail.com', '+33 7 53 00 37 25',
        'https://www.instagram.com/axel.realty41', 'https://www.linkedin.com/in/axel-binder-dubois-04573536a',
        'Études supérieures en immobilier · Marchand de biens · Transaction', 'Drôme, France · Suisse · Espagne')
on conflict do nothing;

-- 2. Fonctions ----------------------------------------------------------
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin');
$$;

-- Crée automatiquement le profil à l'inscription
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, email, nom, tel, statut, pays)
  values (new.id, new.email,
          new.raw_user_meta_data->>'nom', new.raw_user_meta_data->>'tel',
          new.raw_user_meta_data->>'statut', nullif(new.raw_user_meta_data->>'pays',''));
  -- secteur : colonne ajoutée en section 7
  begin
    update public.profiles set secteur = nullif(new.raw_user_meta_data->>'secteur','') where id = new.id;
  exception when undefined_column then null;
  end;
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- 3. Sécurité (Row Level Security) -------------------------------------
alter table public.profiles enable row level security;
alter table public.leads    enable row level security;
alter table public.suivi    enable row level security;
alter table public.reglages enable row level security;

-- Profils : chacun voit le sien, le conseiller voit tout.
create policy "profils_lecture" on public.profiles for select
  using (id = auth.uid() or public.is_admin());
create policy "profils_maj" on public.profiles for update
  using (id = auth.uid()) with check (id = auth.uid());
-- Un apporteur ne peut PAS modifier son rôle ni son e-mail :
revoke update on public.profiles from authenticated, anon;
grant update (nom, tel, statut, pays) on public.profiles to authenticated;

-- Recommandations : l'apporteur crée et voit les siennes ; le conseiller voit tout.
create policy "leads_lecture" on public.leads for select
  using (apporteur_id = auth.uid() or public.is_admin());
create policy "leads_ajout" on public.leads for insert
  with check (apporteur_id = auth.uid());
create policy "leads_maj_admin" on public.leads for update
  using (public.is_admin());
create policy "leads_suppr_admin" on public.leads for delete
  using (public.is_admin());

-- Suivi : seul le conseiller écrit ; l'apporteur lit le suivi de ses recommandations.
create policy "suivi_lecture" on public.suivi for select
  using (public.is_admin() or exists (
    select 1 from public.leads l where l.id = lead_id and l.apporteur_id = auth.uid()));
create policy "suivi_ajout_admin" on public.suivi for insert with check (public.is_admin());
create policy "suivi_maj_admin"   on public.suivi for update using (public.is_admin());
create policy "suivi_suppr_admin" on public.suivi for delete using (public.is_admin());

-- Réglages (nom, contact, mentions) : lisibles par tous, modifiables par le conseiller.
create policy "reglages_lecture" on public.reglages for select using (true);
create policy "reglages_ajout"   on public.reglages for insert with check (public.is_admin());
create policy "reglages_maj"     on public.reglages for update using (public.is_admin());

-- 4. VOTRE ACCÈS CONSEILLER --------------------------------------------
-- Après avoir créé votre propre compte sur le site (onglet "Devenir apporteur"),
-- exécutez cette ligne avec VOTRE e-mail pour obtenir l'accès au CRM :
--
--   update public.profiles set role = 'admin' where email = 'votre.email@exemple.com';

-- 5. Droits d'accès de l'API (nécessaires sur les projets Supabase récents)
grant usage on schema public to anon, authenticated;
grant select on public.reglages to anon, authenticated;
grant insert, update on public.reglages to authenticated;
grant select on public.profiles to authenticated;
grant select, insert, update, delete on public.leads to authenticated;
grant select, insert, update, delete on public.suivi to authenticated;

-- =========================================================
-- 6. Contacts laissés depuis la carte de visite digitale
-- =========================================================
create table if not exists public.contacts (
  id          uuid primary key default gen_random_uuid(),
  created_at  timestamptz not null default now(),
  nom         text not null check (length(nom) between 1 and 200),
  societe     text, poste text, tel text, email text, site text, adresse text, message text,
  recto       text check (length(recto) < 450000),
  verso       text check (length(verso) < 450000),
  photo       text check (length(photo) < 120000),
  lu          boolean not null default false
);
alter table public.contacts enable row level security;
create policy "contacts_envoi"         on public.contacts for insert with check (true);
create policy "contacts_lecture_admin" on public.contacts for select using (public.is_admin());
create policy "contacts_maj_admin"     on public.contacts for update using (public.is_admin());
create policy "contacts_suppr_admin"   on public.contacts for delete using (public.is_admin());
grant insert on public.contacts to anon, authenticated;
grant select, update, delete on public.contacts to authenticated;

-- 7. Apporteurs : photo, secteur, archives -----------------------------
alter table public.profiles add column if not exists photo   text check (length(photo) < 120000);
alter table public.profiles add column if not exists secteur text check (length(secteur) < 200);
alter table public.profiles add column if not exists archive boolean not null default false;
grant update (nom, tel, statut, pays, photo, secteur) on public.profiles to authenticated;
alter table public.contacts add column if not exists photo text check (length(photo) < 120000);

-- Archiver / restaurer un apporteur (conseiller uniquement)
create or replace function public.admin_archive(p uuid, v boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Réservé au conseiller'; end if;
  update public.profiles set archive = v where id = p and role = 'apporteur';
end $$;

-- Supprimer définitivement un apporteur : compte, profil et recommandations
create or replace function public.admin_delete(p uuid) returns void
language plpgsql security definer set search_path = public, auth as $$
begin
  if not public.is_admin() then raise exception 'Réservé au conseiller'; end if;
  if not exists (select 1 from public.profiles where id = p and role = 'apporteur') then
    raise exception 'Apporteur introuvable';
  end if;
  delete from auth.users where id = p;
end $$;

revoke execute on function public.admin_archive(uuid, boolean) from public, anon;
revoke execute on function public.admin_delete(uuid) from public, anon;
grant execute on function public.admin_archive(uuid, boolean) to authenticated;
grant execute on function public.admin_delete(uuid) to authenticated;
notify pgrst, 'reload schema';

-- 8. Le réseau des apporteurs (vue partagée, données minimales) -------
-- Chaque apporteur connecté voit les autres : prénom + initiale, photo,
-- pays et mois d'arrivée. Ni e-mail, ni téléphone, ni recommandations.
create or replace function public.reseau()
returns table (prenom text, photo text, pays text, depuis timestamptz, moi boolean)
language sql stable security definer set search_path = public as $$
  select split_part(trim(coalesce(p.nom,'')), ' ', 1)
         || case when split_part(trim(coalesce(p.nom,'')), ' ', 2) <> ''
                 then ' ' || left(split_part(trim(p.nom), ' ', 2), 1) || '.' else '' end,
         p.photo, p.pays, date_trunc('month', p.created_at), p.id = auth.uid()
  from public.profiles p
  where p.role = 'apporteur' and not coalesce(p.archive, false)
    and auth.uid() is not null
  order by p.created_at;
$$;
revoke execute on function public.reseau() from public, anon;
grant execute on function public.reseau() to authenticated;
notify pgrst, 'reload schema';

-- 9. Réseau visible depuis l'accueil (visiteurs non connectés) ---------
-- Prénom seul, pays et mois d'arrivée. Pas de photo, pas de nom de famille.
create or replace function public.reseau_public()
returns table (prenom text, pays text, depuis timestamptz)
language sql stable security definer set search_path = public as $$
  select split_part(trim(coalesce(p.nom,'')), ' ', 1), p.pays, date_trunc('month', p.created_at)
  from public.profiles p
  where p.role = 'apporteur' and not coalesce(p.archive, false)
  order by p.created_at;
$$;
revoke execute on function public.reseau_public() from public;
grant execute on function public.reseau_public() to anon, authenticated;
notify pgrst, 'reload schema';

-- 10. Messagerie privée conseiller ↔ apporteur + documents ------------
create table if not exists public.messages (
  id            uuid primary key default gen_random_uuid(),
  apporteur_id  uuid not null references public.profiles(id) on delete cascade,
  de_admin      boolean not null default false,
  texte         text check (length(texte) < 4000),
  fichier       text,
  nom_fichier   text,
  type_fichier  text,
  taille        int,
  lu            boolean not null default false,
  created_at    timestamptz not null default now()
);
create index if not exists messages_apporteur on public.messages (apporteur_id, created_at);
alter table public.messages enable row level security;
drop policy if exists "msg_lecture" on public.messages;
drop policy if exists "msg_envoi"   on public.messages;
-- Chaque apporteur ne voit QUE sa conversation ; le conseiller voit tout.
create policy "msg_lecture" on public.messages for select
  using (apporteur_id = auth.uid() or public.is_admin());
create policy "msg_envoi" on public.messages for insert
  with check ((apporteur_id = auth.uid() and not de_admin) or (public.is_admin() and de_admin));
grant select, insert on public.messages to authenticated;

create or replace function public.messages_lus(p uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if public.is_admin() then
    update public.messages set lu = true where apporteur_id = p and not de_admin and not lu;
  elsif p = auth.uid() then
    update public.messages set lu = true where apporteur_id = p and de_admin and not lu;
  end if;
end $$;
revoke execute on function public.messages_lus(uuid) from public, anon;
grant execute on function public.messages_lus(uuid) to authenticated;

-- Temps réel (nouveaux messages instantanés)
do $$ begin
  alter publication supabase_realtime add table public.messages;
exception when others then null; end $$;

-- Stockage privé des documents (DPE, diagnostics, photos…) : 20 Mo max
insert into storage.buckets (id, name, public, file_size_limit)
values ('documents', 'documents', false, 20971520)
on conflict (id) do nothing;
drop policy if exists "docs_lecture" on storage.objects;
drop policy if exists "docs_envoi"   on storage.objects;
create policy "docs_lecture" on storage.objects for select to authenticated
  using (bucket_id = 'documents' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));
create policy "docs_envoi" on storage.objects for insert to authenticated
  with check (bucket_id = 'documents' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));
notify pgrst, 'reload schema';

-- 11. Relance trimestrielle automatique (1er janv., avril, juillet, oct.) --
create extension if not exists pg_cron;
create or replace function public.relance_trimestrielle() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  insert into public.messages (apporteur_id, de_admin, texte)
  select p.id, true,
    'Bonjour ' || split_part(trim(coalesce(p.nom,'')), ' ', 1) || ' ! Petit point trimestriel 😊' || chr(10) ||
    'Avez-vous dans votre entourage quelqu''un qui souhaite vendre un bien immobilier ?' || chr(10) ||
    'Une recommandation = 10 % de mes honoraires nets à la vente.' || chr(10) ||
    'Répondez-moi ici ou ajoutez-la directement dans votre espace. Merci !' || chr(10) || 'Axel'
  from public.profiles p
  where p.role = 'apporteur' and not coalesce(p.archive, false);
  get diagnostics n = row_count;
  return n;
end $$;
revoke execute on function public.relance_trimestrielle() from public, anon, authenticated;

-- Bouton « Envoyer la relance maintenant » (conseiller uniquement)
create or replace function public.relance_maintenant() returns int
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Réservé au conseiller'; end if;
  return public.relance_trimestrielle();
end $$;
revoke execute on function public.relance_maintenant() from public, anon;
grant execute on function public.relance_maintenant() to authenticated;

-- Planification : le 1er de janvier, avril, juillet et octobre à 9 h (UTC)
do $$ begin
  perform cron.unschedule('relance-trimestrielle');
exception when others then null; end $$;
select cron.schedule('relance-trimestrielle', '0 9 1 1,4,7,10 *', 'select public.relance_trimestrielle()');
notify pgrst, 'reload schema';

-- 12. Réseau public : afficher aussi la photo de profil ---------------
drop function if exists public.reseau_public();
create function public.reseau_public()
returns table (prenom text, photo text, pays text, depuis timestamptz)
language sql stable security definer set search_path = public as $$
  select split_part(trim(coalesce(p.nom,'')), ' ', 1), p.photo, p.pays, date_trunc('month', p.created_at)
  from public.profiles p
  where p.role = 'apporteur' and not coalesce(p.archive, false)
  order by p.created_at;
$$;
revoke execute on function public.reseau_public() from public;
grant execute on function public.reseau_public() to anon, authenticated;
notify pgrst, 'reload schema';

-- =====================================================================
-- 13 · Événements à venir (affichés sur l'accueil, gérés dans Réglages)
-- =====================================================================
alter table public.reglages add column if not exists evenements jsonb not null default '[]'::jsonb;

-- =====================================================================
-- 14 · Plusieurs conseillers : Axel, Sandra, Lorenzo
--  - À l'inscription, l'apporteur choisit « de la part de » qui il vient.
--  - Axel voit tout. Sandra et Lorenzo ne voient que LEURS apporteurs
--    (profils, recommandations, suivi, messages, documents).
--  - Contacts de la carte digitale, réglages et relance générale : Axel.
-- =====================================================================
alter table public.profiles add column if not exists conseiller text not null default 'axel';
do $$ begin
  alter table public.profiles add constraint profiles_conseiller_chk check (conseiller in ('axel','sandra','lorenzo'));
exception when duplicate_object then null; end $$;

-- Code du conseiller connecté (null si ce n'est pas un conseiller)
create or replace function public.mon_code() returns text
language sql stable security definer set search_path = public as $$
  select conseiller from public.profiles where id = auth.uid() and role = 'admin';
$$;
-- Axel = super-conseiller (voit tout)
create or replace function public.is_super() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.mon_code() = 'axel', false);
$$;
-- Le conseiller connecté a-t-il accès à cet apporteur ?
create or replace function public.voit(p uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_super() or exists (
    select 1 from public.profiles a
    where a.id = p and a.role = 'apporteur' and a.conseiller = public.mon_code());
$$;
create or replace function public.voit_txt(p text) returns boolean
language sql stable security definer set search_path = public as $$
  select case when p ~* '^[0-9a-f-]{36}$' then public.voit(p::uuid) else public.is_super() end;
$$;
grant execute on function public.mon_code(), public.is_super(), public.voit(uuid), public.voit_txt(text) to authenticated;

-- Inscription : on enregistre le conseiller choisi
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare c text := lower(coalesce(new.raw_user_meta_data->>'conseiller',''));
begin
  if c not in ('axel','sandra','lorenzo') then c := 'axel'; end if;
  insert into public.profiles (id, email, nom, tel, statut, pays, conseiller)
  values (new.id, new.email,
          new.raw_user_meta_data->>'nom', new.raw_user_meta_data->>'tel',
          new.raw_user_meta_data->>'statut', nullif(new.raw_user_meta_data->>'pays',''), c);
  begin
    update public.profiles set secteur = nullif(new.raw_user_meta_data->>'secteur','') where id = new.id;
  exception when undefined_column then null;
  end;
  return new;
end $$;

-- Profils
drop policy if exists "profils_lecture" on public.profiles;
create policy "profils_lecture" on public.profiles for select
  using (id = auth.uid() or public.voit(id));

-- Recommandations
drop policy if exists "leads_lecture" on public.leads;
drop policy if exists "leads_maj_admin" on public.leads;
drop policy if exists "leads_suppr_admin" on public.leads;
create policy "leads_lecture" on public.leads for select
  using (apporteur_id = auth.uid() or public.voit(apporteur_id));
create policy "leads_maj_admin" on public.leads for update using (public.voit(apporteur_id));
create policy "leads_suppr_admin" on public.leads for delete using (public.voit(apporteur_id));

-- Suivi
drop policy if exists "suivi_lecture" on public.suivi;
drop policy if exists "suivi_ajout_admin" on public.suivi;
drop policy if exists "suivi_maj_admin" on public.suivi;
drop policy if exists "suivi_suppr_admin" on public.suivi;
create policy "suivi_lecture" on public.suivi for select
  using (exists (select 1 from public.leads l where l.id = lead_id
                 and (l.apporteur_id = auth.uid() or public.voit(l.apporteur_id))));
create policy "suivi_ajout_admin" on public.suivi for insert
  with check (exists (select 1 from public.leads l where l.id = lead_id and public.voit(l.apporteur_id)));
create policy "suivi_maj_admin" on public.suivi for update
  using (exists (select 1 from public.leads l where l.id = lead_id and public.voit(l.apporteur_id)));
create policy "suivi_suppr_admin" on public.suivi for delete
  using (exists (select 1 from public.leads l where l.id = lead_id and public.voit(l.apporteur_id)));

-- Réglages et contacts : Axel uniquement
drop policy if exists "reglages_ajout" on public.reglages;
drop policy if exists "reglages_maj" on public.reglages;
create policy "reglages_ajout" on public.reglages for insert with check (public.is_super());
create policy "reglages_maj"   on public.reglages for update using (public.is_super());
drop policy if exists "contacts_lecture_admin" on public.contacts;
drop policy if exists "contacts_maj_admin" on public.contacts;
drop policy if exists "contacts_suppr_admin" on public.contacts;
create policy "contacts_lecture_admin" on public.contacts for select using (public.is_super());
create policy "contacts_maj_admin"     on public.contacts for update using (public.is_super());
create policy "contacts_suppr_admin"   on public.contacts for delete using (public.is_super());

-- Messages
drop policy if exists "msg_lecture" on public.messages;
drop policy if exists "msg_envoi"   on public.messages;
create policy "msg_lecture" on public.messages for select
  using (apporteur_id = auth.uid() or public.voit(apporteur_id));
create policy "msg_envoi" on public.messages for insert
  with check ((apporteur_id = auth.uid() and not de_admin) or (public.voit(apporteur_id) and de_admin));

create or replace function public.messages_lus(p uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if public.voit(p) then
    update public.messages set lu = true where apporteur_id = p and not de_admin and not lu;
  elsif p = auth.uid() then
    update public.messages set lu = true where apporteur_id = p and de_admin and not lu;
  end if;
end $$;

-- Documents
drop policy if exists "docs_lecture" on storage.objects;
drop policy if exists "docs_envoi"   on storage.objects;
create policy "docs_lecture" on storage.objects for select to authenticated
  using (bucket_id = 'documents' and ((storage.foldername(name))[1] = auth.uid()::text or public.voit_txt((storage.foldername(name))[1])));
create policy "docs_envoi" on storage.objects for insert to authenticated
  with check (bucket_id = 'documents' and ((storage.foldername(name))[1] = auth.uid()::text or public.voit_txt((storage.foldername(name))[1])));

-- Archiver / supprimer : seulement ses propres apporteurs
create or replace function public.admin_archive(p uuid, v boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.voit(p) then raise exception 'Réservé au conseiller'; end if;
  update public.profiles set archive = v where id = p and role = 'apporteur';
end $$;
create or replace function public.admin_delete(p uuid) returns void
language plpgsql security definer set search_path = public, auth as $$
begin
  if not public.voit(p) then raise exception 'Réservé au conseiller'; end if;
  if not exists (select 1 from public.profiles where id = p and role = 'apporteur') then
    raise exception 'Apporteur introuvable';
  end if;
  delete from auth.users where id = p;
end $$;

-- Relance trimestrielle : signée par le conseiller de chaque apporteur
create or replace function public.relance_trimestrielle() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  insert into public.messages (apporteur_id, de_admin, texte)
  select p.id, true,
    'Bonjour ' || split_part(trim(coalesce(p.nom,'')), ' ', 1) || ' ! Petit point trimestriel 😊' || chr(10) ||
    'Avez-vous dans votre entourage quelqu''un qui souhaite vendre un bien immobilier ?' || chr(10) ||
    'Une recommandation = 10 % de mes honoraires nets à la vente.' || chr(10) ||
    'Répondez-moi ici ou ajoutez-la directement dans votre espace. Merci !' || chr(10) ||
    initcap(coalesce(p.conseiller,'axel'))
  from public.profiles p
  where p.role = 'apporteur' and not coalesce(p.archive, false);
  get diagnostics n = row_count;
  return n;
end $$;
revoke execute on function public.relance_trimestrielle() from public, anon, authenticated;
create or replace function public.relance_maintenant() returns int
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_super() then raise exception 'Réservé à Axel'; end if;
  return public.relance_trimestrielle();
end $$;
notify pgrst, 'reload schema';

-- DONNER L'ACCÈS CRM À SANDRA ET LORENZO -------------------------------
-- 1) Ils créent leur compte sur le site (comme un apporteur).
-- 2) Exécutez ces lignes avec LEUR e-mail :
--   update public.profiles set role = 'admin', conseiller = 'sandra'  where email = 'email.de.sandra@exemple.com';
--   update public.profiles set role = 'admin', conseiller = 'lorenzo' where email = 'email.de.lorenzo@exemple.com';
-- (Votre compte admin garde conseiller = 'axel' et voit tout.)

-- =====================================================================
-- 15 · Cartes de Sandra et Lorenzo + contacts reçus par chacun
-- =====================================================================
alter table public.reglages add column if not exists cartes jsonb not null default '{}'::jsonb;
alter table public.contacts add column if not exists pour text not null default 'axel';
drop policy if exists "contacts_lecture_admin" on public.contacts;
drop policy if exists "contacts_maj_admin" on public.contacts;
drop policy if exists "contacts_suppr_admin" on public.contacts;
create policy "contacts_lecture_admin" on public.contacts for select using (public.is_super() or pour = public.mon_code());
create policy "contacts_maj_admin"     on public.contacts for update using (public.is_super() or pour = public.mon_code());
create policy "contacts_suppr_admin"   on public.contacts for delete using (public.is_super() or pour = public.mon_code());
notify pgrst, 'reload schema';

-- =====================================================================
-- 16 · Univers : chaque apporteur relié à son conseiller (Axel, Sandra, Lorenzo)
-- =====================================================================
drop function if exists public.reseau();
create function public.reseau()
returns table (prenom text, photo text, pays text, depuis timestamptz, moi boolean, conseiller text)
language sql stable security definer set search_path = public as $$
  select split_part(trim(coalesce(p.nom,'')), ' ', 1)
         || case when split_part(trim(coalesce(p.nom,'')), ' ', 2) <> ''
                 then ' ' || left(split_part(trim(p.nom), ' ', 2), 1) || '.' else '' end,
         p.photo, p.pays, date_trunc('month', p.created_at), p.id = auth.uid(), p.conseiller
  from public.profiles p
  where p.role = 'apporteur' and not coalesce(p.archive, false)
    and auth.uid() is not null
  order by p.created_at;
$$;
revoke execute on function public.reseau() from public, anon;
grant execute on function public.reseau() to authenticated;

drop function if exists public.reseau_public();
create function public.reseau_public()
returns table (prenom text, photo text, pays text, depuis timestamptz, conseiller text)
language sql stable security definer set search_path = public as $$
  select split_part(trim(coalesce(p.nom,'')), ' ', 1), p.photo, p.pays, date_trunc('month', p.created_at), p.conseiller
  from public.profiles p
  where p.role = 'apporteur' and not coalesce(p.archive, false)
  order by p.created_at;
$$;
revoke execute on function public.reseau_public() from public;
grant execute on function public.reseau_public() to anon, authenticated;
notify pgrst, 'reload schema';

-- =====================================================================
-- 17 · Nouveau conseiller : Mathias (voit uniquement SES apporteurs)
-- =====================================================================
alter table public.profiles drop constraint if exists profiles_conseiller_chk;
alter table public.profiles add constraint profiles_conseiller_chk check (conseiller in ('axel','sandra','lorenzo','mathias'));
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare c text := lower(coalesce(new.raw_user_meta_data->>'conseiller',''));
begin
  if c not in ('axel','sandra','lorenzo','mathias') then c := 'axel'; end if;
  insert into public.profiles (id, email, nom, tel, statut, pays, conseiller)
  values (new.id, new.email,
          new.raw_user_meta_data->>'nom', new.raw_user_meta_data->>'tel',
          new.raw_user_meta_data->>'statut', nullif(new.raw_user_meta_data->>'pays',''), c);
  begin
    update public.profiles set secteur = nullif(new.raw_user_meta_data->>'secteur','') where id = new.id;
  exception when undefined_column then null;
  end;
  return new;
end $$;
notify pgrst, 'reload schema';
-- Puis, une fois que Mathias a créé son compte sur le site :
--   update public.profiles set role = 'admin', conseiller = 'mathias' where lower(email) = lower('email.de.mathias@exemple.com');
-- =====================================================================
-- 18 · Photo et adresse des recommandations
-- =====================================================================
alter table public.leads add column if not exists adresse text;
alter table public.leads add column if not exists photo text;
do $$ begin
  alter table public.leads add constraint leads_photo_taille check (photo is null or length(photo) < 400000);
exception when duplicate_object then null; end $$;
notify pgrst, 'reload schema';

-- 19 · Nouveau WhatsApp d'Axel
update public.reglages set whatsapp = '+33 7 53 00 37 25' where id = 1;

-- =====================================================================
-- 20 · Parrainage : un apporteur invite d'autres apporteurs avec son lien
--      et touche un bonus de 20 % de leurs 10 % (soit 2 % des honoraires nets),
--      versé en plus par le conseiller : le filleul garde ses 10 %.
--      À coller dans Supabase > SQL Editor > New query, puis "Run".
-- =====================================================================
alter table public.profiles add column if not exists parrain uuid references public.profiles(id) on delete set null;
create index if not exists profiles_parrain_idx on public.profiles(parrain);

-- Code de parrainage = 8 premiers caractères de l'identifiant de l'apporteur
create or replace function public.parrain_par_code(c text) returns uuid
language sql stable security definer set search_path = public as $$
  select id from public.profiles
  where role = 'apporteur' and not coalesce(archive, false)
    and coalesce(c, '') ~* '^[0-9a-f]{8}$'
    and replace(id::text, '-', '') like lower(c) || '%'
  order by created_at limit 1;
$$;
revoke execute on function public.parrain_par_code(text) from public, anon, authenticated;

-- Page d'inscription : « Invité par Julie » (prénom seul) + conseiller du parrain
drop function if exists public.parrain_info(text);
create function public.parrain_info(c text)
returns table (prenom text, conseiller text)
language sql stable security definer set search_path = public as $$
  select split_part(trim(coalesce(p.nom, '')), ' ', 1), p.conseiller
  from public.profiles p where p.id = public.parrain_par_code(c);
$$;
revoke execute on function public.parrain_info(text) from public;
grant execute on function public.parrain_info(text) to anon, authenticated;

-- Inscription : on relie le filleul à son parrain (et au même conseiller)
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare c  text := lower(coalesce(new.raw_user_meta_data->>'conseiller', ''));
        pa uuid := public.parrain_par_code(new.raw_user_meta_data->>'parrain');
        pc text;
begin
  if c not in ('axel','sandra','lorenzo','mathias') then c := 'axel'; end if;
  if pa is not null then
    select conseiller into pc from public.profiles where id = pa;
    c := coalesce(pc, c);
  end if;
  insert into public.profiles (id, email, nom, tel, statut, pays, conseiller, parrain)
  values (new.id, new.email,
          new.raw_user_meta_data->>'nom', new.raw_user_meta_data->>'tel',
          new.raw_user_meta_data->>'statut', nullif(new.raw_user_meta_data->>'pays',''), c, pa);
  begin
    update public.profiles set secteur = nullif(new.raw_user_meta_data->>'secteur','') where id = new.id;
  exception when undefined_column then null;
  end;
  return new;
end $$;

-- Espace apporteur : son équipe (prénom + initiale, photo, avancement des ventes).
-- Jamais le nom ni le téléphone des vendeurs.
drop function if exists public.mon_equipe();
create function public.mon_equipe()
returns table (filleul uuid, prenom text, photo text, depuis timestamptz, lead_id uuid, pays text, prix_estime numeric,
               etape text, scenario text, prix_affiche numeric, prix_vente numeric, taux_ttc numeric, tva numeric,
               split numeric, partage numeric, taux_apport numeric)
language sql stable security definer set search_path = public as $$
  select f.id,
         split_part(trim(coalesce(f.nom,'')), ' ', 1)
         || case when split_part(trim(coalesce(f.nom,'')), ' ', 2) <> ''
                 then ' ' || left(split_part(trim(f.nom), ' ', 2), 1) || '.' else '' end,
         f.photo, f.created_at, l.id, l.pays, l.prix_estime,
         coalesce(s.etape, case when l.id is null then null else 'recue' end), s.scenario, s.prix_affiche, s.prix_vente,
         s.taux_ttc, s.tva, s.split, s.partage, s.taux_apport
  from public.profiles f
  left join public.leads l on l.apporteur_id = f.id
  left join public.suivi s on s.lead_id = l.id
  where auth.uid() is not null and f.parrain = auth.uid() and not coalesce(f.archive, false)
  order by f.created_at, l.created_at;
$$;
revoke execute on function public.mon_equipe() from public, anon;
grant execute on function public.mon_equipe() to authenticated;
notify pgrst, 'reload schema';

-- =====================================================================
-- 21 · Espace manager + univers : chaque apporteur relié à ses filleuls
--      (à lancer APRÈS parrainage.sql — Supabase > SQL Editor > Run)
-- =====================================================================
-- Univers : une clé anonyme par apporteur (pas d'identifiant réel) + celle de son parrain
drop function if exists public.reseau();
create function public.reseau()
returns table (prenom text, photo text, pays text, depuis timestamptz, moi boolean, conseiller text, cle text, pcle text)
language sql stable security definer set search_path = public as $$
  select split_part(trim(coalesce(p.nom,'')), ' ', 1)
         || case when split_part(trim(coalesce(p.nom,'')), ' ', 2) <> ''
                 then ' ' || left(split_part(trim(p.nom), ' ', 2), 1) || '.' else '' end,
         p.photo, p.pays, date_trunc('month', p.created_at), p.id = auth.uid(), p.conseiller,
         left(md5(p.id::text), 12),
         case when p.parrain is null then null else left(md5(p.parrain::text), 12) end
  from public.profiles p
  where p.role = 'apporteur' and not coalesce(p.archive, false)
    and auth.uid() is not null
  order by p.created_at;
$$;
revoke execute on function public.reseau() from public, anon;
grant execute on function public.reseau() to authenticated;

drop function if exists public.reseau_public();
create function public.reseau_public()
returns table (prenom text, photo text, pays text, depuis timestamptz, conseiller text, cle text, pcle text)
language sql stable security definer set search_path = public as $$
  select split_part(trim(coalesce(p.nom,'')), ' ', 1), p.photo, p.pays, date_trunc('month', p.created_at), p.conseiller,
         left(md5(p.id::text), 12),
         case when p.parrain is null then null else left(md5(p.parrain::text), 12) end
  from public.profiles p
  where p.role = 'apporteur' and not coalesce(p.archive, false)
  order by p.created_at;
$$;
revoke execute on function public.reseau_public() from public;
grant execute on function public.reseau_public() to anon, authenticated;

-- Espace manager : on ajoute la ville et le type de bien (jamais le vendeur)
drop function if exists public.mon_equipe();
create function public.mon_equipe()
returns table (filleul uuid, prenom text, photo text, depuis timestamptz, lead_id uuid, pays text, ville text, type_bien text,
               prix_estime numeric, etape text, scenario text, prix_affiche numeric, prix_vente numeric, taux_ttc numeric,
               tva numeric, split numeric, partage numeric, taux_apport numeric)
language sql stable security definer set search_path = public as $$
  select f.id,
         split_part(trim(coalesce(f.nom,'')), ' ', 1)
         || case when split_part(trim(coalesce(f.nom,'')), ' ', 2) <> ''
                 then ' ' || left(split_part(trim(f.nom), ' ', 2), 1) || '.' else '' end,
         f.photo, f.created_at, l.id, l.pays, l.ville, l.type_bien, l.prix_estime,
         coalesce(s.etape, case when l.id is null then null else 'recue' end), s.scenario, s.prix_affiche, s.prix_vente,
         s.taux_ttc, s.tva, s.split, s.partage, s.taux_apport
  from public.profiles f
  left join public.leads l on l.apporteur_id = f.id
  left join public.suivi s on s.lead_id = l.id
  where auth.uid() is not null and f.parrain = auth.uid() and not coalesce(f.archive, false)
  order by f.created_at, l.created_at;
$$;
revoke execute on function public.mon_equipe() from public, anon;
grant execute on function public.mon_equipe() to authenticated;
notify pgrst, 'reload schema';

-- ===================== 22. Codes de parrainage à 4 chiffres =====================
alter table public.profiles add column if not exists code_parrain text;
alter table public.profiles drop constraint if exists profiles_code_parrain_format;
update public.profiles set code_parrain = null
  where code_parrain is not null and code_parrain !~ '^[0-9]{4}$';
alter table public.profiles add constraint profiles_code_parrain_format
  check (code_parrain is null or code_parrain ~ '^[0-9]{4}$');
create unique index if not exists profiles_code_parrain_uq on public.profiles(code_parrain);
-- (Les apporteurs ne peuvent pas modifier eux-mêmes cette colonne :
--  seule la fonction ci-dessous l'attribue.)

-- Génère (une seule fois) le code de l'apporteur connecté et le renvoie
create or replace function public.generer_code() returns text
language plpgsql volatile security definer set search_path = public as $$
declare
  alph constant text := '0123456789';
  moi public.profiles%rowtype;
  c text;
  i int;
begin
  select * into moi from public.profiles where id = auth.uid();
  if not found or moi.role <> 'apporteur' then
    raise exception 'Réservé aux apporteurs';
  end if;
  if moi.code_parrain is not null then return moi.code_parrain; end if;
  for essai in 1..60 loop
    c := '';
    for i in 1..4 loop
      c := c || substr(alph, 1 + floor(random() * length(alph))::int, 1);
    end loop;
    begin
      update public.profiles set code_parrain = c
        where id = moi.id and code_parrain is null;
      return c;
    exception when unique_violation then
      -- code déjà pris : on en tire un autre
    end;
  end loop;
  raise exception 'Impossible de générer un code, réessayez';
end;
$$;
revoke execute on function public.generer_code() from public, anon;
grant execute on function public.generer_code() to authenticated;

-- Reconnaît le code à 4 chiffres (et toujours les anciens liens à 8 caractères)
create or replace function public.parrain_par_code(c text) returns uuid
language sql stable security definer set search_path = public as $$
  select id from public.profiles
  where role = 'apporteur' and not coalesce(archive, false)
    and (
      (coalesce(c, '') ~ '^[0-9]{4}$' and code_parrain = c)
      or (coalesce(c, '') ~* '^[0-9a-f]{8}$' and replace(id::text, '-', '') like lower(c) || '%')
    )
  order by created_at limit 1;
$$;
revoke execute on function public.parrain_par_code(text) from public, anon, authenticated;
