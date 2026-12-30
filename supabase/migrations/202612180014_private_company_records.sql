-- Companies are private aggregates. Keep the old tables in a restricted archive
-- so the data conversion can be audited without retaining a second live model.
begin;
lock table public.companies,public.applications,public.contacts,public."references" in access exclusive mode;
alter table public.companies
  add column contacts jsonb not null default '[]' check(jsonb_typeof(contacts)='array'),
  add column "references" jsonb not null default '[]' check(jsonb_typeof("references")='array'),
  add column applications jsonb not null default '[]' check(jsonb_typeof(applications)='array'),
  add column application_status text not null default 'Not applied';

-- A member who tracked another member's company receives a private copy with
-- only their own history. Untouched shared companies are no longer visible.
create temporary table private_company_map on commit drop as
select distinct user_id,company_id,gen_random_uuid()::text new_id from (
  select user_id,company_id from public.applications
  union select user_id,company_id from public.contacts
  union select user_id,company_id from public."references"
) tracked join public.companies c on c.id=tracked.company_id
where c.created_by is distinct from tracked.user_id;
-- Disable the actor audit only while assigning ownership to migrated copies.
alter table public.companies disable trigger company_audit;
insert into public.companies(id,created_by,updated_by,name,website,careers_url,public_email,linkedin_url,city,state,country,industry,source_data,category_id,address,career_emails,is_verified,created_at,updated_at,deleted_at)
select m.new_id,m.user_id,m.user_id,c.name,c.website,c.careers_url,c.public_email,c.linkedin_url,c.city,c.state,c.country,c.industry,c.source_data,c.category_id,c.address,c.career_emails,c.is_verified,c.created_at,c.updated_at,c.deleted_at
from private_company_map m join public.companies c on c.id=m.company_id;
alter table public.companies enable trigger company_audit;

update public.companies c set
 applications=coalesce((select jsonb_agg(careerdesk_internal.application_json(a) order by a.updated_at desc,a.id)
   from public.applications a where a.user_id=c.created_by and a.company_id=coalesce(m.company_id,c.id)),'[]'),
 contacts=coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'kind',p.connection_type,'name',p.name,'role',p.role,'email',p.email,'phone',p.phone,'linkedin',p.linkedin,'notes',p.notes,'version',p.version::text) order by p.id)
   from public.contacts p where p.user_id=c.created_by and p.company_id=coalesce(m.company_id,c.id)),'[]'),
 "references"=coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'kind','reference','name',r.name,'role',r.relationship,'email',r.email,'phone',r.phone,'linkedin',r.linkedin,'notes',r.notes,'version',r.version::text) order by r.id)
   from public."references" r where r.user_id=c.created_by and r.company_id=coalesce(m.company_id,c.id)),'[]')
from (select co.id,mapping.company_id from public.companies co left join private_company_map mapping on mapping.new_id=co.id) m where m.id=c.id;
update public.companies set application_status=coalesce(applications->0->>'status','Not applied');
create index companies_application_ids on public.companies using gin(applications jsonb_path_ops);

drop policy shared_company_read on public.companies;
create policy company_owner on public.companies for select to authenticated using(created_by=(select auth.uid()));

create or replace function careerdesk_internal.contacts_token(p_user uuid,p_company text) returns text
language sql stable set search_path='' as $$
select md5((contacts||"references")::text) from public.companies where id=p_company and created_by=p_user;
$$;
create or replace function careerdesk_internal.applications_token(p_user uuid,p_company text) returns text
language sql stable set search_path='' as $$
select md5(applications::text) from public.companies where id=p_company and created_by=p_user;
$$;

