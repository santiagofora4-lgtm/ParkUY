-- Ejecutar en un proyecto Supabase propio. No publicar la clave service_role.
create table if not exists public.parkuy_reports (
 id bigint generated always as identity primary key,
 owner_id uuid not null references auth.users(id) on delete cascade,
 kind text not null check (kind in ('free','full','closure','roadwork','accident','traffic','sign')),
 lat double precision not null check(lat between -36 and -29),
 lng double precision not null check(lng between -59 and -52),
 note text not null default '' check(char_length(note)<=140),
 created_at timestamptz not null default now(),
 expires_at timestamptz not null
);
create index if not exists parkuy_reports_expiry on public.parkuy_reports(expires_at);
create index if not exists parkuy_reports_owner on public.parkuy_reports(owner_id,created_at desc);
alter table public.parkuy_reports enable row level security;
revoke all on public.parkuy_reports from anon, authenticated;
grant select (id,kind,lat,lng,note,created_at,expires_at) on public.parkuy_reports to anon, authenticated;
drop policy if exists parkuy_active_read on public.parkuy_reports;
create policy parkuy_active_read on public.parkuy_reports for select to anon,authenticated using(expires_at > now());
create or replace function public.submit_report(p_kind text,p_lat double precision,p_lng double precision,p_note text default '') returns bigint language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid(); new_id bigint; t interval;
begin
 if uid is null then raise exception 'Inicia sesión'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text,0));
 if exists(select 1 from public.parkuy_reports where owner_id=uid and created_at>now()-interval '30 seconds') then raise exception 'Esperá 30 segundos entre reportes'; end if;
 if (select count(*) from public.parkuy_reports where owner_id=uid and created_at>now()-interval '1 day')>=30 then raise exception 'Límite diario de reportes'; end if;
 t := case when p_kind in ('free','full') then interval '15 minutes' else interval '2 hours' end;
 insert into public.parkuy_reports(owner_id,kind,lat,lng,note,expires_at) values(uid,p_kind,p_lat,p_lng,coalesce(p_note,''),now()+t) returning id into new_id;
 return new_id;
end; $$;
revoke all on function public.submit_report(text,double precision,double precision,text) from public,anon;
grant execute on function public.submit_report(text,double precision,double precision,text) to authenticated;
do $$ begin if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='parkuy_reports') then alter publication supabase_realtime add table public.parkuy_reports; end if; end $$;
-- Moderación: el propietario del proyecto puede borrar reportes desde Table Editor.
-- Mantenimiento periódico opcional: delete from public.parkuy_reports where expires_at < now()-interval '2 days';
