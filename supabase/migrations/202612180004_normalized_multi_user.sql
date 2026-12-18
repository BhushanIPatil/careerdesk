-- Upgrade to separate business tables. Preserve the former model in an
-- unexposed archive; the application no longer uses dataset/workspace pointers.
create schema careerdesk_legacy;
revoke all on schema careerdesk_legacy from public,anon,authenticated;
drop trigger directory_company_change on public.workspaces;
drop trigger directory_member_change on public.profiles;
drop function public.bump_directory_revision();
drop function public.directory_companies(text,integer);
drop function public.directory_members(uuid);
drop function public.directory_revision();
drop view careerdesk_private.directory_records;
do $$ declare v_table text;begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') then
    foreach v_table in array array['companies','workspaces','company_uploads'] loop
      if exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=v_table) then
        execute format('alter publication supabase_realtime drop table public.%I',v_table);
      end if;
    end loop;
  end if;
end; $$;
alter table public.companies set schema careerdesk_legacy;
alter table public.workspaces set schema careerdesk_legacy;
alter table public.company_uploads set schema careerdesk_legacy;
revoke all on all tables in schema careerdesk_legacy from public,anon,authenticated;
drop table public.directory_state;
drop function public.workspace_revision(uuid);
drop function public.save_companies(jsonb,boolean,bigint,uuid);
drop function public.delete_company(text,bigint,uuid);
drop function public.begin_company_upload(uuid,integer,bigint,uuid);
drop function public.append_company_upload(uuid,uuid,jsonb,uuid);
drop function public.finish_company_upload(uuid,uuid);
drop function public.cancel_company_upload(uuid,uuid);
drop function public.cleanup_company_uploads(uuid);

alter table public.profiles add column email text not null default '';
alter table public.profiles add column phone text not null default '' check(length(phone)<=40);
alter table public.profiles add column avatar_path text not null default '';
alter table public.profiles add column created_at timestamptz not null default now();
alter table public.profiles add column updated_at timestamptz not null default now();
update public.profiles p set email=coalesce(u.email,'') from auth.users u where u.id=p.id;
drop policy member_names on public.profiles;
create policy profile_owner on public.profiles for select to authenticated using(id=(select auth.uid()));

create or replace function public.sync_user_profile() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  insert into public.profiles(id,display_name,email) values(new.id,
    left(coalesce(nullif(trim(new.raw_user_meta_data->>'full_name'),''),'Member '||left(new.id::text,6)),100),coalesce(new.email,''))
  on conflict(id) do update set email=excluded.email,updated_at=clock_timestamp();
  return new;
end; $$;
drop trigger careerdesk_user_profile on auth.users;
create trigger careerdesk_user_profile after insert or update of email on auth.users
  for each row execute function public.sync_user_profile();

create table public.companies (
  id text primary key check(length(id) between 1 and 300),
  created_by uuid references public.profiles(id) on delete set null,
  name text not null check(length(trim(name))>0),
  website text not null default '', careers_url text not null default '', public_email text not null default '',
  linkedin_url text not null default '', city text not null default '', state text not null default '',
  country text not null default '', industry text not null default '', source_data jsonb not null default '{}',
  version bigint not null default 1,
  created_at timestamptz not null default now(),updated_at timestamptz not null default now(),deleted_at timestamptz
);
create index companies_creator on public.companies(created_by,id);
create index companies_active on public.companies(id) where deleted_at is null;

create table public.applications (
  user_id uuid not null references public.profiles(id) on delete cascade,
  id uuid not null default gen_random_uuid(),company_id text not null references public.companies(id),
  role text not null default '',status text not null default 'Not applied'
    check(status in('Not applied','Shortlisted','Applied','In progress','Interview','Offer','Rejected','Withdrawn')),
  priority text not null default 'Normal' check(priority in('Normal','High','Low')),
  applied_on date,followup_on date,followup_action text not null default '',notes text not null default '',
  extra jsonb not null default '{}',version bigint not null default 1,
  created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
  primary key(user_id,id)
);
create index applications_company on public.applications(user_id,company_id,updated_at desc,id);

