-- ParkUY 0.2: ejecutar una vez en el proyecto EXISTENTE. No borra cuentas ni reportes.
begin;
create table if not exists public.parkuy_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
alter table public.parkuy_admins enable row level security;
revoke all on public.parkuy_admins from public, anon, authenticated;
create or replace function public.parkuy_permissions() returns jsonb
language sql stable security definer set search_path = '' as $$
  select pg_catalog.jsonb_build_object(
    'is_admin', exists(select 1 from public.parkuy_admins where user_id=auth.uid()),
    'mine', coalesce((select pg_catalog.jsonb_agg(id) from public.parkuy_reports where owner_id=auth.uid() and expires_at>now()), '[]'::jsonb)
  );
$$;
create or replace function public.parkuy_remove_report(p_id bigint) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Iniciá sesión'; end if;
  -- Caducar, no borrar físicamente: conserva los límites de publicación originales.
  update public.parkuy_reports set expires_at=now()
  where id=p_id and expires_at>now() and (owner_id=auth.uid() or exists(select 1 from public.parkuy_admins where user_id=auth.uid()));
  if not found then raise exception 'Reporte vencido o sin permiso'; end if;
end; $$;
create or replace function public.parkuy_edit_report(p_id bigint,p_kind text,p_note text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Iniciá sesión'; end if;
  if p_kind is null or p_kind not in ('free','full','closure','roadwork','accident','traffic','sign') or pg_catalog.char_length(coalesce(p_note,''))>140 then raise exception 'Datos inválidos'; end if;
  update public.parkuy_reports set kind=p_kind,note=coalesce(p_note,''),
    expires_at=least(expires_at,created_at+case when p_kind in ('free','full') then interval '15 minutes' else interval '2 hours' end)
  where id=p_id and owner_id=auth.uid() and expires_at>now();
  if not found then raise exception 'Reporte vencido o sin permiso'; end if;
end; $$;
revoke all on function public.parkuy_permissions() from public,anon,authenticated;
revoke all on function public.parkuy_remove_report(bigint) from public,anon,authenticated;
revoke all on function public.parkuy_edit_report(bigint,text,text) from public,anon,authenticated;
grant execute on function public.parkuy_permissions() to authenticated;
grant execute on function public.parkuy_remove_report(bigint) to authenticated;
grant execute on function public.parkuy_edit_report(bigint,text,text) to authenticated;
commit;
