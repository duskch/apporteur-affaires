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