create or replace function careerdesk_internal.directory_record(p_company public.companies)
returns jsonb language sql stable security definer set search_path='' as $$
select c.source_data
 ||jsonb_build_object('status',c.application_status,'priority','Normal','role','','notes','','followup','','appliedDate','','followupDate','','extra','{}'::jsonb,'methods','[]'::jsonb)
 ||coalesce(c.applications->0,'{}'::jsonb)
 ||jsonb_build_object('id',c.id,'name',c.name,'website',c.website,'careers',c.careers_url,'email',c.public_email,'linkedin',c.linkedin_url,'address',c.address,'careerEmails',array_to_string(c.career_emails,E'\n'),'isVerified',c.is_verified::text,
 'city',c.city,'state',c.state,'country',c.country,'industry',c.industry,'category_id',coalesce(c.category_id::text,''),'category',coalesce(cat.name,''),'createdBy',coalesce(c.created_by::text,''),'updatedBy',coalesce(c.updated_by::text,''),'ownerId',coalesce(c.created_by::text,''),'sourceId',c.id,
 'contributorName',coalesce(p.display_name,''),'companyVersion',c.version::text,'applicationId',coalesce(c.applications->0->>'id',''),'applicationVersion',coalesce(c.applications->0->>'version',''),'trackingId',c.id,
 'contactsVersion',md5((c.contacts||c."references")::text),'applicationsVersion',md5(c.applications::text),'contacts',c.contacts||c."references",'applications',c.applications,'deletedAt',coalesce(c.deleted_at::text,''),'createdAt',c.created_at::text,'updatedAt',c.updated_at::text)
from (select p_company.*) c left join public.company_categories cat on cat.id=c.category_id left join public.profiles p on p.id=c.created_by
where c.created_by=(select auth.uid());
$$;

create or replace function public.directory_companies(p_after text default '',p_limit integer default 500)
returns table(id text,record jsonb) language sql stable security definer set search_path='' as $$
select c.id,careerdesk_internal.directory_record(c) from public.companies c
where c.created_by=(select auth.uid()) and c.id>coalesce(p_after,'')
order by c.id limit least(greatest(coalesce(p_limit,500),1),500);
$$;

create or replace function careerdesk_internal.directory_matches(p_query jsonb)
returns table(id text) language sql stable security definer set search_path='' as $$
select c.id from public.companies c
where c.created_by=(select auth.uid())
and (c.deleted_at is null or p_query->>'scope' in('personal','tracked'))
and (p_query->>'scope' is distinct from 'tracked' or jsonb_array_length(c.applications)>0 or jsonb_array_length(c.contacts||c."references")>0)
and (not(p_query?'ids') or c.id in(select jsonb_array_elements_text(p_query->'ids')))
and (coalesce(p_query->>'country','')='' or c.country=p_query->>'country')
and (coalesce(p_query->>'category_id','')='' or c.category_id::text=p_query->>'category_id')
and (coalesce(p_query->>'status','')='' or c.application_status=p_query->>'status')
and (coalesce(p_query->>'priority','')='' or coalesce(c.applications->0->>'priority','Normal')=p_query->>'priority')
and (not coalesce((p_query->>'due')::boolean,false) or
 (careerdesk_internal.safe_date(c.applications->0->>'followupDate')<=coalesce(nullif(p_query->>'today','')::date,current_date) and c.application_status not in('Rejected','Withdrawn','Offer')))
and (not coalesce((p_query->>'hasContacts')::boolean,false) or jsonb_array_length(c.contacts||c."references")>0)
and (coalesce(trim(p_query->>'search'),'')='' or
 strpos(lower(concat_ws(' ',c.name,c.country,c.city,c.industry,c.source_data->>'technologies',c.website,c.applications->0->>'role',c.applications->0->>'notes')),lower(trim(p_query->>'search')))>0 or
 exists(select 1 from jsonb_array_elements(c.contacts||c."references") p where strpos(lower(concat_ws(' ',p->>'name',p->>'email',p->>'role')),lower(trim(p_query->>'search')))>0));
$$;

create or replace function public.directory_page(p_query jsonb default '{}',p_page integer default 1,p_page_size integer default 50)
returns jsonb language sql stable security definer set search_path='' as $$
with matches as materialized(select id from careerdesk_internal.directory_matches(p_query)),
page as (select c.id,row_number() over(order by
 case when p_query->>'sort'='updated' then c.updated_at end desc nulls last,
 case when p_query->>'sort'='followup' then careerdesk_internal.safe_date(c.applications->0->>'followupDate') end asc nulls last,lower(c.name),c.id) ordinal
 from matches m join public.companies c on c.id=m.id order by ordinal
 limit least(greatest(coalesce(p_page_size,50),1),500)
 offset (greatest(coalesce(p_page,1),1)::bigint-1)*least(greatest(coalesce(p_page_size,50),1),500))
