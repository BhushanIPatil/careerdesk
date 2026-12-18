-- Shared company directory with private, per-user application/contact data.
-- Existing private tables and upload generation pointers remain internal.
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (length(trim(display_name)) between 1 and 100)
);
alter table public.profiles enable row level security;
create policy member_names on public.profiles for select to authenticated using (true);
revoke all on public.profiles from public, anon, authenticated;
grant select on public.profiles to authenticated;

create table public.directory_state (
  id boolean primary key default true check (id),
  revision bigint not null default 0
);
insert into public.directory_state(id) values(true);
alter table public.directory_state enable row level security;
create policy directory_notifications on public.directory_state for select to authenticated using (true);
revoke all on public.directory_state from public, anon, authenticated;
grant select on public.directory_state to authenticated;

create function public.bump_directory_revision() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.directory_state set revision=revision+1 where id=true;
  return null;
end;
$$;
create trigger directory_company_change after insert or update or delete on public.workspaces
  for each row execute function public.bump_directory_revision();
create trigger directory_member_change after insert or update or delete on public.profiles
  for each row execute function public.bump_directory_revision();

create function public.sync_user_profile() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles(id,display_name) values(
    new.id,left(coalesce(nullif(trim(new.raw_user_meta_data->>'full_name'),''),'Member '||left(new.id::text,6)),100)
  ) on conflict(id) do update set display_name=excluded.display_name
    where profiles.display_name is distinct from excluded.display_name;
  return new;
end;
$$;
insert into public.profiles(id,display_name)
  select id,left(coalesce(nullif(trim(raw_user_meta_data->>'full_name'),''),'Member '||left(id::text,6)),100) from auth.users;
create trigger careerdesk_user_profile after insert or update of raw_user_meta_data on auth.users
  for each row execute function public.sync_user_profile();

-- A private application/contact record may refer to another member's company.
-- It lives in the signed-in user's active dataset, so safe bulk uploads and
-- backup restores continue to replace only that user's contributions/tracking.
create unique index company_personal_reference on public.companies(
  user_id,dataset_id,(record->>'sharedOwnerId'),(record->>'sharedCompanyId')
) where record ? 'sharedOwnerId';
create index company_directory_order on public.companies((user_id::text||':'||id),dataset_id)
  where not(record ? 'sharedOwnerId');

create schema careerdesk_private;
revoke all on schema careerdesk_private from public,anon,authenticated;

create function careerdesk_private.public_company(p_record jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_object_agg(key,value),'{}'::jsonb) from jsonb_each(p_record)
  where key=any(array['name','website','careers','email','city','state','country','location',
    'hiringCountries','industry','size','employees','stage','companyStatus','hiring','remote',
    'region','technologies','profile','source','sourceUpdated','description','retrieved','linkedin']);
$$;
create function careerdesk_private.personal_company(p_record jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_object_agg(key,value),'{}'::jsonb) from jsonb_each(coalesce(p_record,'{}'))
  where key=any(array['status','priority','role','appliedDate','followupDate','followup','notes','contacts','extra']);
$$;

-- This internal view intentionally reads active records across contributors.
-- It is not in the exposed API schema and is not directly granted to browser
-- roles. Only the authenticated, bounded RPC below returns its sanitized output.
create view careerdesk_private.directory_records with(security_barrier=true) as
select c.user_id::text||':'||c.id as id,
  jsonb_build_object('status','Not applied','priority','Normal','contacts','[]'::jsonb,'extra','{}'::jsonb)
  || case when c.user_id=(select auth.uid()) then c.record else careerdesk_private.public_company(c.record) end
  || case when c.user_id=(select auth.uid()) then '{}'::jsonb else careerdesk_private.personal_company(personal.record) end
  || jsonb_build_object('id',c.user_id::text||':'||c.id,'ownerId',c.user_id::text,'sourceId',c.id,
    'trackingId',coalesce(personal.id,''),'contributorName',coalesce(p.display_name,'CareerDesk member')) as record
