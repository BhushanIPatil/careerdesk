-- Fixed and percentage introduction commissions; existing records remain percentages.
begin;
alter table public.work_preferences
 add column employee_commission_mode text not null default 'percentage' check(employee_commission_mode in('percentage','fixed')),
 add column client_commission_mode text not null default 'percentage' check(client_commission_mode in('percentage','fixed')),
 add column employee_fixed_amount numeric(14,2) not null default 0 check(employee_fixed_amount>=0),
 add column client_fixed_amount numeric(14,2) not null default 0 check(client_fixed_amount>=0);

alter table public.work_earnings
 add column commission_mode text not null default 'percentage' check(commission_mode in('percentage','fixed')),
 add column fixed_amount numeric(14,2) not null default 0 check(fixed_amount>=0),
 add constraint work_earnings_commission_value_check check((commission_mode='percentage' and fixed_amount=0) or (commission_mode='fixed' and rate=0));

create or replace function projectdesk.related_details(p_kind text,p_row jsonb) returns jsonb language sql stable security definer set search_path='' as $$
 select case when p_kind in('requests','milestones','invoices','earnings') then coalesce((
  select jsonb_build_object('project_title',p.title,'project_currency',p.currency,'commission_trigger',p.commission_trigger)
  from public.work_projects p where p.id=(p_row->>'project_id')::uuid),'{}'::jsonb) else '{}'::jsonb end
 ||case when p_kind='earnings' then jsonb_build_object('beneficiary_name',(select display_name from public.profiles where id=(p_row->>'beneficiary_id')::uuid)) else '{}'::jsonb end
 ||case when p_kind='projects' and public.work_can('earnings.manage') then coalesce((
  select jsonb_build_object('commission_mode',e.commission_mode,'commission_value',case e.commission_mode when 'fixed' then e.fixed_amount else e.rate end,'commission_paid',e.paid)
  from public.work_earnings e where e.project_id=(p_row->>'id')::uuid),'{}'::jsonb) else '{}'::jsonb end
$$;

create or replace function public.work_save(p_kind text,p_record jsonb) returns uuid language plpgsql security definer set search_path='' as $$
#variable_conflict use_variable
declare
 uid uuid:=auth.uid(); rid uuid:=case when p_kind='preferences' then null else coalesce(nullif(p_record->>'id','')::uuid,gen_random_uuid()) end; old jsonb; tbl text; own boolean; permitted boolean;
 pref public.work_preferences; project public.work_projects; client public.work_clients; role public.work_roles; earning public.work_earnings;
 project_id uuid; client_id uuid; manager uuid; developers uuid[]; source text; rate numeric; amount numeric; paid numeric; progress numeric;
 employee boolean; permission text; user_id uuid; status text; item jsonb;
 commission_mode text; commission_value numeric; fixed_amount numeric;
