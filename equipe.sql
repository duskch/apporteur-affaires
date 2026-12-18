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
