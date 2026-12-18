-- Run once in the Supabase SQL Editor. No service-role key is needed by the app.
create table public.workspaces (
  user_id uuid primary key references auth.users(id) on delete cascade,
  revision bigint not null default 0
);

create table public.companies (
  user_id uuid not null references auth.users(id) on delete cascade,
  id text not null,
  record jsonb not null,
  primary key (user_id, id),
  constraint valid_company check (
    jsonb_typeof(record) = 'object'
    and record ?& array['id', 'name', 'status', 'contacts']
    and jsonb_typeof(record->'id') = 'string' and record->>'id' = id
    and length(id) between 1 and 200
    and jsonb_typeof(record->'name') = 'string' and length(trim(record->>'name')) > 0
    and jsonb_typeof(record->'status') = 'string'
    and record->>'status' in ('Not applied','Shortlisted','Applied','In progress','Interview','Offer','Rejected','Withdrawn')
    and jsonb_typeof(record->'contacts') = 'array'
  )
);

alter table public.workspaces enable row level security;
alter table public.companies enable row level security;
create policy workspace_owner on public.workspaces for select to authenticated using ((select auth.uid()) = user_id);
create policy company_owner on public.companies for select to authenticated using ((select auth.uid()) = user_id);
revoke all on public.workspaces, public.companies from anon, authenticated;
grant select on public.workspaces, public.companies to authenticated;
-- Writes go through authenticated RPCs so imports/restores are atomic and revisions cannot be bypassed.

create function public.workspace_revision(p_user_id uuid) returns bigint
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_revision bigint;
begin
  if v_user is null or p_user_id is distinct from v_user then raise exception 'Authentication required' using errcode = '42501'; end if;
  insert into public.workspaces(user_id) values (v_user) on conflict do nothing;
  select revision into v_revision from public.workspaces where user_id = v_user;
  return v_revision;
end;
$$;

create function public.save_companies(p_rows jsonb, p_replace boolean, p_expected_revision bigint, p_user_id uuid) returns bigint
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_revision bigint;
begin
  if v_user is null or p_user_id is distinct from v_user then raise exception 'Authentication required' using errcode = '42501'; end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 100000 or p_replace is null then
    raise exception 'Expected at most 100,000 company records';
  end if;
  insert into public.workspaces(user_id) values (v_user) on conflict do nothing;
  select revision into v_revision from public.workspaces where user_id = v_user for update;
  if p_expected_revision is distinct from v_revision then raise exception 'WORKSPACE_CONFLICT'; end if;
  if p_replace then delete from public.companies where user_id = v_user; end if;
  insert into public.companies(user_id, id, record)
    select v_user, item->>'id', item from jsonb_array_elements(p_rows) item
    on conflict (user_id, id) do update set record = excluded.record;
  update public.workspaces set revision = revision + 1 where user_id = v_user returning revision into v_revision;
  return v_revision;
end;
$$;

create function public.delete_company(p_id text, p_expected_revision bigint, p_user_id uuid) returns bigint
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_revision bigint;
begin
  if v_user is null or p_user_id is distinct from v_user then raise exception 'Authentication required' using errcode = '42501'; end if;
  insert into public.workspaces(user_id) values (v_user) on conflict do nothing;
  select revision into v_revision from public.workspaces where user_id = v_user for update;
  if p_expected_revision is distinct from v_revision then raise exception 'WORKSPACE_CONFLICT'; end if;
  delete from public.companies where user_id = v_user and id = p_id;
  update public.workspaces set revision = revision + 1 where user_id = v_user returning revision into v_revision;
  return v_revision;
end;
$$;

revoke all on function public.workspace_revision(uuid), public.save_companies(jsonb, boolean, bigint, uuid), public.delete_company(text, bigint, uuid) from public, anon;
grant execute on function public.workspace_revision(uuid), public.save_companies(jsonb, boolean, bigint, uuid), public.delete_company(text, bigint, uuid) to authenticated;

-- Publish only the revision table, not thousands of company events per import.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.workspaces;
  end if;
end;
$$;