begin
 if uid is null then raise exception 'Sign in required' using errcode='42501';end if;
 if jsonb_typeof(p_record) is distinct from 'object' then raise exception 'Invalid record';end if;
 -- Keep role changes and financial eligibility/payment updates atomic with
 -- concurrent workspace writes. This workspace has no direct table writers.
 perform pg_advisory_xact_lock(hashtextextended('projectdesk:write',0));
 select * into pref from public.work_preferences where id;
 if p_kind='preferences' then
  if not public.work_can('preferences.manage') then raise exception 'Preferences permission required' using errcode='42501';end if;
  perform 1 from public.work_preferences where id for update;
  update public.work_preferences set employee_rate=(p_record->>'employee_rate')::numeric,client_rate=(p_record->>'client_rate')::numeric,
   employee_commission_mode=coalesce(p_record->>'employee_commission_mode',pref.employee_commission_mode),
   client_commission_mode=coalesce(p_record->>'client_commission_mode',pref.client_commission_mode),
   employee_fixed_amount=coalesce((p_record->>'employee_fixed_amount')::numeric,pref.employee_fixed_amount),
   client_fixed_amount=coalesce((p_record->>'client_fixed_amount')::numeric,pref.client_fixed_amount),
   commission_trigger=p_record->>'commission_trigger',progress_mode=p_record->>'progress_mode',currency=upper(trim(p_record->>'currency')),invoice_prefix=trim(p_record->>'invoice_prefix'),
   invoice_due_days=(p_record->>'invoice_due_days')::integer,partial_payments=(p_record->>'partial_payments')::boolean,project_policy=coalesce(p_record->>'project_policy',''),version=version+1
   where id and version=(p_record->>'version')::bigint;
  if not found then raise exception 'This preference changed. Refresh and try again.';end if;
  return null;
 elsif p_kind='user_profile' then
  if not public.work_can('users.manage') then raise exception 'User management permission required';end if;
  if length(trim(coalesce(p_record->>'display_name',''))) not between 1 and 100 or length(coalesce(p_record->>'phone',''))>50 then raise exception 'Enter a name up to 100 characters and phone up to 50 characters';end if;
  update public.profiles set display_name=trim(p_record->>'display_name'),phone=coalesce(p_record->>'phone','') where id=(p_record->>'id')::uuid;
  if not found then raise exception 'User not found';end if;return (p_record->>'id')::uuid;
 elsif p_kind='progress' then
  select * into project from public.work_projects where id=rid for update;
  if not found or not projectdesk.project_allowed(rid,'view') or not projectdesk.project_allowed(rid,'progress') then raise exception 'Progress permission required';end if;
  if project.version is distinct from (p_record->>'version')::bigint then raise exception 'Project changed. Refresh and try again.';end if;
  if project.progress_mode<>'percentage' then raise exception 'Progress is calculated from milestones';end if;
  if p_record->>'status'='Cancelled' and exists(select 1 from public.work_earnings e where e.project_id=rid and e.paid) then raise exception 'A project with a paid commission cannot be cancelled';end if;
  update public.work_projects set progress=(p_record->>'progress')::numeric,status=p_record->>'status',version=version+1,updated_at=now() where id=rid;
  perform projectdesk.recalculate(rid);return rid;
 elsif p_kind='roles' then
  if not public.work_can('roles.manage') then raise exception 'Role management permission required' using errcode='42501';end if;
  if jsonb_typeof(p_record->'permissions') is distinct from 'array' or exists(select 1 from jsonb_array_elements(p_record->'permissions') as entries(permission) where not (projectdesk.permission_catalog() @> jsonb_build_array(entries.permission))) then raise exception 'Unknown role permissions';end if;
  select * into role from public.work_roles where id=rid for update;
  if found then
   if role.version is distinct from (p_record->>'version')::bigint then raise exception 'This role changed. Refresh and try again.';end if;
   if role.system_role and (role.name<>trim(p_record->>'name') or role.kind<>p_record->>'kind') then raise exception 'System role names and types cannot be changed';end if;
   if role.kind='admin' and p_record->>'kind'<>'admin' and exists(select 1 from public.work_user_roles u where u.user_id=uid and u.role_id=rid)
    and not exists(select 1 from public.profiles p join public.roles r on r.id=p.role_id where p.id=uid and lower(trim(r.name))='admin')
    and not exists(select 1 from public.work_user_roles u join public.work_roles r on r.id=u.role_id where u.user_id=uid and r.kind='admin' and r.id<>rid) then raise exception 'Keep an Admin role on your own account';end if;
   update public.work_roles set name=trim(p_record->>'name'),kind=p_record->>'kind',permissions=p_record->'permissions',version=version+1 where id=rid;
  else
   insert into public.work_roles(id,name,kind,permissions) values(rid,trim(p_record->>'name'),p_record->>'kind',p_record->'permissions');
  end if;return rid;
 elsif p_kind='memberships' then
  if not public.work_can('roles.manage') then raise exception 'Role management permission required' using errcode='42501';end if;
  user_id:=(p_record->>'user_id')::uuid;
  perform 1 from public.profiles where id=user_id for update;if not found then raise exception 'User not found';end if;
  if jsonb_typeof(p_record->'role_ids') is distinct from 'array' then raise exception 'Choose roles';end if;
  -- A workspace admin cannot remove their own administration access accidentally.
  if user_id=uid and projectdesk.is_admin() and not exists(select 1 from public.profiles p join public.roles r on r.id=p.role_id where p.id=uid and lower(trim(r.name))='admin')
   and not exists(select 1 from public.work_roles r where r.kind='admin' and p_record->'role_ids' @> jsonb_build_array(r.id::text)) then raise exception 'Keep an Admin role on your own account';end if;
  delete from public.work_user_roles where work_user_roles.user_id=user_id;
  insert into public.work_user_roles(user_id,role_id) select user_id,value::uuid from jsonb_array_elements_text(p_record->'role_ids');
  return user_id;
 end if;
 tbl:=case p_kind when 'clients' then 'work_clients' when 'leads' then 'work_leads' when 'projects' then 'work_projects' when 'milestones' then 'work_milestones' when 'tickets' then 'work_requests' when 'requirements' then 'work_requests' when 'invoices' then 'work_invoices' when 'earnings' then 'work_earnings' else null end;
 if tbl is null then raise exception 'Unknown workspace module';end if;
 execute format('select to_jsonb(t) from public.%I t where id=$1 for update',tbl) into old using rid;
 if old is not null and ((p_record->>'version') is null or (old->>'version')::bigint<>(p_record->>'version')::bigint) then raise exception 'This record changed. Refresh and review your changes.';end if;
 if old is not null and p_kind in('tickets','requirements') and old->>'kind'<>(case p_kind when 'tickets' then 'ticket' else 'requirement' end) then raise exception 'Wrong request type';end if;
 if old is not null and not projectdesk.visible(case when p_kind in('tickets','requirements') then 'requests' else p_kind end,old) then raise exception 'Record access denied' using errcode='42501';end if;
 if p_kind='earnings' then
  if not public.work_can('earnings.manage') or old is null then raise exception 'Earnings management permission required' using errcode='42501';end if;
  select * into project from public.work_projects where id=(old->>'project_id')::uuid;
  if (old->>'paid')::boolean then raise exception 'A recorded payment cannot be edited';end if;
  if project.status='Cancelled' and (p_record->>'paid')::boolean then raise exception 'Cancelled projects cannot pay commissions';end if;
  if project.commission_trigger<>'manual' and (p_record->>'eligible')::boolean is distinct from (old->>'eligible')::boolean then raise exception 'Eligibility follows the project commission policy';end if;
  update public.work_earnings set eligible=(p_record->>'eligible')::boolean,paid=(p_record->>'paid')::boolean,
   paid_on=case when (p_record->>'paid')::boolean then coalesce(nullif(p_record->>'paid_on','')::date,current_date) else null end,
   payment_reference=coalesce(p_record->>'payment_reference',''),version=version+1,updated_at=now() where id=rid;
  return rid;
 end if;
 if p_kind in('milestones','tickets','requirements','invoices') then
  project_id:=coalesce((old->>'project_id')::uuid,(p_record->>'project_id')::uuid);
  select * into project from public.work_projects where id=project_id for update;
  if not found or not projectdesk.project_allowed(project_id,'view') then raise exception 'Project access denied' using errcode='42501';end if;
  if old is not null and project_id is distinct from (p_record->>'project_id')::uuid then raise exception 'A record cannot be moved to another project';end if;
  own:=projectdesk.owns_project(project_id);
 elsif p_kind='projects' then own:=old is not null and projectdesk.owns_project(rid);
 else own:=old is not null and (old->>'owner_id')::uuid=uid;end if;
 if p_kind='milestones' then permitted:=projectdesk.project_allowed(project_id,'progress');
 elsif old is null then permitted:=public.work_can(p_kind||'.create');
 else permitted:=public.work_can(p_kind||'.edit.all') or (public.work_can(p_kind||'.edit.own') and own);end if;
 if not coalesce(permitted,false) then raise exception 'Permission denied for this action' using errcode='42501';end if;

 if p_kind='clients' then
  user_id:=nullif(p_record->>'user_id','')::uuid;
  if old is null and not public.work_can('users.manage') then user_id:=case when projectdesk.has_kind(uid,'client') and not projectdesk.has_kind(uid,'employee') then uid else null end;
  elsif old is not null and not public.work_can('users.manage') then user_id:=(old->>'user_id')::uuid;end if;
  if user_id is not null and not projectdesk.has_kind(user_id,'client') then raise exception 'The linked user must have a Client role';end if;
  insert into public.work_clients(id,name,email,phone,user_id,owner_id,notes) values(rid,trim(p_record->>'name'),coalesce(p_record->>'email',''),coalesce(p_record->>'phone',''),user_id,uid,coalesce(p_record->>'notes',''))
   on conflict(id) do update set name=excluded.name,email=excluded.email,phone=excluded.phone,user_id=excluded.user_id,notes=excluded.notes,version=work_clients.version+1,updated_at=now();
 elsif p_kind='leads' then
  client_id:=(p_record->>'client_id')::uuid;select * into client from public.work_clients where id=client_id;
  if not found or not projectdesk.visible('clients',to_jsonb(client)) then raise exception 'Client access denied';end if;
  insert into public.work_leads(id,title,client_id,owner_id,description,amount,status) values(rid,trim(p_record->>'title'),client_id,uid,coalesce(p_record->>'description',''),coalesce((p_record->>'amount')::numeric,0),coalesce(p_record->>'status','New'))
   on conflict(id) do update set title=excluded.title,client_id=excluded.client_id,description=excluded.description,amount=excluded.amount,status=excluded.status,version=work_leads.version+1,updated_at=now();
 elsif p_kind='projects' then
  client_id:=(p_record->>'client_id')::uuid;select * into client from public.work_clients where id=client_id;
  if not found or not projectdesk.visible('clients',to_jsonb(client)) then raise exception 'Client access denied';end if;
  employee:=projectdesk.has_kind(uid,'employee');
  source:=coalesce(old->>'origin',case when employee and coalesce(p_record->>'origin','employee')='employee' then 'employee' when projectdesk.has_kind(uid,'client') then 'client' end);
  if source is null then raise exception 'An Employee or Client role is required to introduce a project';end if;
  manager:=case when old is null then case when source='employee' then uid else null end else (old->>'lead_manager_id')::uuid end;
  developers:=case when old is null then '{}'::uuid[] else array(select value::uuid from jsonb_array_elements_text(old->'developer_ids')) end;
  if public.work_can('projects.assign') then
   manager:=coalesce(nullif(p_record->>'lead_manager_id','')::uuid,case when old is null and source='employee' then uid end);
   developers:=array(select value::uuid from jsonb_array_elements_text(coalesce(p_record->'developer_ids','[]')));
  elsif old is not null and ((nullif(p_record->>'lead_manager_id','')::uuid is distinct from manager) or coalesce(p_record->'developer_ids','[]') is distinct from coalesce(old->'developer_ids','[]')) then raise exception 'Project assignment permission required';end if;
  if manager is not null and not projectdesk.has_kind(manager,'employee') then raise exception 'Lead manager must have an Employee role';end if;
  if exists(select 1 from unnest(developers) d where not projectdesk.has_kind(d,'employee')) then raise exception 'Developers must have an Employee role';end if;
  if nullif(p_record->>'lead_id','') is not null and not exists(select 1 from public.work_leads l where l.id=(p_record->>'lead_id')::uuid and l.client_id=client_id and projectdesk.visible('leads',to_jsonb(l))) then raise exception 'Lead must belong to this client and be accessible';end if;
  amount:=coalesce((p_record->>'amount')::numeric,0);status:=coalesce(p_record->>'status','New');
  progress:=case when old is null then 0 else (old->>'progress')::numeric end;
  if old is not null and (p_record->>'progress')::numeric is distinct from progress then
   if not projectdesk.project_allowed(rid,'progress') then raise exception 'Progress permission required';end if;
   if old->>'progress_mode'<>'percentage' then raise exception 'Progress is calculated from milestones';end if;progress:=(p_record->>'progress')::numeric;
  end if;
  select * into earning from public.work_earnings where work_earnings.project_id=rid for update;
  -- Existing projects keep their agreed commission unless an authorized manager changes it.
  commission_mode:=coalesce(earning.commission_mode,case source when 'employee' then pref.employee_commission_mode else pref.client_commission_mode end);
  commission_value:=case when earning.id is not null then case earning.commission_mode when 'fixed' then earning.fixed_amount else earning.rate end
    when source='employee' and commission_mode='fixed' then pref.employee_fixed_amount
    when source='client' and commission_mode='fixed' then pref.client_fixed_amount
    when source='employee' then pref.employee_rate else pref.client_rate end;
  if p_record?'commission_mode' or p_record?'commission_value' then
   if not public.work_can('earnings.manage') then raise exception 'Commission management permission required' using errcode='42501';end if;
   commission_mode:=p_record->>'commission_mode';commission_value:=(p_record->>'commission_value')::numeric;
  end if;
  if commission_mode is null or commission_mode not in('percentage','fixed') or commission_value is null or commission_value<0
   or (commission_mode='percentage' and commission_value>100) or commission_value>999999999999.99 then
   raise exception 'Enter a valid commission percentage or fixed amount';end if;
  commission_value:=round(commission_value,2);
  rate:=case when commission_mode='percentage' then commission_value else 0 end;
  fixed_amount:=case when commission_mode='fixed' then commission_value else 0 end;
  if earning.paid and (commission_mode is distinct from earning.commission_mode or rate is distinct from earning.rate or fixed_amount is distinct from earning.fixed_amount) then
   raise exception 'Paid commissions cannot be changed';end if;
  if earning.paid and (amount<>(old->>'amount')::numeric or status='Cancelled' or p_record->>'currency' is distinct from old->>'currency') then raise exception 'Paid commission projects cannot change their amount, currency or be cancelled';end if;
  insert into public.work_projects(id,title,description,client_id,lead_id,introduced_by,origin,lead_manager_id,developer_ids,amount,currency,status,progress,policy,commission_trigger,progress_mode)
   values(rid,trim(p_record->>'title'),coalesce(p_record->>'description',''),client_id,nullif(p_record->>'lead_id','')::uuid,uid,source,manager,developers,amount,coalesce(old->>'currency',pref.currency),status,progress,coalesce(p_record->>'policy',pref.project_policy),coalesce(old->>'commission_trigger',pref.commission_trigger),coalesce(old->>'progress_mode',pref.progress_mode))
   on conflict(id) do update set title=excluded.title,description=excluded.description,client_id=excluded.client_id,lead_id=excluded.lead_id,lead_manager_id=excluded.lead_manager_id,developer_ids=excluded.developer_ids,amount=excluded.amount,status=excluded.status,progress=excluded.progress,policy=excluded.policy,version=work_projects.version+1,updated_at=now();
  insert into public.work_earnings(project_id,beneficiary_id,rate,commission_mode,fixed_amount,amount)
   values(rid,coalesce(earning.beneficiary_id,uid),rate,commission_mode,fixed_amount,case commission_mode when 'fixed' then fixed_amount else round(amount*rate/100,2) end)
   on conflict on constraint work_earnings_project_id_key do update set rate=excluded.rate,commission_mode=excluded.commission_mode,
    fixed_amount=excluded.fixed_amount,amount=excluded.amount,version=work_earnings.version+1,updated_at=now()
   where not work_earnings.paid;
  perform projectdesk.recalculate(rid);
 elsif p_kind='milestones' then
  insert into public.work_milestones(id,project_id,title,completed) values(rid,project_id,trim(p_record->>'title'),coalesce((p_record->>'completed')::boolean,false))
   on conflict(id) do update set title=excluded.title,completed=excluded.completed,version=work_milestones.version+1,updated_at=now();
  perform projectdesk.recalculate(project_id);
 elsif p_kind in('tickets','requirements') then
  insert into public.work_requests(id,project_id,kind,title,description,owner_id,status,response) values(rid,project_id,case p_kind when 'tickets' then 'ticket' else 'requirement' end,trim(p_record->>'title'),coalesce(p_record->>'description',''),uid,case when old is null then 'Open' else p_record->>'status' end,case when old is null then '' else coalesce(p_record->>'response','') end)
   on conflict(id) do update set title=excluded.title,description=excluded.description,status=excluded.status,response=excluded.response,version=work_requests.version+1,updated_at=now();
 elsif p_kind='invoices' then
  amount:=(p_record->>'amount')::numeric;paid:=coalesce((p_record->>'paid_amount')::numeric,0);
  if not pref.partial_payments and paid<>0 and paid<>amount then raise exception 'Partial payments are disabled in preferences';end if;
  if exists(select 1 from public.work_earnings e where e.project_id=project_id and e.paid) and old is not null and (amount<(old->>'amount')::numeric or paid<(old->>'paid_amount')::numeric) then raise exception 'Cannot reduce an invoice after commission payment';end if;
  insert into public.work_invoices(id,project_id,number,amount,paid_amount,issued_on,due_on,notes) values(rid,project_id,coalesce(old->>'number',pref.invoice_prefix||'-'||upper(replace(rid::text,'-',''))),amount,paid,coalesce(nullif(p_record->>'issued_on','')::date,current_date),coalesce(nullif(p_record->>'due_on','')::date,coalesce(nullif(p_record->>'issued_on','')::date,current_date)+pref.invoice_due_days),coalesce(p_record->>'notes',''))
   on conflict(id) do update set amount=excluded.amount,paid_amount=excluded.paid_amount,issued_on=excluded.issued_on,due_on=excluded.due_on,notes=excluded.notes,version=work_invoices.version+1,updated_at=now();
  perform projectdesk.recalculate(project_id);
 end if;
 return rid;
end $$;

revoke all on function projectdesk.related_details(text,jsonb) from public,anon,authenticated;
revoke all on function public.work_save(text,jsonb) from public,anon;
grant execute on function public.work_save(text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