create table public.contacts (
  user_id uuid not null references public.profiles(id) on delete cascade,
  company_id text not null references public.companies(id),id text not null check(length(id) between 1 and 200),
  name text not null check(length(trim(name))>0),role text not null default '',email text not null default '',
  phone text not null default '',linkedin text not null default '',notes text not null default '',
  version bigint not null default 1,created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
  primary key(user_id,company_id,id)
);
create table public."references" (
  user_id uuid not null references public.profiles(id) on delete cascade,
  company_id text not null references public.companies(id),id text not null check(length(id) between 1 and 200),
  name text not null check(length(trim(name))>0),relationship text not null default '',email text not null default '',
  phone text not null default '',linkedin text not null default '',notes text not null default '',
  version bigint not null default 1,created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
  primary key(user_id,company_id,id)
);
create table public.company_updates (
  user_id uuid not null references public.profiles(id) on delete cascade,id uuid not null default gen_random_uuid(),
  company_id text not null references public.companies(id),kind text not null default 'note',
  message text not null check(length(trim(message))>0),created_at timestamptz not null default now(),
  primary key(user_id,id)
);
create index company_updates_company on public.company_updates(user_id,company_id,created_at desc,id);

-- Operational receipts, not business data. Every completed batch is durable.
create table public.imports (
  id uuid primary key,user_id uuid not null references public.profiles(id) on delete cascade,
  total_rows integer not null check(total_rows between 0 and 100000),processed_rows integer not null default 0,
  mode text not null check(mode in('merge','restore')),status text not null default 'running'
    check(status in('running','completed','cancelled')),
  created_at timestamptz not null default now(),expires_at timestamptz not null default(now()+interval '24 hours')
);
create index imports_owner on public.imports(user_id,created_at);
create table public.import_batches (
  import_id uuid not null references public.imports(id) on delete cascade,batch_id uuid not null,
  payload_hash text not null,row_count integer not null,primary key(import_id,batch_id)
);

alter table public.companies enable row level security;
create policy shared_company_read on public.companies for select to authenticated using(true);
alter table public.applications enable row level security;
create policy application_owner on public.applications for select to authenticated using(user_id=(select auth.uid()));
alter table public.contacts enable row level security;
create policy contact_owner on public.contacts for select to authenticated using(user_id=(select auth.uid()));
alter table public."references" enable row level security;
create policy reference_owner on public."references" for select to authenticated using(user_id=(select auth.uid()));
alter table public.company_updates enable row level security;
create policy update_owner on public.company_updates for select to authenticated using(user_id=(select auth.uid()));
alter table public.imports enable row level security;
create policy import_owner on public.imports for select to authenticated using(user_id=(select auth.uid()));
alter table public.import_batches enable row level security;
revoke all on public.companies,public.applications,public.contacts,public."references",public.company_updates,public.imports,public.import_batches from public,anon,authenticated;
grant select on public.companies,public.applications,public.contacts,public."references",public.company_updates,public.imports to authenticated;

create schema careerdesk_internal;
revoke all on schema careerdesk_internal from public,anon,authenticated;
create function careerdesk_internal.safe_date(p_value text) returns date language plpgsql immutable set search_path='' as $$
begin
  if coalesce(p_value,'')='' then return null;end if;
  return p_value::date;
exception when invalid_datetime_format or datetime_field_overflow then return null;
end; $$;
create function careerdesk_internal.uuid_or_hash(p_value text) returns uuid language plpgsql immutable set search_path='' as $$
begin return p_value::uuid;exception when invalid_text_representation then return md5(p_value)::uuid;end; $$;

-- Backfill only the formerly active datasets. Every original record (including
-- retired copies and unfinished uploads) remains available in the archive.
insert into public.companies(id,created_by,name,website,careers_url,public_email,linkedin_url,city,state,country,industry,source_data)
select c.user_id::text||':'||c.id,c.user_id,c.record->>'name',coalesce(c.record->>'website',''),coalesce(c.record->>'careers',''),
  coalesce(c.record->>'email',''),coalesce(c.record->>'linkedin',''),coalesce(c.record->>'city',''),coalesce(c.record->>'state',''),
  coalesce(c.record->>'country',''),coalesce(c.record->>'industry',''),careerdesk_private.public_company(c.record)
from careerdesk_legacy.companies c join careerdesk_legacy.workspaces w on w.user_id=c.user_id and w.active_dataset=c.dataset_id
where not(c.record?'sharedOwnerId');

-- Keep references to a formerly removed company as archived placeholders, so
-- private application/contact history is not discarded or cascaded away.
insert into public.companies(id,name,deleted_at)
select distinct on(c.record->>'sharedOwnerId',c.record->>'sharedCompanyId')
  (c.record->>'sharedOwnerId')||':'||(c.record->>'sharedCompanyId'),c.record->>'name',now()
from careerdesk_legacy.companies c join careerdesk_legacy.workspaces w on w.user_id=c.user_id and w.active_dataset=c.dataset_id
where c.record?'sharedOwnerId' on conflict(id) do nothing;

