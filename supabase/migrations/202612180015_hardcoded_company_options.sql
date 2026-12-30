-- Fixed application dropdowns; no live status/category lookup tables.
begin;
lock table public.companies in access exclusive mode;

create function careerdesk_internal.application_status_options()
returns table(id bigint,name text) language sql immutable set search_path='' as $$
values (1::bigint,'Not applied'),(2,'Shortlisted'),(3,'Applied'),(4,'In progress'),(5,'Interview'),(6,'Offer'),(7,'Rejected'),(8,'Withdrawn');
$$;
create function careerdesk_internal.company_category_options()
returns table(id bigint,name text) language sql immutable set search_path='' as $$
values (1::bigint,'Information Technology'),(2,'Pharmacy'),(3,'Mechanical');
$$;

-- Preserve existing labels directly on the company before removing the tables.
alter table public.companies add column category text not null default '';
update public.companies c set category=cat.name from public.company_categories cat where cat.id=c.category_id;
-- Remove only foreign keys to the two retired lookup tables, including the
-- historical application FK retained in the recovery archive.
do $$declare fk record;begin
 for fk in select conrelid::regclass relation,conname from pg_constraint
 where contype='f' and confrelid in('public.application_statuses'::regclass,'public.company_categories'::regclass) loop
   execute format('alter table %s drop constraint %I',fk.relation,fk.conname);
 end loop;
end$$;
update public.companies c set category_id=(select id from careerdesk_internal.company_category_options() opt where lower(opt.name)=lower(c.category));
update public.companies c set applications=coalesce((select jsonb_agg(
 a.value||jsonb_build_object('application_status_id',coalesce((select id::text from careerdesk_internal.application_status_options() opt where opt.name=a.value->>'status'),''))
 order by a.ordinal) from jsonb_array_elements(c.applications) with ordinality a(value,ordinal)),'[]');

create or replace function careerdesk_internal.resolve_category(p_record jsonb) returns bigint
language plpgsql immutable set search_path='' as $$
declare v_id bigint;begin
 if nullif(trim(p_record->>'category'),'') is not null then
   select id into v_id from careerdesk_internal.company_category_options() where lower(name)=lower(trim(p_record->>'category'));
 elsif nullif(p_record->>'category_id','') is not null then
   select id into v_id from careerdesk_internal.company_category_options() where id=(p_record->>'category_id')::bigint;
 else return null;end if;
 if v_id is null then raise exception 'Unknown company category. Select a category from the dropdown.';end if;
 return v_id;
end;
$$;
create or replace function careerdesk_internal.resolve_application_status(p_record jsonb) returns bigint
language plpgsql immutable set search_path='' as $$
declare v_id bigint;begin
 if nullif(p_record->>'status','') is not null then
   select id into v_id from careerdesk_internal.application_status_options() where lower(name)=lower(p_record->>'status');
 elsif nullif(p_record->>'application_status_id','') is not null then
   select id into v_id from careerdesk_internal.application_status_options() where id=(p_record->>'application_status_id')::bigint;
 else return 1;end if;
 if v_id is null then raise exception 'Unknown application status. Select a status from the dropdown.';end if;
 return v_id;
end;
$$;

create or replace function careerdesk_internal.directory_record(p_company public.companies)
returns jsonb language sql stable security definer set search_path='' as $$
select c.source_data
 ||jsonb_build_object('status',c.application_status,'priority','Normal','role','','notes','','followup','','appliedDate','','followupDate','','extra','{}'::jsonb,'methods','[]'::jsonb)
 ||coalesce(c.applications->0,'{}'::jsonb)
 ||jsonb_build_object('id',c.id,'name',c.name,'website',c.website,'careers',c.careers_url,'email',c.public_email,'linkedin',c.linkedin_url,'address',c.address,'careerEmails',array_to_string(c.career_emails,E'\n'),'isVerified',c.is_verified::text,
 'city',c.city,'state',c.state,'country',c.country,'industry',c.industry,'category_id',coalesce(c.category_id::text,''),'category',c.category,'createdBy',coalesce(c.created_by::text,''),'updatedBy',coalesce(c.updated_by::text,''),'ownerId',coalesce(c.created_by::text,''),'sourceId',c.id,
 'contributorName',coalesce(p.display_name,''),'companyVersion',c.version::text,'applicationId',coalesce(c.applications->0->>'id',''),'applicationVersion',coalesce(c.applications->0->>'version',''),'trackingId',c.id,
 'contactsVersion',md5((c.contacts||c."references")::text),'applicationsVersion',md5(c.applications::text),'contacts',c.contacts||c."references",'applications',c.applications,'deletedAt',coalesce(c.deleted_at::text,''),'createdAt',c.created_at::text,'updatedAt',c.updated_at::text)
from (select p_company.*) c left join public.profiles p on p.id=c.created_by
where c.created_by=(select auth.uid());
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
     'status',(select name from careerdesk_internal.application_status_options() where id=status_id),'application_status_id',status_id::text,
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
   category=case when p_record?'category_id' or p_record?'category' then coalesce((select name from careerdesk_internal.company_category_options() where id=careerdesk_internal.resolve_category(p_record)),'') else c.category end,
   source_data=careerdesk_internal.source_fields(p_record),applications=apps,application_status=coalesce(apps->0->>'status','Not applied'),
   contacts=coalesce((select jsonb_agg(value) from jsonb_array_elements(people) where value->>'kind'<>'reference'),'[]'),
   "references"=coalesce((select jsonb_agg(value) from jsonb_array_elements(people) where value->>'kind'='reference'),'[]'),
   deleted_at=case when p_restore or p_record->>'restoreCompany'='true' then null else c.deleted_at end,
   is_verified=case when p_record->>'verificationRequested'='true' then coalesce((p_record->>'isVerified')::boolean,false) else c.is_verified end
 where id=v_id;
end;
$$;


-- The previous JSON serializer is now used only by historical migrations.
drop function careerdesk_internal.application_json(careerdesk_company_archive.applications);
drop function public.app_lookups();
drop table public.application_statuses;
drop table public.company_categories;
revoke all on all functions in schema careerdesk_internal from public,anon,authenticated;
notify pgrst,'reload schema';
commit;
