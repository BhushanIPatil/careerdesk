begin;

-- Keep the existing numeric role IDs and migrate workspace role assignments
-- to the shared catalog. Existing work role UUIDs become permission-row IDs.
lock table public.roles, public.work_roles, public.work_user_roles, public.profiles in access exclusive mode;

do $$ begin
  if exists(select 1 from public.work_roles w join public.roles r on lower(trim(r.name))=lower(trim(w.name)) group by w.id having count(*)>1)
     or exists(select 1 from public.work_roles group by lower(trim(name)) having count(*)>1) then
    raise exception 'Role names are ambiguous. Resolve duplicate role names before unifying roles.';
  end if;
end $$;

-- Legacy roles may have been inserted with explicit identity values.
select setval(pg_get_serial_sequence('public.roles','id')::regclass,max(id),true)
from public.roles
having max(id)>coalesce(pg_sequence_last_value(pg_get_serial_sequence('public.roles','id')::regclass),0);

insert into public.roles(name)
select w.name from public.work_roles w
where not exists(select 1 from public.roles r where lower(trim(r.name))=lower(trim(w.name)));

alter table public.work_roles rename to role_permissions;
alter table public.role_permissions add column role_id bigint references public.roles(id) on delete cascade;
update public.role_permissions p set role_id=r.id from public.roles r where lower(trim(r.name))=lower(trim(p.name));
alter table public.role_permissions alter column role_id set not null;
alter table public.role_permissions add constraint role_permissions_role_id_key unique(role_id);

alter table public.work_user_roles add column shared_role_id bigint;
update public.work_user_roles u set shared_role_id=p.role_id from public.role_permissions p where p.id=u.role_id;
alter table public.work_user_roles alter column shared_role_id set not null;
alter table public.work_user_roles drop constraint work_user_roles_pkey;
alter table public.work_user_roles drop constraint work_user_roles_role_id_fkey;
alter table public.work_user_roles drop column role_id;
alter table public.work_user_roles rename column shared_role_id to role_id;
alter table public.work_user_roles add primary key(user_id,role_id);
alter table public.work_user_roles add foreign key(role_id) references public.roles(id) on delete cascade;
create index work_user_roles_role_idx on public.work_user_roles(role_id);

-- Role names live exclusively in roles. Keep the permission metadata and
-- all previously configured permission arrays and versions in the renamed table.
alter table public.role_permissions drop column name;
insert into public.role_permissions(role_id,kind,permissions)
select r.id,case when lower(trim(r.name))='admin' then 'admin' else 'designation' end,
case when lower(trim(r.name))='admin' then projectdesk.permission_catalog() else '[]'::jsonb end
from public.roles r where not exists(select 1 from public.role_permissions p where p.role_id=r.id);

-- Import legacy profile roles without removing the existing many-to-many assignments.
insert into public.work_user_roles(user_id,role_id)
select id,role_id from public.profiles where role_id is not null
on conflict do nothing;

create function projectdesk.ensure_role_permissions() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  insert into public.role_permissions(role_id,kind) values(new.id,'designation') on conflict(role_id) do nothing;
  return new;
end $$;
create trigger ensure_role_permissions after insert on public.roles
for each row execute function projectdesk.ensure_role_permissions();

-- profiles.role_id represents the primary role. Authorization reads every
-- assignment from work_user_roles. Preserve the primary when it is still assigned.
create function projectdesk.refresh_primary_role(p_user uuid) returns void
language plpgsql security definer set search_path='' as $$
declare selected bigint;
begin
  select u.role_id into selected from public.work_user_roles u
  join public.roles r on r.id=u.role_id
  join public.role_permissions p on p.role_id=u.role_id
  where u.user_id=p_user
  order by (u.role_id=(select role_id from public.profiles where id=p_user)) desc nulls last,
    case p.kind when 'admin' then 0 when 'employee' then 1 when 'client' then 2 else 3 end,u.role_id
  limit 1;
  update public.profiles set role_id=selected where id=p_user and role_id is distinct from selected;