insert into public.applications(user_id,id,company_id,role,status,priority,applied_on,followup_on,followup_action,notes,extra)
select c.user_id,md5(c.user_id::text||':'||c.id||':legacy-application')::uuid,
  case when c.record?'sharedOwnerId' then (c.record->>'sharedOwnerId')||':'||(c.record->>'sharedCompanyId') else c.user_id::text||':'||c.id end,
  coalesce(c.record->>'role',''),c.record->>'status',case when c.record->>'priority' in('Normal','High','Low') then c.record->>'priority' else 'Normal' end,
  careerdesk_internal.safe_date(c.record->>'appliedDate'),careerdesk_internal.safe_date(c.record->>'followupDate'),
  coalesce(c.record->>'followup',''),coalesce(c.record->>'notes',''),coalesce(c.record->'extra','{}')
from careerdesk_legacy.companies c join careerdesk_legacy.workspaces w on w.user_id=c.user_id and w.active_dataset=c.dataset_id
where c.record->>'status'<>'Not applied' or coalesce(c.record->>'role','')<>'' or coalesce(c.record->>'notes','')<>''
  or coalesce(c.record->>'appliedDate','')<>'' or coalesce(c.record->>'followupDate','')<>'' or coalesce(c.record->>'followup','')<>''
  or coalesce(c.record->>'priority','Normal')<>'Normal' or coalesce(c.record->'extra','{}')<>'{}'::jsonb;

insert into public.contacts(user_id,company_id,id,name,role,email,phone,linkedin,notes)
select c.user_id,case when c.record?'sharedOwnerId' then (c.record->>'sharedOwnerId')||':'||(c.record->>'sharedCompanyId') else c.user_id::text||':'||c.id end,
  coalesce(nullif(p->>'id',''),md5(p::text)),coalesce(nullif(p->>'name',''),'Unnamed contact'),coalesce(p->>'role',''),
  coalesce(p->>'email',''),coalesce(p->>'phone',''),coalesce(p->>'linkedin',''),coalesce(p->>'notes','')
from careerdesk_legacy.companies c join careerdesk_legacy.workspaces w on w.user_id=c.user_id and w.active_dataset=c.dataset_id
cross join lateral jsonb_array_elements(c.record->'contacts') p where coalesce(p->>'kind','contact')<>'reference'
on conflict(user_id,company_id,id) do nothing;
insert into public."references"(user_id,company_id,id,name,relationship,email,phone,linkedin,notes)
select c.user_id,case when c.record?'sharedOwnerId' then (c.record->>'sharedOwnerId')||':'||(c.record->>'sharedCompanyId') else c.user_id::text||':'||c.id end,
  coalesce(nullif(p->>'id',''),md5(p::text)),coalesce(nullif(p->>'name',''),'Unnamed reference'),coalesce(p->>'role',''),
  coalesce(p->>'email',''),coalesce(p->>'phone',''),coalesce(p->>'linkedin',''),coalesce(p->>'notes','')
from careerdesk_legacy.companies c join careerdesk_legacy.workspaces w on w.user_id=c.user_id and w.active_dataset=c.dataset_id
cross join lateral jsonb_array_elements(c.record->'contacts') p where p->>'kind'='reference'
on conflict(user_id,company_id,id) do nothing;

create function careerdesk_internal.application_json(a public.applications) returns jsonb
language sql immutable set search_path='' as $$
select jsonb_build_object('id',a.id::text,'role',a.role,'status',a.status,'priority',a.priority,
  'appliedDate',coalesce(a.applied_on::text,''),'followupDate',coalesce(a.followup_on::text,''),'followup',a.followup_action,
  'notes',a.notes,'extra',a.extra,'version',a.version::text,'createdAt',a.created_at::text,'updatedAt',a.updated_at::text);
$$;

create function careerdesk_internal.contacts_token(p_user uuid,p_company text) returns text
language sql stable set search_path='' as $$
select md5(coalesce(string_agg(kind||':'||id||':'||version::text,',' order by kind,id),'')) from(
  select 'contact' kind,id,version from public.contacts where user_id=p_user and company_id=p_company
  union all select 'reference',id,version from public."references" where user_id=p_user and company_id=p_company
) people;
$$;
create function careerdesk_internal.applications_token(p_user uuid,p_company text) returns text
language sql stable set search_path='' as $$
select md5(coalesce(string_agg(id::text||':'||version::text,',' order by id),''))
from public.applications where user_id=p_user and company_id=p_company;
$$;