from public.companies c
join public.workspaces owner_data on owner_data.user_id=c.user_id and owner_data.active_dataset=c.dataset_id
left join public.profiles p on p.id=c.user_id
left join public.workspaces viewer_data on viewer_data.user_id=(select auth.uid())
left join public.companies personal on personal.user_id=(select auth.uid())
  and personal.dataset_id=viewer_data.active_dataset
  and personal.record ? 'sharedOwnerId'
  and personal.record->>'sharedOwnerId'=c.user_id::text and personal.record->>'sharedCompanyId'=c.id
where not (c.record ? 'sharedOwnerId') and (select auth.uid()) is not null;

create function public.directory_companies(p_after text default '',p_limit integer default 500)
returns table(id text,record jsonb) language sql stable security definer set search_path = '' as $$
  -- Select a bounded page before building JSON or looking up personal records.
  -- This avoids transforming/sorting the whole directory on every request.
  with page as materialized (
    select c.user_id,c.id,c.record,c.user_id::text||':'||c.id as directory_id
    from public.companies c join public.workspaces w on w.user_id=c.user_id and w.active_dataset=c.dataset_id
    where not(c.record ? 'sharedOwnerId') and (select auth.uid()) is not null
      and c.user_id::text||':'||c.id>coalesce(p_after,'')
    order by c.user_id::text||':'||c.id limit least(greatest(coalesce(p_limit,500),1),500)
  )
  select c.directory_id,
    jsonb_build_object('status','Not applied','priority','Normal','contacts','[]'::jsonb,'extra','{}'::jsonb)
    ||case when c.user_id=(select auth.uid()) then c.record else careerdesk_private.public_company(c.record) end
    ||case when c.user_id=(select auth.uid()) then '{}'::jsonb else careerdesk_private.personal_company(personal.record) end
    ||jsonb_build_object('id',c.directory_id,'ownerId',c.user_id::text,'sourceId',c.id,
      'trackingId',coalesce(personal.id,''),'contributorName',coalesce(p.display_name,'CareerDesk member'))
  from page c
  left join public.profiles p on p.id=c.user_id
  left join public.workspaces viewer_data on viewer_data.user_id=(select auth.uid())
  left join public.companies personal on personal.user_id=(select auth.uid())
    and personal.dataset_id=viewer_data.active_dataset and personal.record ? 'sharedOwnerId'
    and personal.record->>'sharedOwnerId'=c.user_id::text and personal.record->>'sharedCompanyId'=c.id
  order by c.directory_id;
$$;
create function public.directory_members(p_after uuid default null)
returns table(id uuid,display_name text,company_count bigint)
language sql stable security definer set search_path = '' as $$
  select p.id,p.display_name,count(c.id)
  from public.profiles p
  left join public.workspaces w on w.user_id=p.id
  left join public.companies c on c.user_id=p.id and c.dataset_id=w.active_dataset and not(c.record ? 'sharedOwnerId')
  where (select auth.uid()) is not null and (p_after is null or p.id>p_after)
  group by p.id,p.display_name order by p.id limit 500;
$$;
create function public.directory_revision() returns bigint
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  return (select revision from public.directory_state where id=true);
end;
$$;

revoke all on function public.bump_directory_revision(),public.sync_user_profile() from public,anon,authenticated;
revoke all on function careerdesk_private.public_company(jsonb),careerdesk_private.personal_company(jsonb) from public,anon,authenticated;
revoke all on function public.directory_companies(text,integer),public.directory_members(uuid),public.directory_revision() from public,anon;
grant execute on function public.directory_companies(text,integer),public.directory_members(uuid),public.directory_revision() to authenticated;
do $$ begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') then
    alter publication supabase_realtime add table public.directory_state;
  end if;
end; $$;
notify pgrst,'reload schema';
