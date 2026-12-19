-- Company email remains in the existing public_email column.
-- Career emails are separate from career-page URLs. Verification is manual.
alter table public.companies add column address text not null default '';
alter table public.companies add column career_emails text[] not null default '{}';
alter table public.companies add column is_verified boolean not null default false;
update public.companies set address=coalesce(nullif(source_data->>'address',''),source_data->>'location','') where address is distinct from coalesce(nullif(source_data->>'address',''),source_data->>'location','');

create or replace function careerdesk_internal.parse_career_emails(p_value text)
returns text[] language plpgsql immutable set search_path='' as $function$
declare emails text[];begin
  select coalesce(array_agg(email order by ordinal),'{}'::text[]) into emails from (
    select lower(trim(value)) email,min(ordinality) ordinal
    from regexp_split_to_table(coalesce(p_value,''),'[[:space:],;|]+') with ordinality as parts(value,ordinality)
    where trim(value)<>'' group by lower(trim(value))
  ) items;
  if cardinality(emails)>100 or exists(select 1 from unnest(emails) email where length(email)>254 or email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$') then
    raise exception 'Enter valid career email addresses (at most 100 per company)';
  end if;
  return emails;
end;
$function$;

create or replace function careerdesk_internal.save_bundle(p_record jsonb,p_user uuid,p_restore boolean default false) returns void
language plpgsql set search_path='' as $function$
declare
  v_id text:=p_record->>'id';v_company public.companies;v_old_app public.applications;
  v_app jsonb;v_apps jsonb;v_app_id uuid;v_person jsonb;v_before text;v_people jsonb;
begin
  if v_id is null or length(v_id) not between 1 and 300 or jsonb_typeof(p_record->'name')<>'string' or nullif(trim(p_record->>'name'),'') is null then raise exception 'Invalid company record';end if;
  -- Serialize a user's private edits for this company without a state table.
  perform pg_advisory_xact_lock(hashtextextended(p_user::text||':'||v_id,0));
  select * into v_company from public.companies where id=v_id;
  if not found then
    insert into public.companies(id,created_by,name,website,careers_url,public_email,linkedin_url,city,state,country,industry,source_data,category_id,address,career_emails)
    values(v_id,p_user,trim(p_record->>'name'),coalesce(p_record->>'website',''),coalesce(p_record->>'careers',''),coalesce(p_record->>'email',''),
      coalesce(p_record->>'linkedin',''),coalesce(p_record->>'city',''),coalesce(p_record->>'state',''),coalesce(p_record->>'country',''),
      coalesce(p_record->>'industry',''),careerdesk_internal.source_fields(p_record),careerdesk_internal.resolve_category(p_record),coalesce(p_record->>'address',''),careerdesk_internal.parse_career_emails(p_record->>'careerEmails')) on conflict(id) do nothing;
    select * into v_company from public.companies where id=v_id;
  end if;
  if p_record->>'verificationRequested'='true' then
    if not exists(select 1 from public.profiles p join public.roles r on r.id=p.role_id where p.id=p_user and lower(trim(r.name))='admin') then
      raise exception 'Only administrators can verify companies' using errcode='42501';
    end if;
    select * into v_company from public.companies where id=v_id for update;
    if nullif(p_record->>'companyVersion','') is not null and (p_record->>'companyVersion')::bigint<>v_company.version then raise exception 'DATA_CONFLICT';end if;
  end if;
  if v_company.created_by=p_user then
    select * into v_company from public.companies where id=v_id for update;
    if not p_restore and nullif(p_record->>'companyVersion','') is not null and (p_record->>'companyVersion')::bigint<>v_company.version then raise exception 'DATA_CONFLICT';end if;
    update public.companies set name=trim(p_record->>'name'),website=coalesce(p_record->>'website',''),careers_url=coalesce(p_record->>'careers',''),
      public_email=coalesce(p_record->>'email',''),linkedin_url=coalesce(p_record->>'linkedin',''),city=coalesce(p_record->>'city',''),
      state=coalesce(p_record->>'state',''),country=coalesce(p_record->>'country',''),industry=coalesce(p_record->>'industry',''),
      address=case when p_record?'address' then coalesce(p_record->>'address','') else v_company.address end,career_emails=case when p_record?'careerEmails' then careerdesk_internal.parse_career_emails(p_record->>'careerEmails') else v_company.career_emails end,
      source_data=careerdesk_internal.source_fields(p_record),category_id=case when p_record?'category_id' or p_record?'category' then careerdesk_internal.resolve_category(p_record) else v_company.category_id end,deleted_at=case when p_restore or p_record->>'restoreCompany'='true' then null else deleted_at end,updated_at=clock_timestamp(),version=version+1
    where id=v_id and (name,website,careers_url,public_email,linkedin_url,city,state,country,industry,address,career_emails,source_data,category_id,deleted_at)
      is distinct from(trim(p_record->>'name'),coalesce(p_record->>'website',''),coalesce(p_record->>'careers',''),coalesce(p_record->>'email',''),
      coalesce(p_record->>'linkedin',''),coalesce(p_record->>'city',''),coalesce(p_record->>'state',''),coalesce(p_record->>'country',''),
      coalesce(p_record->>'industry',''),case when p_record?'address' then coalesce(p_record->>'address','') else v_company.address end,case when p_record?'careerEmails' then careerdesk_internal.parse_career_emails(p_record->>'careerEmails') else v_company.career_emails end,careerdesk_internal.source_fields(p_record),case when p_record?'category_id' or p_record?'category' then careerdesk_internal.resolve_category(p_record) else v_company.category_id end,case when p_restore or p_record->>'restoreCompany'='true' then null else v_company.deleted_at end);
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
    insert into public.applications(user_id,id,company_id,role,application_status_id,priority,applied_on,followup_on,followup_action,notes,extra)
    values(p_user,v_app_id,v_id,coalesce(v_app->>'role',''),careerdesk_internal.resolve_application_status(v_app),coalesce(nullif(v_app->>'priority',''),'Normal'),
      careerdesk_internal.safe_date(v_app->>'appliedDate'),careerdesk_internal.safe_date(v_app->>'followupDate'),coalesce(v_app->>'followup',''),
      coalesce(v_app->>'notes',''),coalesce(v_app->'extra','{}'))
    on conflict(user_id,id) do update set role=excluded.role,application_status_id=excluded.application_status_id,priority=excluded.priority,applied_on=excluded.applied_on,
      followup_on=excluded.followup_on,followup_action=excluded.followup_action,notes=excluded.notes,extra=excluded.extra,
      version=applications.version+1,updated_at=clock_timestamp()
    where(applications.role,applications.application_status_id,applications.priority,applications.applied_on,applications.followup_on,applications.followup_action,applications.notes,applications.extra)
      is distinct from(excluded.role,excluded.application_status_id,excluded.priority,excluded.applied_on,excluded.followup_on,excluded.followup_action,excluded.notes,excluded.extra);
    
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

  end if;
  if p_record->>'verificationRequested'='true' then
    update public.companies set is_verified=coalesce((p_record->>'isVerified')::boolean,false)
    where id=v_id and is_verified is distinct from coalesce((p_record->>'isVerified')::boolean,false);
  end if;
end; $function$;

create or replace function careerdesk_internal.directory_record(p_company public.companies)
returns jsonb language sql stable security definer set search_path='' as $function$
select c.source_data
  ||jsonb_build_object('status','Not applied','priority','Normal','role','','notes','','followup','','appliedDate','','followupDate','','extra','{}'::jsonb)
  ||coalesce(apps.items->0,'{}'::jsonb)
  ||jsonb_build_object('id',c.id,'name',c.name,'website',c.website,'careers',c.careers_url,'email',c.public_email,'linkedin',c.linkedin_url,'address',c.address,'careerEmails',array_to_string(c.career_emails,E'\n'),'isVerified',c.is_verified::text,
    'city',c.city,'state',c.state,'country',c.country,'industry',c.industry,'category_id',coalesce(c.category_id::text,''),'category',coalesce(cat.name,''),'createdBy',coalesce(c.created_by::text,''),'updatedBy',coalesce(c.updated_by::text,''),'ownerId',coalesce(c.created_by::text,''),'sourceId',c.id,
    'contributorName',coalesce(p.display_name,'Former member'),'companyVersion',c.version::text,'applicationId',coalesce(apps.items->0->>'id',''),
    'applicationVersion',coalesce(apps.items->0->>'version',''),'trackingId',case when apps.items is not null or people.items is not null then c.id else '' end,
    'contactsVersion',careerdesk_internal.contacts_token((select auth.uid()),c.id),'applicationsVersion',careerdesk_internal.applications_token((select auth.uid()),c.id),'contacts',coalesce(people.items,'[]'),
    'applications',coalesce(apps.items,'[]'),'deletedAt',coalesce(c.deleted_at::text,''),
    'createdAt',c.created_at::text,'updatedAt',c.updated_at::text)
from (select p_company.*) c left join public.company_categories cat on cat.id=c.category_id left join public.profiles p on p.id=c.created_by
left join lateral(select jsonb_agg(careerdesk_internal.application_json(a) order by a.updated_at desc,a.id) items
  from public.applications a where a.user_id=(select auth.uid()) and a.company_id=c.id) apps on true
left join lateral(select jsonb_agg(person order by kind,pid) items from(
  select 'contact' kind,id pid,jsonb_build_object('id',id,'kind','contact','name',name,'role',role,'email',email,'phone',phone,'linkedin',linkedin,'notes',notes,'version',version::text) person
    from public.contacts where user_id=(select auth.uid()) and company_id=c.id
  union all select 'reference',id,jsonb_build_object('id',id,'kind','reference','name',name,'role',relationship,'email',email,'phone',phone,'linkedin',linkedin,'notes',notes,'version',version::text)
    from public."references" where user_id=(select auth.uid()) and company_id=c.id
) all_people) people on true
;
$function$;

create or replace function public.directory_companies(p_after text default '',p_limit integer default 500)
returns table(id text,record jsonb) language sql stable security definer set search_path='' as $function$
with page as materialized(
  select c.* from public.companies c where (select auth.uid()) is not null and c.id>coalesce(p_after,'')
    and(c.deleted_at is null or c.created_by=(select auth.uid())
      or exists(select 1 from public.applications a where a.company_id=c.id and a.user_id=(select auth.uid()))
      or exists(select 1 from public.contacts p where p.company_id=c.id and p.user_id=(select auth.uid()))
      or exists(select 1 from public."references" r where r.company_id=c.id and r.user_id=(select auth.uid())))
  order by c.id limit least(greatest(coalesce(p_limit,500),1),500)
)
select c.id,c.source_data
  ||jsonb_build_object('status','Not applied','priority','Normal','role','','notes','','followup','','appliedDate','','followupDate','','extra','{}'::jsonb)
  ||coalesce(apps.items->0,'{}'::jsonb)
  ||jsonb_build_object('id',c.id,'name',c.name,'website',c.website,'careers',c.careers_url,'email',c.public_email,'linkedin',c.linkedin_url,'address',c.address,'careerEmails',array_to_string(c.career_emails,E'\n'),'isVerified',c.is_verified::text,
    'city',c.city,'state',c.state,'country',c.country,'industry',c.industry,'category_id',coalesce(c.category_id::text,''),'category',coalesce(cat.name,''),'createdBy',coalesce(c.created_by::text,''),'updatedBy',coalesce(c.updated_by::text,''),'ownerId',coalesce(c.created_by::text,''),'sourceId',c.id,
    'contributorName',coalesce(p.display_name,'Former member'),'companyVersion',c.version::text,'applicationId',coalesce(apps.items->0->>'id',''),
    'applicationVersion',coalesce(apps.items->0->>'version',''),'trackingId',case when apps.items is not null or people.items is not null then c.id else '' end,
    'contactsVersion',careerdesk_internal.contacts_token((select auth.uid()),c.id),'applicationsVersion',careerdesk_internal.applications_token((select auth.uid()),c.id),'contacts',coalesce(people.items,'[]'),
    'applications',coalesce(apps.items,'[]'),'deletedAt',coalesce(c.deleted_at::text,''),
    'createdAt',c.created_at::text,'updatedAt',c.updated_at::text)
from page c left join public.company_categories cat on cat.id=c.category_id left join public.profiles p on p.id=c.created_by
left join lateral(select jsonb_agg(careerdesk_internal.application_json(a) order by a.updated_at desc,a.id) items
  from public.applications a where a.user_id=(select auth.uid()) and a.company_id=c.id) apps on true
left join lateral(select jsonb_agg(person order by kind,pid) items from(
  select 'contact' kind,id pid,jsonb_build_object('id',id,'kind','contact','name',name,'role',role,'email',email,'phone',phone,'linkedin',linkedin,'notes',notes,'version',version::text) person
    from public.contacts where user_id=(select auth.uid()) and company_id=c.id
  union all select 'reference',id,jsonb_build_object('id',id,'kind','reference','name',name,'role',relationship,'email',email,'phone',phone,'linkedin',linkedin,'notes',notes,'version',version::text)
    from public."references" where user_id=(select auth.uid()) and company_id=c.id
) all_people) people on true
order by c.id;
$function$;

revoke all on function careerdesk_internal.parse_career_emails(text),careerdesk_internal.save_bundle(jsonb,uuid,boolean),careerdesk_internal.directory_record(public.companies) from public,anon,authenticated;
notify pgrst,'reload schema';