create function public.directory_companies(p_after text default '',p_limit integer default 500)
returns table(id text,record jsonb) language sql stable security definer set search_path='' as $$
with page as materialized(
  select c.* from public.companies c where (select auth.uid()) is not null and c.id>coalesce(p_after,'')
    and(c.deleted_at is null or c.created_by=(select auth.uid())
      or exists(select 1 from public.applications a where a.company_id=c.id and a.user_id=(select auth.uid()))
      or exists(select 1 from public.contacts p where p.company_id=c.id and p.user_id=(select auth.uid()))
      or exists(select 1 from public."references" r where r.company_id=c.id and r.user_id=(select auth.uid()))
      or exists(select 1 from public.company_updates u where u.company_id=c.id and u.user_id=(select auth.uid())))
  order by c.id limit least(greatest(coalesce(p_limit,500),1),500)
)
select c.id,c.source_data
  ||jsonb_build_object('status','Not applied','priority','Normal','role','','notes','','followup','','appliedDate','','followupDate','','extra','{}'::jsonb)
  ||coalesce(apps.items->0,'{}'::jsonb)
  ||jsonb_build_object('id',c.id,'name',c.name,'website',c.website,'careers',c.careers_url,'email',c.public_email,'linkedin',c.linkedin_url,
    'city',c.city,'state',c.state,'country',c.country,'industry',c.industry,'ownerId',coalesce(c.created_by::text,''),'sourceId',c.id,
    'contributorName',coalesce(p.display_name,'Former member'),'companyVersion',c.version::text,'applicationId',coalesce(apps.items->0->>'id',''),
    'applicationVersion',coalesce(apps.items->0->>'version',''),'trackingId',case when apps.items is not null or people.items is not null or updates.items is not null then c.id else '' end,
    'contactsVersion',careerdesk_internal.contacts_token((select auth.uid()),c.id),'applicationsVersion',careerdesk_internal.applications_token((select auth.uid()),c.id),'contacts',coalesce(people.items,'[]'),
    'applications',coalesce(apps.items,'[]'),'updates',coalesce(updates.items,'[]'),'deletedAt',coalesce(c.deleted_at::text,''),
    'createdAt',c.created_at::text,'updatedAt',c.updated_at::text)
from page c left join public.profiles p on p.id=c.created_by
left join lateral(select jsonb_agg(careerdesk_internal.application_json(a) order by a.updated_at desc,a.id) items
  from public.applications a where a.user_id=(select auth.uid()) and a.company_id=c.id) apps on true
left join lateral(select jsonb_agg(person order by kind,pid) items from(
  select 'contact' kind,id pid,jsonb_build_object('id',id,'kind','contact','name',name,'role',role,'email',email,'phone',phone,'linkedin',linkedin,'notes',notes,'version',version::text) person
    from public.contacts where user_id=(select auth.uid()) and company_id=c.id
  union all select 'reference',id,jsonb_build_object('id',id,'kind','reference','name',name,'role',relationship,'email',email,'phone',phone,'linkedin',linkedin,'notes',notes,'version',version::text)
    from public."references" where user_id=(select auth.uid()) and company_id=c.id
) all_people) people on true
left join lateral(select jsonb_agg(jsonb_build_object('id',u.id::text,'kind',u.kind,'message',u.message,'createdAt',u.created_at::text,'persisted','true') order by u.created_at desc,u.id) items
  from public.company_updates u where u.user_id=(select auth.uid()) and u.company_id=c.id) updates on true
order by c.id;
$$;

create function public.directory_members(p_after uuid default null)
returns table(id uuid,display_name text,company_count bigint) language sql stable security definer set search_path='' as $$
select p.id,p.display_name,count(c.id) from public.profiles p
left join public.companies c on c.created_by=p.id and c.deleted_at is null
where p.id=(select auth.uid()) and(p_after is null or p.id>p_after)
group by p.id,p.display_name order by p.id limit 500;
$$;

create function careerdesk_internal.source_fields(p_record jsonb) returns jsonb
language sql immutable set search_path='' as $$
select coalesce(jsonb_object_agg(key,value),'{}') from jsonb_each(p_record)
where key=any(array['location','hiringCountries','size','employees','stage','companyStatus','hiring','remote','region',
  'technologies','profile','source','sourceUpdated','description','retrieved']) and jsonb_typeof(value)='string';
$$;