select jsonb_build_object('total',(select count(*) from matches),'rows',coalesce((select jsonb_agg(careerdesk_internal.directory_record(c) order by p.ordinal) from page p join public.companies c on c.id=p.id),'[]'));
$$;

create or replace function public.directory_summary(p_today date default current_date)
returns jsonb language sql stable security definer set search_path='' as $$
with mine as materialized(select * from public.companies where created_by=(select auth.uid()) and deleted_at is null),
apps as materialized(select c.id company_id,a from mine c cross join lateral jsonb_array_elements(c.applications) a),
due as materialized(select * from apps where careerdesk_internal.safe_date(a->>'followupDate')<=p_today and a->>'status' not in('Rejected','Withdrawn','Offer')),
countries as (select country,count(*) n from mine where country<>'' group by country)
select jsonb_build_object('companyCount',(select count(*) from mine),'applicationCount',(select count(*) from apps),
 'statusCounts',coalesce((select jsonb_object_agg(status,n) from(select a->>'status' status,count(*) n from apps group by a->>'status') s),'{}'),
 'contactCount',(select coalesce(sum(jsonb_array_length(contacts)),0) from mine),'referenceCount',(select coalesce(sum(jsonb_array_length("references")),0) from mine),
 'dueCount',(select count(*) from due),'dueRows',coalesce((select jsonb_agg(careerdesk_internal.directory_record(c)||d.a||jsonb_build_object('id',c.id,'applicationId',d.a->>'id','applicationVersion',d.a->>'version') order by d.a->>'followupDate',d.a->>'id') from(select * from due order by a->>'followupDate',a->>'id' limit 5) d join mine c on c.id=d.company_id),'[]'),
 'countries',coalesce((select jsonb_agg(country order by country) from countries),'[]'),
 'countryTotals',coalesce((select jsonb_agg(jsonb_build_array(country,n) order by n desc,country) from(select * from countries order by n desc,country limit 5) t),'[]'))
where (select auth.uid()) is not null;
$$;

create or replace function careerdesk_internal.save_bundle(p_record jsonb,p_user uuid,p_restore boolean default false) returns void
language plpgsql set search_path='' as $$
declare
 v_id text:=p_record->>'id';c public.companies;a jsonb;old_app jsonb;apps jsonb;people jsonb;person jsonb;app_id text;status_id bigint;
