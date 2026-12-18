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
