-- =====================================================================
-- Codes de parrainage à 4 chiffres
-- À exécuter APRÈS parrainage.sql et equipe.sql.
-- Chaque apporteur clique sur « Générer mon code de parrainage » :
-- un code unique de 4 chiffres lui est attribué (ex. 4827).
-- (Peut être relancé sans risque : un ancien code avec des lettres
--  est effacé, l'apporteur n'a qu'à en générer un nouveau.)
-- =====================================================================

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
