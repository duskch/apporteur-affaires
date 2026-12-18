-- Mise à jour : événements (13), conseillers Sandra/Lorenzo (14), cartes (15)
-- Copiez TOUT ce fichier dans Supabase > SQL Editor, puis Run.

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
