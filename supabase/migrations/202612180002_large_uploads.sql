-- Additive upgrade: keep existing records and the original migration intact.
-- Large uploads build a hidden dataset in bounded requests, then publish it by
-- changing one workspace pointer. No large INSERT/DELETE is needed at publish time.
alter table public.workspaces add column active_dataset uuid not null default '00000000-0000-0000-0000-000000000000';
alter table public.companies add column dataset_id uuid not null default '00000000-0000-0000-0000-000000000000';
alter table public.companies drop constraint companies_pkey;
alter table public.companies add primary key (user_id, dataset_id, id);

drop policy company_owner on public.companies;
create policy company_owner on public.companies for select to authenticated using (
  (select auth.uid()) = user_id and dataset_id = (
    select active_dataset from public.workspaces where user_id = (select auth.uid())
  )
);

create table public.company_uploads (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  expected_revision bigint not null,
  previous_dataset uuid not null,
  total_rows integer not null check (total_rows between 0 and 100000),
  uploaded_rows integer not null default 0,
  batches jsonb not null default '{}',
  status text not null default 'uploading' check (status in ('uploading','completed','cancelled')),
  result_revision bigint,
  expires_at timestamptz not null default (now() + interval '24 hours')
);
create index company_uploads_owner on public.company_uploads(user_id);
alter table public.company_uploads enable row level security;
revoke all on public.company_uploads from public, anon, authenticated;

