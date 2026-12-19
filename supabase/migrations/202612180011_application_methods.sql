-- Methods belong to each private application; no extra table is needed.
alter table public.applications add column methods jsonb not null default '[]'::jsonb check(jsonb_typeof(methods)='array');

create or replace function careerdesk_internal.application_methods(p_methods jsonb)
returns jsonb language plpgsql immutable set search_path='' as $function$
declare method jsonb;begin
  if jsonb_typeof(p_methods) is distinct from 'array' then raise exception 'Application methods must be a list';end if;
  if jsonb_array_length(p_methods)>100 then raise exception 'Too many application methods';end if;
  for method in select value from jsonb_array_elements(p_methods) loop
    if jsonb_typeof(method) is distinct from 'object' then raise exception 'Invalid application method';end if;
    if exists(select 1 from unnest(array['id','type','reference','date','notes']) as fields(key) where jsonb_typeof(method->key) is distinct from 'string') then raise exception 'Invalid application method fields';end if;
    if coalesce(method->>'type','') not in('email','linkedin','whatsapp','call','career_site','other') or coalesce(trim(method->>'id'),'')='' or length(method->>'id')>100 or length(method->>'reference')>1000 or length(method->>'notes')>4000 then raise exception 'Invalid application method details';end if;
    if method->>'date'<>'' and ((method->>'date') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or careerdesk_internal.safe_date(method->>'date') is null) then raise exception 'Invalid application method date';end if;
  end loop;
  if (select count(distinct value->>'id') from jsonb_array_elements(p_methods))<>jsonb_array_length(p_methods) then raise exception 'Duplicate application methods';end if;
  return p_methods;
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
    insert into public.applications(user_id,id,company_id,role,application_status_id,priority,applied_on,followup_on,followup_action,notes,extra,methods)
    values(p_user,v_app_id,v_id,coalesce(v_app->>'role',''),careerdesk_internal.resolve_application_status(v_app),coalesce(nullif(v_app->>'priority',''),'Normal'),
      careerdesk_internal.safe_date(v_app->>'appliedDate'),careerdesk_internal.safe_date(v_app->>'followupDate'),coalesce(v_app->>'followup',''),
      coalesce(v_app->>'notes',''),coalesce(v_app->'extra','{}'),careerdesk_internal.application_methods(coalesce(v_app->'methods',v_old_app.methods,'[]'::jsonb)))
    on conflict(user_id,id) do update set role=excluded.role,application_status_id=excluded.application_status_id,priority=excluded.priority,applied_on=excluded.applied_on,
      followup_on=excluded.followup_on,followup_action=excluded.followup_action,notes=excluded.notes,extra=excluded.extra,methods=excluded.methods,
      version=applications.version+1,updated_at=clock_timestamp()
    where(applications.role,applications.application_status_id,applications.priority,applications.applied_on,applications.followup_on,applications.followup_action,applications.notes,applications.extra,applications.methods)
      is distinct from(excluded.role,excluded.application_status_id,excluded.priority,excluded.applied_on,excluded.followup_on,excluded.followup_action,excluded.notes,excluded.extra,excluded.methods);
    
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
        insert into public.contacts(user_id,company_id,id,name,role,email,phone,linkedin,notes,connection_type)
        values(p_user,v_id,v_person->>'id',v_person->>'name',coalesce(v_person->>'role',''),coalesce(v_person->>'email',''),coalesce(v_person->>'phone',''),coalesce(v_person->>'linkedin',''),coalesce(v_person->>'notes',''),coalesce(v_person->>'kind','contact'))
        on conflict(user_id,company_id,id) do update set name=excluded.name,role=excluded.role,email=excluded.email,phone=excluded.phone,linkedin=excluded.linkedin,notes=excluded.notes,connection_type=excluded.connection_type,
          version=contacts.version+1,updated_at=clock_timestamp()
        where(contacts.name,contacts.role,contacts.email,contacts.phone,contacts.linkedin,contacts.notes,contacts.connection_type)
          is distinct from(excluded.name,excluded.role,excluded.email,excluded.phone,excluded.linkedin,excluded.notes,excluded.connection_type);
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

create or replace function careerdesk_internal.application_json(a public.applications) returns jsonb language sql stable set search_path='' as $function$
select jsonb_build_object('id',a.id::text,'role',a.role,'status',s.name,'application_status_id',a.application_status_id::text,'priority',a.priority,
 'appliedDate',coalesce(a.applied_on::text,''),'followupDate',coalesce(a.followup_on::text,''),'followup',a.followup_action,'notes',a.notes,
 'methods',a.methods,'extra',a.extra,'version',a.version::text,'createdAt',a.created_at::text,'createdBy',coalesce(a.created_by::text,''),
 'updatedAt',a.updated_at::text,'updatedBy',coalesce(a.updated_by::text,'')) from public.application_statuses s where s.id=a.application_status_id;
$function$;

revoke all on function careerdesk_internal.application_methods(jsonb),careerdesk_internal.save_bundle(jsonb,uuid,boolean),careerdesk_internal.application_json(public.applications) from public,anon,authenticated;
notify pgrst,'reload schema';