end $$;

select projectdesk.refresh_primary_role(id) from public.profiles;

create function projectdesk.sync_primary_membership() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.role_id is not null then
    insert into public.work_user_roles(user_id,role_id) values(new.id,new.role_id) on conflict do nothing;
  else
    perform projectdesk.refresh_primary_role(new.id);
  end if;
  return new;
end $$;
create trigger sync_primary_membership after insert or update of role_id on public.profiles
for each row execute function projectdesk.sync_primary_membership();

create function projectdesk.sync_membership_primary() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if tg_op<>'INSERT' then perform projectdesk.refresh_primary_role(old.user_id);end if;
  if tg_op<>'DELETE' then perform projectdesk.refresh_primary_role(new.user_id);end if;
  return null;
end $$;
create trigger sync_membership_primary after insert or update or delete on public.work_user_roles
for each row execute function projectdesk.sync_membership_primary();

create or replace function projectdesk.has_kind(p_user uuid,p_kind text) returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.work_user_roles u join public.role_permissions p on p.role_id=u.role_id
    where u.user_id=p_user and (p.kind=p_kind or (p.kind='admin' and p_kind='employee')))
$$;

create or replace function projectdesk.is_admin() returns boolean language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and projectdesk.has_kind(auth.uid(),'admin')
$$;

create or replace function public.work_can(p_permission text) returns boolean language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and (projectdesk.is_admin() or exists(select 1 from public.work_user_roles u
    join public.role_permissions p on p.role_id=u.role_id where u.user_id=auth.uid() and p.permissions ? p_permission))
$$;

create function projectdesk.can_manage_role(p_role bigint) returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.role_permissions p where p.role_id=p_role and
    (projectdesk.is_admin() or (p.kind<>'admin' and not exists(
      select 1 from jsonb_array_elements_text(p.permissions) entry(permission) where not public.work_can(entry.permission)))))
$$;

create function projectdesk.can_manage_user_roles(p_user uuid) returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.profiles where id=p_user) and not exists(
    select 1 from public.work_user_roles u where u.user_id=p_user and not projectdesk.can_manage_role(u.role_id))
$$;

create or replace function public.work_can_manage_credentials(p_user uuid) returns boolean language sql stable security definer set search_path='' as $$
  select public.work_can('users.manage') and projectdesk.can_manage_user_roles(p_user)
$$;

create function projectdesk.assigned_roles(p_user uuid) returns jsonb language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id',r.id::text,'name',r.name) order by r.name),'[]'::jsonb)
  from public.work_user_roles u join public.roles r on r.id=u.role_id where u.user_id=p_user
$$;

create or replace function public.work_context() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Sign in required' using errcode='42501';end if;
 return jsonb_build_object('isAdmin',projectdesk.is_admin(),'isEmployee',projectdesk.has_kind(auth.uid(),'employee'),'isClient',projectdesk.has_kind(auth.uid(),'client'),
 'permissions',(select coalesce(jsonb_agg(permission),'[]') from jsonb_array_elements(projectdesk.permission_catalog()) as entries(permission) where public.work_can(permission#>>'{}')),
 'assignedRoles',projectdesk.assigned_roles(auth.uid()),
 'roles',coalesce((select jsonb_agg(jsonb_build_object('id',r.id::text,'name',r.name,'permission_id',p.id,'kind',p.kind,'permissions',p.permissions,'system_role',p.system_role,'version',p.version) order by r.name)
   from public.roles r join public.role_permissions p on p.role_id=r.id
   where public.work_can('roles.manage') or public.work_can('users.manage') or exists(select 1 from public.work_user_roles u where u.user_id=auth.uid() and u.role_id=r.id)),'[]'),
 'preferences',(select to_jsonb(p) from public.work_preferences p),
 'people',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.display_name,'employee',projectdesk.has_kind(p.id,'employee'),'client',projectdesk.has_kind(p.id,'client')) order by p.display_name) from public.profiles p where
 p.id=auth.uid() or public.work_can('users.manage') or public.work_can('projects.assign') or exists(select 1 from public.work_projects w where projectdesk.project_allowed(w.id,'view') and (p.id=w.lead_manager_id or p.id=any(w.developer_ids) or p.id=w.introduced_by or exists(select 1 from public.work_clients c where c.id=w.client_id and c.user_id=p.id)))),'[]'),
 'clients',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name)) from public.work_clients c where projectdesk.visible('clients',to_jsonb(c))),'[]'),
 'projects',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'title',p.title,'currency',p.currency,'progress_mode',p.progress_mode,'commission_trigger',p.commission_trigger,'can_progress',projectdesk.project_allowed(p.id,'progress'))) from public.work_projects p where projectdesk.project_allowed(p.id,'view')),'[]'),
 'permissionCatalog',case when public.work_can('roles.manage') then projectdesk.permission_catalog() else '[]'::jsonb end);