create function public.begin_company_upload(p_upload_id uuid, p_total_rows integer, p_expected_revision bigint, p_user_id uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_revision bigint; v_dataset uuid; v_upload public.company_uploads;
begin
  if v_user is null or p_user_id is distinct from v_user then raise exception 'Authentication required' using errcode = '42501'; end if;
  if p_total_rows is null or p_total_rows < 0 or p_total_rows > 100000 then raise exception 'A workspace can contain at most 100,000 companies'; end if;
  insert into public.workspaces(user_id) values (v_user) on conflict do nothing;
  select revision, active_dataset into v_revision, v_dataset from public.workspaces where user_id = v_user;
  if p_expected_revision is distinct from v_revision then raise exception 'WORKSPACE_CONFLICT'; end if;
  insert into public.company_uploads(id,user_id,expected_revision,previous_dataset,total_rows)
    values(p_upload_id,v_user,p_expected_revision,v_dataset,p_total_rows) on conflict do nothing;
  select * into v_upload from public.company_uploads where id = p_upload_id;
  if v_upload.user_id is distinct from v_user then raise exception 'Authentication required' using errcode = '42501'; end if;
  if v_upload.expected_revision is distinct from p_expected_revision or v_upload.total_rows <> p_total_rows
    or v_upload.status <> 'uploading' or v_upload.expires_at < now() then raise exception 'Invalid or expired upload'; end if;
  return p_upload_id;
end;
$$;

create function public.append_company_upload(p_upload_id uuid, p_batch_id uuid, p_rows jsonb, p_user_id uuid)
returns integer language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_upload public.company_uploads; v_count integer; v_hash text; v_receipt jsonb;
begin
  if v_user is null or p_user_id is distinct from v_user then raise exception 'Authentication required' using errcode = '42501'; end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then raise exception 'Expected company records'; end if;
  v_count := jsonb_array_length(p_rows);
  if v_count < 1 or v_count > 200 or octet_length(p_rows::text) > 1048576 or p_batch_id is null then raise exception 'Upload batch is too large'; end if;
  select * into v_upload from public.company_uploads where id = p_upload_id and user_id = v_user for update;
  if not found then raise exception 'Upload not found' using errcode = '42501'; end if;
  if v_upload.status <> 'uploading' or v_upload.expires_at < now() then raise exception 'Invalid or expired upload'; end if;
  v_hash := md5(p_rows::text);
  v_receipt := v_upload.batches->p_batch_id::text;
  if v_receipt is not null then
    if v_receipt->>'hash' <> v_hash then raise exception 'Upload batch was changed'; end if;
    return v_upload.uploaded_rows; -- The prior request committed, but its response may have been lost.
  end if;
  if v_upload.uploaded_rows + v_count > v_upload.total_rows then raise exception 'Too many uploaded records'; end if;
  if (select revision from public.workspaces where user_id = v_user) <> v_upload.expected_revision then raise exception 'WORKSPACE_CONFLICT'; end if;
  -- A duplicate ID fails this whole batch. Idempotent retries use the receipt above.
  insert into public.companies(user_id,dataset_id,id,record)
    select v_user,p_upload_id,item->>'id',item from jsonb_array_elements(p_rows) item;
  update public.company_uploads set uploaded_rows = uploaded_rows + v_count,
    batches = batches || jsonb_build_object(p_batch_id::text,jsonb_build_object('hash',v_hash))
    where id = p_upload_id returning uploaded_rows into v_count;
  return v_count;
end;
$$;

create function public.finish_company_upload(p_upload_id uuid, p_user_id uuid)
returns bigint language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_upload public.company_uploads; v_revision bigint;
begin
  if v_user is null or p_user_id is distinct from v_user then raise exception 'Authentication required' using errcode = '42501'; end if;
  select * into v_upload from public.company_uploads where id = p_upload_id and user_id = v_user for update;
  if not found then raise exception 'Upload not found' using errcode = '42501'; end if;
  if v_upload.status = 'completed' then return v_upload.result_revision; end if;
  if v_upload.status <> 'uploading' or v_upload.expires_at < now() then raise exception 'Invalid or expired upload'; end if;
  if v_upload.uploaded_rows <> v_upload.total_rows then raise exception 'Upload is incomplete'; end if;
  select revision into v_revision from public.workspaces where user_id = v_user for update;
  if v_upload.expected_revision is distinct from v_revision then raise exception 'WORKSPACE_CONFLICT'; end if;
  update public.workspaces set active_dataset = p_upload_id, revision = revision + 1
    where user_id = v_user returning revision into v_revision;
  update public.company_uploads set status = 'completed', result_revision = v_revision where id = p_upload_id;
  return v_revision;
end;
$$;

create function public.cancel_company_upload(p_upload_id uuid, p_user_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or p_user_id is distinct from auth.uid() then raise exception 'Authentication required' using errcode = '42501'; end if;
  update public.company_uploads set status = 'cancelled' where id = p_upload_id and user_id = auth.uid() and status = 'uploading';
end;
$$;

create function public.cleanup_company_uploads(p_user_id uuid)
returns integer language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_dataset uuid; v_active uuid; v_count integer;
begin
  if v_user is null or p_user_id is distinct from v_user then raise exception 'Authentication required' using errcode = '42501'; end if;
  select active_dataset into v_active from public.workspaces where user_id = v_user;
  select candidate into v_dataset from (
    select previous_dataset as candidate from public.company_uploads where user_id = v_user and status = 'completed'
    union
    select id from public.company_uploads where user_id = v_user and (status = 'cancelled' or expires_at < now())
  ) datasets where candidate <> v_active
    and not exists (select 1 from public.company_uploads u where u.id = candidate and u.status = 'uploading' and u.expires_at >= now())
    and exists (select 1 from public.companies c where c.user_id = v_user and c.dataset_id = candidate)
    limit 1;
  if v_dataset is null then
    -- Retain retry receipts for 24 hours; remove only jobs whose dataset copies
    -- have already been cleaned. Never remove the active dataset's job.
    delete from public.company_uploads where id in (
      select u.id from public.company_uploads u where u.user_id = v_user and u.id <> v_active
        and u.expires_at < now()
        and not exists (select 1 from public.companies c where c.user_id = v_user and c.dataset_id in (u.id,u.previous_dataset))
      limit 100
    );
    return 0;
  end if;
  delete from public.companies where (user_id,dataset_id,id) in (
    select user_id,dataset_id,id from public.companies where user_id = v_user and dataset_id = v_dataset order by id limit 500
  );
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- Keep ordinary company edits small, and compatible with already deployed clients.
-- Large old clients receive an actionable error instead of another statement timeout.
create or replace function public.save_companies(p_rows jsonb, p_replace boolean, p_expected_revision bigint, p_user_id uuid) returns bigint
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_revision bigint; v_dataset uuid;
begin
  if v_user is null or p_user_id is distinct from v_user then raise exception 'Authentication required' using errcode = '42501'; end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or p_replace is null then raise exception 'Expected company records'; end if;
  if p_replace or jsonb_array_length(p_rows) > 200 or octet_length(p_rows::text) > 1048576 then
    raise exception 'Large uploads require the updated CareerDesk app. Refresh the website after deploying the update.';
  end if;
  insert into public.workspaces(user_id) values (v_user) on conflict do nothing;
  select revision,active_dataset into v_revision,v_dataset from public.workspaces where user_id = v_user for update;
  if p_expected_revision is distinct from v_revision then raise exception 'WORKSPACE_CONFLICT'; end if;
  insert into public.companies(user_id,dataset_id,id,record)
    select v_user,v_dataset,item->>'id',item from jsonb_array_elements(p_rows) item
    on conflict (user_id,dataset_id,id) do update set record = excluded.record
    where companies.record is distinct from excluded.record;
  update public.workspaces set revision = revision + 1 where user_id = v_user returning revision into v_revision;
  return v_revision;
end;
$$;

create or replace function public.delete_company(p_id text, p_expected_revision bigint, p_user_id uuid) returns bigint
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_revision bigint; v_dataset uuid;
begin
  if v_user is null or p_user_id is distinct from v_user then raise exception 'Authentication required' using errcode = '42501'; end if;
  insert into public.workspaces(user_id) values (v_user) on conflict do nothing;
  select revision,active_dataset into v_revision,v_dataset from public.workspaces where user_id = v_user for update;
  if p_expected_revision is distinct from v_revision then raise exception 'WORKSPACE_CONFLICT'; end if;
  delete from public.companies where user_id = v_user and dataset_id = v_dataset and id = p_id;
  update public.workspaces set revision = revision + 1 where user_id = v_user returning revision into v_revision;
  return v_revision;
end;
$$;

revoke all on function public.begin_company_upload(uuid,integer,bigint,uuid), public.append_company_upload(uuid,uuid,jsonb,uuid),
  public.finish_company_upload(uuid,uuid), public.cancel_company_upload(uuid,uuid), public.cleanup_company_uploads(uuid) from public, anon;
grant execute on function public.begin_company_upload(uuid,integer,bigint,uuid), public.append_company_upload(uuid,uuid,jsonb,uuid),
  public.finish_company_upload(uuid,uuid), public.cancel_company_upload(uuid,uuid), public.cleanup_company_uploads(uuid) to authenticated;
notify pgrst, 'reload schema';