begin
 if auth.uid() is null or p_user is distinct from auth.uid() then raise exception 'Authentication required' using errcode='42501';end if;
 if v_id is null or length(v_id) not between 1 and 300 or jsonb_typeof(p_record->'name') is distinct from 'string' or nullif(trim(p_record->>'name'),'') is null then raise exception 'Invalid company record';end if;
 perform pg_advisory_xact_lock(hashtextextended(v_id,0));
 select * into c from public.companies where id=v_id for update;
 if found then
   if c.created_by is distinct from p_user then raise exception 'Only the creator can update this company' using errcode='42501';end if;
   if not p_restore and nullif(p_record->>'companyVersion','') is not null and (p_record->>'companyVersion')::bigint<>c.version then raise exception 'DATA_CONFLICT';end if;
 else
   insert into public.companies(id,created_by,name) values(v_id,p_user,trim(p_record->>'name')) returning * into c;
 end if;
 if not p_restore and (
   (nullif(p_record->>'applicationsVersion','') is not null and p_record->>'applicationsVersion'<>md5(c.applications::text)) or
   (nullif(p_record->>'contactsVersion','') is not null and p_record->>'contactsVersion'<>md5((c.contacts||c."references")::text))
 ) then raise exception 'DATA_CONFLICT';end if;

 apps:=c.applications;
 if p_record?'applications' and jsonb_typeof(p_record->'applications') is distinct from 'array' then raise exception 'Invalid applications';end if;
 if exists(select 1 from jsonb_array_elements(p_record->'applications') item where nullif(item->>'id','') is not null group by item->>'id' having count(*)>1) then raise exception 'Duplicate application IDs';end if;
 for a in select value from jsonb_array_elements(coalesce(p_record->'applications',jsonb_build_array(p_record||jsonb_build_object('id',coalesce(p_record->>'applicationId',''),'version',coalesce(p_record->>'applicationVersion',''))))) loop
   if jsonb_typeof(a) is distinct from 'object' then raise exception 'Invalid application';end if;
   app_id:=careerdesk_internal.uuid_or_hash(coalesce(nullif(a->>'id',''),c.applications->0->>'id',gen_random_uuid()::text))::text;
   perform pg_advisory_xact_lock(hashtextextended(p_user::text||':application:'||app_id,0));
   if exists(select 1 from public.companies other where other.created_by=p_user and other.id<>v_id and other.applications @> jsonb_build_array(jsonb_build_object('id',app_id))) then raise exception 'Application belongs to a different company';end if;
   select value into old_app from jsonb_array_elements(apps) where value->>'id'=app_id;
   if not p_restore and nullif(a->>'version','') is not null and a->>'version' is distinct from old_app->>'version' then raise exception 'DATA_CONFLICT';end if;
   if jsonb_typeof(coalesce(a->'extra','{}')) is distinct from 'object' then raise exception 'Invalid personal extra fields';end if;
   if exists(select 1 from jsonb_each(coalesce(a->'extra','{}')) field where jsonb_typeof(field.value)<>'string') then raise exception 'Invalid personal extra fields';end if;
   if coalesce(a->>'priority','Normal') not in('Normal','High','Low') then raise exception 'Invalid priority';end if;
   status_id:=careerdesk_internal.resolve_application_status(a);
   a:=jsonb_build_object('id',app_id,'version',(coalesce((old_app->>'version')::bigint,0)+1)::text,
     'status',(select name from public.application_statuses where id=status_id),'application_status_id',status_id::text,
     'role',coalesce(a->>'role',''),'priority',coalesce(a->>'priority','Normal'),'notes',coalesce(a->>'notes',''),'followup',coalesce(a->>'followup',''),
     'appliedDate',coalesce(careerdesk_internal.safe_date(a->>'appliedDate')::text,''),'followupDate',coalesce(careerdesk_internal.safe_date(a->>'followupDate')::text,''),
     'extra',coalesce(a->'extra','{}'),'methods',careerdesk_internal.application_methods(coalesce(a->'methods',old_app->'methods','[]')),
     'createdAt',coalesce(old_app->>'createdAt',clock_timestamp()::text),'createdBy',p_user::text,'updatedAt',clock_timestamp()::text,'updatedBy',p_user::text);
   -- Saving company details must not change which application is current.
   if old_app is not null and a-array['version','createdAt','createdBy','updatedAt','updatedBy'] = old_app-array['version','createdAt','createdBy','updatedAt','updatedBy'] then a:=old_app;end if;
   select coalesce(jsonb_agg(value),'[]') into apps from jsonb_array_elements(apps) where value->>'id'<>app_id;
   apps:=jsonb_build_array(a)||apps;
 end loop;
 select coalesce(jsonb_agg(value order by value->>'updatedAt' desc,value->>'id'),'[]') into apps from jsonb_array_elements(apps);
 -- Preserve existing entries during restores and imports; a versioned editor
 -- supplies the complete people list and can intentionally remove entries.
 people:=c.contacts||c."references";
 if p_record?'contacts' then
   if jsonb_typeof(p_record->'contacts') is distinct from 'array' then raise exception 'Invalid contacts';end if;
   if not p_restore and p_record?'contactsVersion' then people:='[]';end if;
   for person in select value from jsonb_array_elements(p_record->'contacts') loop
     if jsonb_typeof(person) is distinct from 'object' or nullif(trim(person->>'name'),'') is null or length(coalesce(person->>'id','')) not between 1 and 200 or coalesce(person->>'kind','contact') not in('contact','linkedin','reference')
       or exists(select 1 from jsonb_each(person) field where jsonb_typeof(field.value)<>'string') then raise exception 'Invalid contact or reference';end if;
     person:=person||jsonb_build_object('kind',coalesce(person->>'kind','contact'));
     select coalesce(jsonb_agg(value),'[]') into people from jsonb_array_elements(people) where (value->>'id',value->>'kind'='reference') is distinct from (person->>'id',person->>'kind'='reference');
     people:=people||jsonb_build_array(person);
   end loop;
 end if;
 if p_record->>'verificationRequested'='true' and not exists(select 1 from public.profiles p join public.roles r on r.id=p.role_id where p.id=p_user and lower(trim(r.name))='admin') then raise exception 'Only administrators can verify companies' using errcode='42501';end if;
 update public.companies set name=trim(p_record->>'name'),website=coalesce(p_record->>'website',''),careers_url=coalesce(p_record->>'careers',''),public_email=coalesce(p_record->>'email',''),linkedin_url=coalesce(p_record->>'linkedin',''),
   city=coalesce(p_record->>'city',''),state=coalesce(p_record->>'state',''),country=coalesce(p_record->>'country',''),industry=coalesce(p_record->>'industry',''),
   address=coalesce(p_record->>'address',c.address),career_emails=case when p_record?'careerEmails' then careerdesk_internal.parse_career_emails(p_record->>'careerEmails') else c.career_emails end,
   category_id=case when p_record?'category_id' or p_record?'category' then careerdesk_internal.resolve_category(p_record) else c.category_id end,
   source_data=careerdesk_internal.source_fields(p_record),applications=apps,application_status=coalesce(apps->0->>'status','Not applied'),
   contacts=coalesce((select jsonb_agg(value) from jsonb_array_elements(people) where value->>'kind'<>'reference'),'[]'),
   "references"=coalesce((select jsonb_agg(value) from jsonb_array_elements(people) where value->>'kind'='reference'),'[]'),
   deleted_at=case when p_restore or p_record->>'restoreCompany'='true' then null else c.deleted_at end,
   is_verified=case when p_record->>'verificationRequested'='true' then coalesce((p_record->>'isVerified')::boolean,false) else c.is_verified end
 where id=v_id;