create function careerdesk_internal.save_bundle(p_record jsonb,p_user uuid,p_restore boolean default false) returns void
language plpgsql set search_path='' as $$
declare
  v_id text:=p_record->>'id';v_company public.companies;v_old_app public.applications;v_new_app public.applications;
  v_app jsonb;v_apps jsonb;v_app_id uuid;v_person jsonb;v_update jsonb;v_before text;v_after text;v_people jsonb;
begin
  if v_id is null or length(v_id) not between 1 and 300 or jsonb_typeof(p_record->'name')<>'string' or nullif(trim(p_record->>'name'),'') is null then raise exception 'Invalid company record';end if;
  -- Serialize a user's private edits for this company without a state table.
  perform pg_advisory_xact_lock(hashtextextended(p_user::text||':'||v_id,0));
  select * into v_company from public.companies where id=v_id;
  if not found then
    insert into public.companies(id,created_by,name,website,careers_url,public_email,linkedin_url,city,state,country,industry,source_data)
    values(v_id,p_user,trim(p_record->>'name'),coalesce(p_record->>'website',''),coalesce(p_record->>'careers',''),coalesce(p_record->>'email',''),
      coalesce(p_record->>'linkedin',''),coalesce(p_record->>'city',''),coalesce(p_record->>'state',''),coalesce(p_record->>'country',''),
      coalesce(p_record->>'industry',''),careerdesk_internal.source_fields(p_record)) on conflict(id) do nothing;
    select * into v_company from public.companies where id=v_id;
  end if;
  if v_company.created_by=p_user then
    select * into v_company from public.companies where id=v_id for update;
    if not p_restore and nullif(p_record->>'companyVersion','') is not null and (p_record->>'companyVersion')::bigint<>v_company.version then raise exception 'DATA_CONFLICT';end if;
    update public.companies set name=trim(p_record->>'name'),website=coalesce(p_record->>'website',''),careers_url=coalesce(p_record->>'careers',''),
      public_email=coalesce(p_record->>'email',''),linkedin_url=coalesce(p_record->>'linkedin',''),city=coalesce(p_record->>'city',''),
      state=coalesce(p_record->>'state',''),country=coalesce(p_record->>'country',''),industry=coalesce(p_record->>'industry',''),
      source_data=careerdesk_internal.source_fields(p_record),deleted_at=case when p_restore or p_record->>'restoreCompany'='true' then null else deleted_at end,updated_at=clock_timestamp(),version=version+1
    where id=v_id and (name,website,careers_url,public_email,linkedin_url,city,state,country,industry,source_data,deleted_at)
      is distinct from(trim(p_record->>'name'),coalesce(p_record->>'website',''),coalesce(p_record->>'careers',''),coalesce(p_record->>'email',''),
      coalesce(p_record->>'linkedin',''),coalesce(p_record->>'city',''),coalesce(p_record->>'state',''),coalesce(p_record->>'country',''),
      coalesce(p_record->>'industry',''),careerdesk_internal.source_fields(p_record),case when p_restore or p_record->>'restoreCompany'='true' then null else v_company.deleted_at end);
  end if;

  if not p_restore and nullif(p_record->>'applicationsVersion','') is not null
    and p_record->>'applicationsVersion'<>careerdesk_internal.applications_token(p_user,v_id) then raise exception 'DATA_CONFLICT';end if;
  v_apps:=p_record->'applications';
  if v_apps is null then
    v_apps:=jsonb_build_array(p_record||jsonb_build_object('id',coalesce(nullif(p_record->>'applicationId',''),''),'version',coalesce(p_record->>'applicationVersion','')));
  end if;
  if jsonb_typeof(v_apps)<>'array' then raise exception 'Invalid applications';end if;
  for v_app in select value from jsonb_array_elements(v_apps) order by value->>'id' loop
    if nullif(v_app->>'id','') is null then
      select id into v_app_id from public.applications where user_id=p_user and company_id=v_id order by updated_at desc,id limit 1;
      v_app_id:=coalesce(v_app_id,md5(p_user::text||':'||v_id||':primary')::uuid);
    else v_app_id:=careerdesk_internal.uuid_or_hash(v_app->>'id');end if;
    select * into v_old_app from public.applications where user_id=p_user and id=v_app_id for update;
    if found then
      if v_old_app.company_id<>v_id then raise exception 'Application belongs to a different company';end if;
      if not p_restore and nullif(v_app->>'version','') is not null and (v_app->>'version')::bigint<>v_old_app.version then raise exception 'DATA_CONFLICT';end if;
    elsif not p_restore and nullif(v_app->>'version','') is not null then raise exception 'DATA_CONFLICT';end if;
    if jsonb_typeof(coalesce(v_app->'extra','{}'))<>'object' then raise exception 'Invalid personal extra fields';end if;
    insert into public.applications(user_id,id,company_id,role,status,priority,applied_on,followup_on,followup_action,notes,extra)
    values(p_user,v_app_id,v_id,coalesce(v_app->>'role',''),coalesce(nullif(v_app->>'status',''),'Not applied'),coalesce(nullif(v_app->>'priority',''),'Normal'),
      careerdesk_internal.safe_date(v_app->>'appliedDate'),careerdesk_internal.safe_date(v_app->>'followupDate'),coalesce(v_app->>'followup',''),
      coalesce(v_app->>'notes',''),coalesce(v_app->'extra','{}'))
    on conflict(user_id,id) do update set role=excluded.role,status=excluded.status,priority=excluded.priority,applied_on=excluded.applied_on,
      followup_on=excluded.followup_on,followup_action=excluded.followup_action,notes=excluded.notes,extra=excluded.extra,
      version=applications.version+1,updated_at=clock_timestamp()
    where(applications.role,applications.status,applications.priority,applications.applied_on,applications.followup_on,applications.followup_action,applications.notes,applications.extra)
      is distinct from(excluded.role,excluded.status,excluded.priority,excluded.applied_on,excluded.followup_on,excluded.followup_action,excluded.notes,excluded.extra);
    select * into v_new_app from public.applications where user_id=p_user and id=v_app_id;
    if v_old_app.id is null or v_old_app.status is distinct from v_new_app.status then
      insert into public.company_updates(user_id,id,company_id,kind,message)
      values(p_user,md5(p_user::text||v_app_id::text||':'||v_new_app.version::text||':status')::uuid,v_id,'application',
        coalesce(nullif(v_new_app.role,''),'Application')||': '||v_new_app.status) on conflict(user_id,id) do nothing;
    end if;
  end loop;

  if p_record?'contacts' then
    v_people:=p_record->'contacts';if jsonb_typeof(v_people)<>'array' then raise exception 'Invalid contacts';end if;
    v_before:=careerdesk_internal.contacts_token(p_user,v_id);
    if not p_restore and nullif(p_record->>'contactsVersion','') is not null and p_record->>'contactsVersion'<>v_before then raise exception 'DATA_CONFLICT';end if;
    for v_person in select value from jsonb_array_elements(v_people) loop
      if coalesce(v_person->>'kind','contact')='reference' then
        insert into public."references"(user_id,company_id,id,name,relationship,email,phone,linkedin,notes)
        values(p_user,v_id,v_person->>'id',v_person->>'name',coalesce(v_person->>'role',''),coalesce(v_person->>'email',''),coalesce(v_person->>'phone',''),coalesce(v_person->>'linkedin',''),coalesce(v_person->>'notes',''))
        on conflict(user_id,company_id,id) do update set name=excluded.name,relationship=excluded.relationship,email=excluded.email,phone=excluded.phone,linkedin=excluded.linkedin,notes=excluded.notes,
          version="references".version+1,updated_at=clock_timestamp()
        where("references".name,"references".relationship,"references".email,"references".phone,"references".linkedin,"references".notes)
          is distinct from(excluded.name,excluded.relationship,excluded.email,excluded.phone,excluded.linkedin,excluded.notes);
      else
        insert into public.contacts(user_id,company_id,id,name,role,email,phone,linkedin,notes)
        values(p_user,v_id,v_person->>'id',v_person->>'name',coalesce(v_person->>'role',''),coalesce(v_person->>'email',''),coalesce(v_person->>'phone',''),coalesce(v_person->>'linkedin',''),coalesce(v_person->>'notes',''))
        on conflict(user_id,company_id,id) do update set name=excluded.name,role=excluded.role,email=excluded.email,phone=excluded.phone,linkedin=excluded.linkedin,notes=excluded.notes,
          version=contacts.version+1,updated_at=clock_timestamp()
        where(contacts.name,contacts.role,contacts.email,contacts.phone,contacts.linkedin,contacts.notes)
          is distinct from(excluded.name,excluded.role,excluded.email,excluded.phone,excluded.linkedin,excluded.notes);
      end if;
    end loop;
    -- Ordinary edits can remove entries after checking the complete list token.
    -- Restore only merges: a partial backup can never erase current contacts.
    if not p_restore and p_record?'contactsVersion' then
      delete from public.contacts where user_id=p_user and company_id=v_id and id not in(
        select value->>'id' from jsonb_array_elements(v_people) where coalesce(value->>'kind','contact')<>'reference');
      delete from public."references" where user_id=p_user and company_id=v_id and id not in(
        select value->>'id' from jsonb_array_elements(v_people) where value->>'kind'='reference');
    end if;
    v_after:=careerdesk_internal.contacts_token(p_user,v_id);
    if v_before<>v_after then
      insert into public.company_updates(user_id,company_id,kind,message) values(p_user,v_id,'contacts','Updated private contacts and references');
    end if;
  end if;
  for v_update in select value from jsonb_array_elements(coalesce(p_record->'updates','[]')) loop
    insert into public.company_updates(user_id,id,company_id,kind,message)
    values(p_user,careerdesk_internal.uuid_or_hash(v_update->>'id'),v_id,coalesce(v_update->>'kind','note'),v_update->>'message')
    on conflict(user_id,id) do nothing;
  end loop;