end $$;

create or replace function public.work_access() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Sign in required' using errcode='42501';end if;
 return jsonb_build_object('isAdmin',projectdesk.is_admin(),'isEmployee',projectdesk.has_kind(auth.uid(),'employee'),'isClient',projectdesk.has_kind(auth.uid(),'client'),
  'assignedRoles',projectdesk.assigned_roles(auth.uid()),
  'permissions',(select coalesce(jsonb_agg(permission),'[]') from jsonb_array_elements(projectdesk.permission_catalog()) as entries(permission) where public.work_can(permission#>>'{}')));
end $$;

create or replace function public.work_list(p_kind text,p_page integer default 1,p_search text default '') returns jsonb language plpgsql stable security definer set search_path='' as $$
declare tbl text; result jsonb; filter text;
begin
 if auth.uid() is null then raise exception 'Sign in required' using errcode='42501';end if;
 if p_kind='users' then
  if not public.work_can('users.manage') and not public.work_can('roles.manage') then raise exception 'User management permission required' using errcode='42501';end if;
  return (with matches as (select p.id,p.display_name,p.email,p.phone,p.role_id::text primary_role_id,case when coalesce(u.phone,'')<>'' then '+'||ltrim(u.phone,'+') else '' end login_phone,public.work_can_manage_credentials(p.id) can_credentials,coalesce((select jsonb_agg(u.role_id::text order by u.role_id) from public.work_user_roles u where u.user_id=p.id),'[]') role_ids from public.profiles p join auth.users u on u.id=p.id where strpos(lower(p.display_name||' '||p.email||' '||p.phone||' '||coalesce(u.phone,'')||' +'||ltrim(coalesce(u.phone,''),'+')),lower(trim(p_search)))>0),
   page as(select * from matches order by lower(display_name),id limit 50 offset (greatest(p_page,1)-1)*50)
   select jsonb_build_object('total',(select count(*) from matches),'rows',coalesce((select jsonb_agg(to_jsonb(page)) from page),'[]')));
 end if;
 tbl:=case p_kind when 'clients' then 'work_clients' when 'leads' then 'work_leads' when 'projects' then 'work_projects' when 'milestones' then 'work_milestones' when 'tickets' then 'work_requests' when 'requirements' then 'work_requests' when 'invoices' then 'work_invoices' when 'earnings' then 'work_earnings' else null end;
 if tbl is null then raise exception 'Unknown workspace module';end if;
 filter:=case when p_kind in('tickets','requirements') then format(' and t.kind=%L',case p_kind when 'tickets' then 'ticket' else 'requirement' end) else '' end;
 execute format('with matches as materialized(select t.* from public.%I t where projectdesk.visible($1,to_jsonb(t)) and strpos(lower(to_jsonb(t)::text),lower($2))>0 %s), page as(select * from matches order by created_at desc,id limit 50 offset $3) select jsonb_build_object(''total'',(select count(*) from matches),''rows'',coalesce((select jsonb_agg(to_jsonb(page)||projectdesk.related_details($1,to_jsonb(page))||jsonb_build_object(''can_edit'',projectdesk.action_allowed($1,to_jsonb(page),''edit''),''can_delete'',projectdesk.action_allowed($1,to_jsonb(page),''delete''),''can_progress'',case when $1=''projects'' then projectdesk.project_allowed(page.id,''progress'') else false end)) from page),''[]''))',tbl,filter)
 into result using case when p_kind in('tickets','requirements') then 'requests' else p_kind end,trim(coalesce(p_search,'')),(greatest(coalesce(p_page,1),1)-1)::bigint*50;
 return result;
end $$;

create or replace function public.work_save(p_kind text,p_record jsonb) returns uuid language plpgsql security definer set search_path='' as $$
#variable_conflict use_variable
declare
 uid uuid:=auth.uid(); rid uuid:=case when p_kind in('preferences','roles') then null else coalesce(nullif(p_record->>'id','')::uuid,gen_random_uuid()) end; old jsonb; tbl text; own boolean; permitted boolean;
 pref public.work_preferences; project public.work_projects; client public.work_clients; role public.role_permissions; earning public.work_earnings;
 project_id uuid; client_id uuid; manager uuid; developers uuid[]; source text; rate numeric; amount numeric; paid numeric; progress numeric;
 employee boolean; permission text; user_id uuid; status text; item jsonb; shared_role_id bigint; requested_name text; previous_name text; selected_roles bigint[];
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
  requested_name:=trim(coalesce(p_record->>'name',''));
  if length(requested_name) not between 1 and 80 or coalesce(p_record->>'kind','') not in('admin','employee','client','designation') then raise exception 'Enter a valid role name and type';end if;
  if jsonb_typeof(p_record->'permissions') is distinct from 'array' or exists(select 1 from jsonb_array_elements(p_record->'permissions') as entries(permission) where not (projectdesk.permission_catalog() @> jsonb_build_array(entries.permission))) then raise exception 'Unknown role permissions';end if;
  if not projectdesk.is_admin() and (p_record->>'kind'='admin' or exists(select 1 from jsonb_array_elements_text(p_record->'permissions') entry(permission) where not public.work_can(entry.permission))) then raise exception 'Cannot grant permissions you do not have' using errcode='42501';end if;
  select * into role from public.role_permissions where role_id=nullif(p_record->>'id','')::bigint for update;
  if found then
   rid:=role.id;
   if not projectdesk.can_manage_role(role.role_id) then raise exception 'You cannot manage a role with higher privileges' using errcode='42501';end if;
   if role.version is distinct from (p_record->>'version')::bigint then raise exception 'This role changed. Refresh and try again.';end if;
   select r.name into previous_name from public.roles r where r.id=role.role_id for update;
   if role.system_role and (previous_name<>requested_name or role.kind<>p_record->>'kind') then raise exception 'System role names and types cannot be changed';end if;
   if role.kind='admin' and p_record->>'kind'<>'admin' and exists(select 1 from public.work_user_roles u where u.user_id=uid and u.role_id=role.role_id)
    and not exists(select 1 from public.work_user_roles u join public.role_permissions p on p.role_id=u.role_id where u.user_id=uid and p.kind='admin' and p.role_id<>role.role_id) then raise exception 'Keep an Admin role on your own account';end if;
   if exists(select 1 from public.roles r where lower(trim(r.name))=lower(requested_name) and r.id<>role.role_id) then raise exception 'A role with this name already exists';end if;
   update public.roles set name=requested_name where id=role.role_id;
   update public.role_permissions set kind=p_record->>'kind',permissions=case when p_record->>'kind'='admin' then projectdesk.permission_catalog() else p_record->'permissions' end,version=version+1 where id=rid;
  else
   if nullif(p_record->>'id','') is not null then raise exception 'Role changed or no longer exists';end if;
   if exists(select 1 from public.roles r where lower(trim(r.name))=lower(requested_name)) then raise exception 'A role with this name already exists';end if;
   insert into public.roles(name) values(requested_name) returning id into shared_role_id;
   update public.role_permissions set kind=p_record->>'kind',permissions=case when p_record->>'kind'='admin' then projectdesk.permission_catalog() else p_record->'permissions' end where role_id=shared_role_id returning id into rid;
  end if;return rid;
 elsif p_kind='memberships' then
  if not public.work_can('roles.manage') then raise exception 'Role management permission required' using errcode='42501';end if;
  user_id:=(p_record->>'user_id')::uuid;
  perform 1 from public.profiles where id=user_id for update;if not found then raise exception 'User not found';end if;
  if not projectdesk.can_manage_user_roles(user_id) then raise exception 'You cannot manage an account with higher privileges' using errcode='42501';end if;
  if jsonb_typeof(p_record->'role_ids') is distinct from 'array' then raise exception 'Choose roles';end if;
  if exists(select 1 from jsonb_array_elements_text(p_record->'role_ids') entry(value) where value is null or value !~ '^[1-9][0-9]*$') then raise exception 'Invalid role ID';end if;
  select coalesce(array_agg(distinct value::bigint),'{}'::bigint[]) into selected_roles from jsonb_array_elements_text(p_record->'role_ids') entry(value);
  if exists(select 1 from unnest(selected_roles) entry(role_id) where not projectdesk.can_manage_role(entry.role_id)) then raise exception 'Unknown role or insufficient role permissions' using errcode='42501';end if;
  if user_id=uid and projectdesk.is_admin() and not exists(select 1 from public.role_permissions p where p.kind='admin' and p.role_id=any(selected_roles)) then raise exception 'Keep an Admin role on your own account';end if;
  insert into public.work_user_roles(user_id,role_id) select user_id,entry.role_id from unnest(selected_roles) entry(role_id) on conflict do nothing;
  delete from public.work_user_roles u where u.user_id=user_id and not u.role_id=any(selected_roles);
  perform projectdesk.refresh_primary_role(user_id);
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

create or replace function public.work_delete(p_kind text,p_id uuid,p_version bigint) returns void language plpgsql security definer set search_path='' as $$
#variable_conflict use_variable
declare tbl text; old jsonb; own boolean; project_id uuid; shared_role_id bigint;
begin
 if auth.uid() is null then raise exception 'Sign in required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('projectdesk:write',0));
 if p_kind='roles' then
  if not public.work_can('roles.manage') then raise exception 'Role management permission required';end if;
  select role_id into shared_role_id from public.role_permissions where id=p_id and version=p_version for update;
  if not found then raise exception 'Role changed or no longer exists';end if;
  if not projectdesk.can_manage_role(shared_role_id) then raise exception 'You cannot manage a role with higher privileges' using errcode='42501';end if;
  if exists(select 1 from public.role_permissions where role_id=shared_role_id and system_role) then raise exception 'System roles cannot be deleted';end if;
  if exists(select 1 from public.work_user_roles where role_id=shared_role_id) or exists(select 1 from public.profiles where role_id=shared_role_id) then raise exception 'Remove user assignments before deleting this role';end if;
  delete from public.roles where id=shared_role_id;return;
 end if;
 tbl:=case p_kind when 'clients' then 'work_clients' when 'leads' then 'work_leads' when 'projects' then 'work_projects' when 'milestones' then 'work_milestones' when 'tickets' then 'work_requests' when 'requirements' then 'work_requests' when 'invoices' then 'work_invoices' else null end;
 if tbl is null then raise exception 'This record cannot be deleted';end if;
 execute format('select to_jsonb(t) from public.%I t where id=$1 for update',tbl) into old using p_id;
 if old is null or (old->>'version')::bigint<>p_version then raise exception 'Record changed or no longer exists';end if;
 if p_kind in('tickets','requirements') and old->>'kind'<>(case p_kind when 'tickets' then 'ticket' else 'requirement' end) then raise exception 'Wrong request type';end if;
 if not projectdesk.visible(case when p_kind in('tickets','requirements') then 'requests' else p_kind end,old) then raise exception 'Record access denied';end if;
 project_id:=case p_kind when 'projects' then p_id else (old->>'project_id')::uuid end;
 own:=case when p_kind in('clients','leads') then (old->>'owner_id')::uuid=auth.uid() else projectdesk.owns_project(project_id) end;
 if p_kind='milestones' then
  if not projectdesk.project_allowed(project_id,'progress') then raise exception 'Progress permission required';end if;
 elsif not (public.work_can(p_kind||'.delete.all') or (public.work_can(p_kind||'.delete.own') and own)) then raise exception 'Delete permission required';end if;
 if p_kind in('projects','invoices') and exists(select 1 from public.work_earnings where work_earnings.project_id=project_id and paid) then raise exception 'Records with paid commissions must be retained';end if;
 if p_kind='projects' then
  -- Financial records and requests must be retained; cancel projects with history.
  if exists(select 1 from public.work_invoices where work_invoices.project_id=p_id) or exists(select 1 from public.work_requests where work_requests.project_id=p_id) then raise exception 'Cancel projects with invoices or requests instead of deleting them';end if;
  delete from public.work_earnings where work_earnings.project_id=p_id;delete from public.work_milestones where work_milestones.project_id=p_id;
 end if;
 execute format('delete from public.%I where id=$1',tbl) using p_id;
 if p_kind in('milestones','invoices') then perform projectdesk.recalculate(project_id);end if;
end $$;

create or replace function public.admin_users(p_page integer default 1,p_page_size integer default 25,p_search text default '')
returns jsonb language plpgsql stable security definer set search_path='' as $function$
begin
  if auth.uid() is null or not projectdesk.is_admin() then
    raise exception 'Administrator access required' using errcode='42501';
  end if;
  return (
    with matches as materialized(
      select p.id,p.display_name,p.email,p.phone,p.created_at,p.updated_at,
        coalesce(assigned.names,'Not assigned') role_name
      from public.profiles p left join lateral (select string_agg(r.name,', ' order by r.name) names from public.work_user_roles u join public.roles r on r.id=u.role_id where u.user_id=p.id) assigned on true
      where coalesce(trim(p_search),'')='' or
        strpos(lower(concat_ws(' ',p.display_name,p.email,p.phone,assigned.names)),lower(trim(p_search)))>0
    ), page as (
      select * from matches order by lower(display_name),id
      limit least(greatest(coalesce(p_page_size,25),1),100)
      offset (greatest(coalesce(p_page,1),1)::bigint-1)*least(greatest(coalesce(p_page_size,25),1),100)
    )
    select jsonb_build_object('total',(select count(*) from matches),'rows',coalesce((
      select jsonb_agg(to_jsonb(p)||jsonb_build_object('company_count',(
        select count(*) from public.companies c where c.created_by=p.id and c.deleted_at is null
      )) order by lower(p.display_name),p.id) from page p
    ),'[]'::jsonb))
  );
end;
$function$;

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
 if p_record->>'verificationRequested'='true' and not projectdesk.has_kind(p_user,'admin') then raise exception 'Only administrators can verify companies' using errcode='42501';end if;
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

revoke all on all functions in schema projectdesk from public,anon,authenticated;
revoke all on function careerdesk_internal.save_bundle(jsonb,uuid,boolean) from public,anon,authenticated;
revoke all on function public.admin_users(integer,integer,text) from public,anon;
grant execute on function public.admin_users(integer,integer,text) to authenticated;
notify pgrst,'reload schema';
commit;