end;
$$;

create or replace function public.delete_application(p_id uuid,p_version bigint,p_user_id uuid) returns void
language plpgsql security definer set search_path='' as $$
declare c public.companies;a jsonb;apps jsonb;
begin
 if auth.uid() is null or p_user_id is distinct from auth.uid() then raise exception 'Authentication required' using errcode='42501';end if;
 select * into c from public.companies co where co.created_by=auth.uid() and exists(select 1 from jsonb_array_elements(co.applications) item where item->>'id'=p_id::text) for update;
 if not found then raise exception 'Application not found' using errcode='42501';end if;
 select value into a from jsonb_array_elements(c.applications) where value->>'id'=p_id::text;
 if p_version is distinct from (a->>'version')::bigint then raise exception 'DATA_CONFLICT';end if;
 select coalesce(jsonb_agg(value order by ordinal),'[]') into apps from jsonb_array_elements(c.applications) with ordinality item(value,ordinal) where value->>'id'<>p_id::text;
 update public.companies set applications=apps,application_status=coalesce(apps->0->>'status','Not applied') where id=c.id;
end;
$$;

create schema careerdesk_company_archive;
revoke all on schema careerdesk_company_archive from public,anon,authenticated;
-- Retired tables stay outside the exposed API and realtime publication.
do $$declare t text;begin
 for t in select unnest(array['applications','contacts','references']) loop
   if exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
     execute format('alter publication supabase_realtime drop table public.%I',t);
   end if;
   execute format('revoke all on public.%I from public,anon,authenticated',t);
   execute format('alter table public.%I set schema careerdesk_company_archive',t);
 end loop;
end$$;
revoke all on all functions in schema careerdesk_internal from public,anon,authenticated;
notify pgrst,'reload schema';
commit;