end; $$;

create function public.save_company_record(p_record jsonb,p_user_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null or p_user_id is distinct from auth.uid() then raise exception 'Authentication required' using errcode='42501';end if;
  if octet_length(p_record::text)>1048576 then raise exception 'Company record exceeds 1 MB';end if;
  perform careerdesk_internal.save_bundle(p_record,p_user_id,false);
end; $$;
create function public.delete_company_record(p_id text,p_version bigint,p_user_id uuid) returns void
language plpgsql security definer set search_path='' as $$
declare v_company public.companies;
begin
  if auth.uid() is null or p_user_id is distinct from auth.uid() then raise exception 'Authentication required' using errcode='42501';end if;
  select * into v_company from public.companies where id=p_id for update;
  if not found or v_company.created_by is distinct from auth.uid() then raise exception 'Only the creator can update or remove this company' using errcode='42501';end if;
  if p_version is distinct from v_company.version then raise exception 'DATA_CONFLICT';end if;
  update public.companies set deleted_at=clock_timestamp(),updated_at=clock_timestamp(),version=version+1 where id=p_id;
end; $$;
create function public.delete_application(p_id uuid,p_version bigint,p_user_id uuid) returns void
language plpgsql security definer set search_path='' as $$
declare v_app public.applications;
begin
  if auth.uid() is null or p_user_id is distinct from auth.uid() then raise exception 'Authentication required' using errcode='42501';end if;
  select * into v_app from public.applications where user_id=auth.uid() and id=p_id for update;
  if not found then raise exception 'Application not found' using errcode='42501';end if;
  if p_version is distinct from v_app.version then raise exception 'DATA_CONFLICT';end if;
  delete from public.applications where user_id=auth.uid() and id=p_id;
  insert into public.company_updates(user_id,company_id,kind,message) values(auth.uid(),v_app.company_id,'application','Removed application: '||coalesce(nullif(v_app.role,''),v_app.status));
end; $$;

create function public.begin_import(p_upload_id uuid,p_total_rows integer,p_mode text,p_user_id uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare v_job public.imports;
begin
  if auth.uid() is null or p_user_id is distinct from auth.uid() then raise exception 'Authentication required' using errcode='42501';end if;
  insert into public.imports(id,user_id,total_rows,mode) values(p_upload_id,p_user_id,p_total_rows,p_mode) on conflict(id) do nothing;
  select * into v_job from public.imports where id=p_upload_id;
  if v_job.user_id is distinct from auth.uid() then raise exception 'Import not found' using errcode='42501';end if;
  if v_job.total_rows<>p_total_rows or v_job.mode<>p_mode or v_job.status<>'running' or v_job.expires_at<now() then raise exception 'Invalid or expired import';end if;
  return p_upload_id;
end; $$;
create function public.append_import_batch(p_upload_id uuid,p_batch_id uuid,p_rows jsonb,p_user_id uuid) returns integer
language plpgsql security definer set search_path='' as $$
declare v_job public.imports;v_receipt public.import_batches;v_row jsonb;v_count integer;v_hash text;
begin
  if auth.uid() is null or p_user_id is distinct from auth.uid() then raise exception 'Authentication required' using errcode='42501';end if;
  if p_rows is null or jsonb_typeof(p_rows)<>'array' then raise exception 'Expected company records';end if;
  v_count:=jsonb_array_length(p_rows);if v_count<1 or v_count>200 or octet_length(p_rows::text)>1048576 then raise exception 'Import batch is too large';end if;
  select * into v_job from public.imports where id=p_upload_id and user_id=auth.uid() for update;
  if not found then raise exception 'Import not found' using errcode='42501';end if;
  v_hash:=md5(p_rows::text);
  select * into v_receipt from public.import_batches where import_id=p_upload_id and batch_id=p_batch_id;
  if found then
    if v_receipt.payload_hash<>v_hash then raise exception 'Import batch was changed';end if;
    return v_job.processed_rows;
  end if;
  if v_job.status<>'running' or v_job.expires_at<now() then raise exception 'Invalid or expired import';end if;
  if v_job.processed_rows+v_count>v_job.total_rows then raise exception 'Too many import records';end if;
  if(select count(distinct value->>'id') from jsonb_array_elements(p_rows))<>v_count then raise exception 'Duplicate company IDs in batch';end if;
  for v_row in select value from jsonb_array_elements(p_rows) order by value->>'id' loop
    perform careerdesk_internal.save_bundle(v_row,auth.uid(),v_job.mode='restore');
  end loop;
  insert into public.import_batches(import_id,batch_id,payload_hash,row_count) values(p_upload_id,p_batch_id,v_hash,v_count);
  update public.imports set processed_rows=processed_rows+v_count where id=p_upload_id returning processed_rows into v_count;
  return v_count;
end; $$;
create function public.complete_import(p_upload_id uuid,p_user_id uuid) returns integer
language plpgsql security definer set search_path='' as $$
declare v_job public.imports;
begin
  if auth.uid() is null or p_user_id is distinct from auth.uid() then raise exception 'Authentication required' using errcode='42501';end if;
  select * into v_job from public.imports where id=p_upload_id and user_id=auth.uid() for update;
  if not found then raise exception 'Import not found' using errcode='42501';end if;
  if v_job.status='completed' then return v_job.processed_rows;end if;
  if v_job.status<>'running' or v_job.processed_rows<>v_job.total_rows or v_job.expires_at<now() then raise exception 'Import is incomplete or expired';end if;
  update public.imports set status='completed' where id=p_upload_id;return v_job.processed_rows;
end; $$;
create function public.cancel_import(p_upload_id uuid,p_user_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null or p_user_id is distinct from auth.uid() then raise exception 'Authentication required' using errcode='42501';end if;
  update public.imports set status='cancelled' where id=p_upload_id and user_id=auth.uid() and status='running';
end; $$;

-- Email is synchronized from Auth; it cannot be changed with this profile RPC.
create function public.update_profile(p_name text,p_phone text,p_avatar_path text,p_user_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null or p_user_id is distinct from auth.uid() then raise exception 'Authentication required' using errcode='42501';end if;
  if length(trim(coalesce(p_name,''))) not between 1 and 100 or length(coalesce(p_phone,''))>40 then raise exception 'Invalid name or phone';end if;
  if coalesce(p_avatar_path,'')<>'' then
    if split_part(p_avatar_path,'/',1)<>auth.uid()::text or not exists(select 1 from storage.objects where bucket_id='profile-pictures' and name=p_avatar_path) then
      raise exception 'Profile picture must be an uploaded image in your own folder' using errcode='42501';end if;
  end if;
  update public.profiles set display_name=trim(p_name),phone=coalesce(p_phone,''),avatar_path=coalesce(p_avatar_path,''),updated_at=clock_timestamp() where id=auth.uid();
end; $$;

revoke all on all functions in schema careerdesk_internal from public,anon,authenticated;
revoke all on function public.directory_companies(text,integer),public.directory_members(uuid),public.save_company_record(jsonb,uuid),
  public.delete_company_record(text,bigint,uuid),public.delete_application(uuid,bigint,uuid),public.begin_import(uuid,integer,text,uuid),
  public.append_import_batch(uuid,uuid,jsonb,uuid),public.complete_import(uuid,uuid),public.cancel_import(uuid,uuid),public.update_profile(text,text,text,uuid) from public,anon;
grant execute on function public.directory_companies(text,integer),public.directory_members(uuid),public.save_company_record(jsonb,uuid),
  public.delete_company_record(text,bigint,uuid),public.delete_application(uuid,bigint,uuid),public.begin_import(uuid,integer,text,uuid),
  public.append_import_batch(uuid,uuid,jsonb,uuid),public.complete_import(uuid,uuid),public.cancel_import(uuid,uuid),public.update_profile(text,text,text,uuid) to authenticated;
revoke all on function public.sync_user_profile() from public,anon,authenticated;

do $$ declare v_table text;begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') then
    foreach v_table in array array['companies','applications','contacts','references','company_updates','profiles'] loop
      execute format('alter publication supabase_realtime add table public.%I',v_table);
    end loop;
  end if;
end; $$;
notify pgrst,'reload schema';
