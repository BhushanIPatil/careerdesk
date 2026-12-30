-- Independent project/client workspace. No CareerDesk company records are changed.
create schema projectdesk;
revoke all on schema projectdesk from public,anon,authenticated;

create table public.work_roles (
 id uuid primary key default gen_random_uuid(), name text not null unique check(length(trim(name)) between 1 and 80),
 kind text not null check(kind in('admin','employee','client','designation')), permissions jsonb not null default '[]' check(jsonb_typeof(permissions)='array'),
 system_role boolean not null default false, version bigint not null default 1
);
create table public.work_user_roles (
 user_id uuid references public.profiles(id) on delete cascade, role_id uuid references public.work_roles(id) on delete cascade,
 primary key(user_id,role_id)
);
create table public.work_preferences (
 id boolean primary key default true check(id), employee_rate numeric(5,2) not null default 15 check(employee_rate between 0 and 100),
 client_rate numeric(5,2) not null default 10 check(client_rate between 0 and 100),
 commission_trigger text not null default 'manual' check(commission_trigger in('manual','project_completed','invoice_paid')),
 progress_mode text not null default 'percentage' check(progress_mode in('percentage','milestones')),
 currency text not null default 'INR' check(currency ~ '^[A-Z]{3}$'), invoice_prefix text not null default 'INV' check(length(invoice_prefix) between 1 and 20),
 invoice_due_days integer not null default 30 check(invoice_due_days between 0 and 365), partial_payments boolean not null default true,
 project_policy text not null default '', version bigint not null default 1
);
insert into public.work_preferences default values;
create table public.work_clients (
 id uuid primary key default gen_random_uuid(), name text not null check(length(trim(name)) between 1 and 300),
 email text not null default '', phone text not null default '', user_id uuid references public.profiles(id),
 owner_id uuid not null references public.profiles(id), notes text not null default '',
 version bigint not null default 1, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.work_leads (
 id uuid primary key default gen_random_uuid(), title text not null check(length(trim(title)) between 1 and 300),
 owner_id uuid not null references public.profiles(id), client_id uuid not null references public.work_clients(id),
 description text not null default '', amount numeric(14,2) not null default 0 check(amount>=0),
 status text not null default 'New' check(status in('New','Contacted','Qualified','Won','Lost')),
 version bigint not null default 1, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.work_projects (
 id uuid primary key default gen_random_uuid(), title text not null check(length(trim(title)) between 1 and 300),
 description text not null default '', client_id uuid not null references public.work_clients(id), lead_id uuid references public.work_leads(id),
 introduced_by uuid not null references public.profiles(id), origin text not null check(origin in('employee','client')),
 lead_manager_id uuid references public.profiles(id), developer_ids uuid[] not null default '{}',
 amount numeric(14,2) not null default 0 check(amount>=0), currency text not null check(currency ~ '^[A-Z]{3}$'),
 status text not null default 'New' check(status in('New','In progress','On hold','Completed','Cancelled')),
 progress numeric(5,2) not null default 0 check(progress between 0 and 100),
 policy text not null default '', commission_trigger text not null check(commission_trigger in('manual','project_completed','invoice_paid')),
 progress_mode text not null check(progress_mode in('percentage','milestones')),
 version bigint not null default 1, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.work_milestones (
 id uuid primary key default gen_random_uuid(), project_id uuid not null references public.work_projects(id),
 title text not null check(length(trim(title)) between 1 and 300), completed boolean not null default false,
 version bigint not null default 1, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.work_requests (
 id uuid primary key default gen_random_uuid(), project_id uuid not null references public.work_projects(id),
 kind text not null check(kind in('ticket','requirement')), title text not null check(length(trim(title)) between 1 and 300),
 description text not null default '', owner_id uuid not null references public.profiles(id),
 status text not null default 'Open' check(status in('Open','In progress','Resolved','Closed')), response text not null default '',
 version bigint not null default 1, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.work_invoices (
 id uuid primary key default gen_random_uuid(), project_id uuid not null references public.work_projects(id),
 number text not null unique, amount numeric(14,2) not null check(amount>0), paid_amount numeric(14,2) not null default 0 check(paid_amount>=0 and paid_amount<=amount),
 issued_on date not null default current_date, due_on date not null, notes text not null default '',
 version bigint not null default 1, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),check(due_on>=issued_on)
);
create table public.work_earnings (
 id uuid primary key default gen_random_uuid(), project_id uuid not null unique references public.work_projects(id),
 beneficiary_id uuid not null references public.profiles(id), rate numeric(5,2) not null check(rate between 0 and 100),
 amount numeric(14,2) not null check(amount>=0), eligible boolean not null default false, paid boolean not null default false,
 paid_on date, payment_reference text not null default '',
 version bigint not null default 1, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 check(not paid or (eligible and paid_on is not null and length(trim(payment_reference))>0))
);
create index work_projects_client on public.work_projects(client_id);
create index work_projects_manager on public.work_projects(lead_manager_id);
create index work_projects_introducer on public.work_projects(introduced_by);
create index work_clients_owner on public.work_clients(owner_id);
create index work_requests_project on public.work_requests(project_id);
create index work_invoices_project on public.work_invoices(project_id);
create index work_milestones_project on public.work_milestones(project_id);
create index work_earnings_beneficiary on public.work_earnings(beneficiary_id);

create function projectdesk.permission_catalog() returns jsonb language sql immutable set search_path='' as $$
 select jsonb_build_array(
 'clients.view.own','clients.view.all','clients.create','clients.edit.own','clients.edit.all','clients.delete.own','clients.delete.all',
 'leads.view.own','leads.view.all','leads.create','leads.edit.own','leads.edit.all','leads.delete.own','leads.delete.all',
 'projects.view.own','projects.view.all','projects.create','projects.edit.own','projects.edit.all','projects.assign','projects.progress.own','projects.progress.all','projects.delete.own','projects.delete.all',
 'tickets.view.own','tickets.view.all','tickets.create','tickets.edit.own','tickets.edit.all','tickets.delete.own','tickets.delete.all',
 'requirements.view.own','requirements.view.all','requirements.create','requirements.edit.own','requirements.edit.all','requirements.delete.own','requirements.delete.all',
 'invoices.view.own','invoices.view.all','invoices.create','invoices.edit.own','invoices.edit.all','invoices.delete.own','invoices.delete.all',
 'earnings.view.own','earnings.view.all','earnings.manage','users.manage','roles.manage','preferences.manage')
$$;
insert into public.work_roles(name,kind,permissions,system_role) values
 ('Admin','admin',projectdesk.permission_catalog(),true),
 ('Employee','employee','["clients.view.own","clients.create","clients.edit.own","leads.view.own","leads.create","leads.edit.own","projects.view.own","projects.create","projects.edit.own","projects.progress.own","tickets.view.own","tickets.create","tickets.edit.own","requirements.view.own","requirements.create","requirements.edit.own","invoices.view.own","earnings.view.own"]',true),
 ('Client','client','["clients.view.own","clients.create","projects.view.own","projects.create","tickets.view.own","tickets.create","requirements.view.own","requirements.create","invoices.view.own","earnings.view.own"]',true),
 ('Lead Generator','designation','[]',true),('Developer','designation','[]',true),('Manager','designation','[]',true),('Accountant','designation','[]',true);

create function projectdesk.is_admin() returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and (exists(select 1 from public.profiles p join public.roles r on r.id=p.role_id where p.id=auth.uid() and lower(trim(r.name))='admin')
 or exists(select 1 from public.work_user_roles u join public.work_roles r on r.id=u.role_id where u.user_id=auth.uid() and r.kind='admin'))
$$;
create function projectdesk.has_kind(p_user uuid,p_kind text) returns boolean language sql stable security definer set search_path='' as $$
 select (p_user=auth.uid() and projectdesk.is_admin() and p_kind='employee') or exists(
 select 1 from public.work_user_roles u join public.work_roles r on r.id=u.role_id where u.user_id=p_user and (r.kind=p_kind or (r.kind='admin' and p_kind='employee')))
 or (p_kind='employee' and exists(select 1 from public.profiles p join public.roles r on r.id=p.role_id where p.id=p_user and lower(trim(r.name))='admin'))
$$;
create function public.work_can(p_permission text) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and (projectdesk.is_admin() or exists(select 1 from public.work_user_roles u join public.work_roles r on r.id=u.role_id where u.user_id=auth.uid() and r.permissions ? p_permission))
$$;
create function public.work_can_manage_credentials(p_user uuid) returns boolean language sql stable security definer set search_path='' as $$
 select public.work_can('users.manage') and exists(select 1 from public.profiles where id=p_user)
 and (not exists(select 1 from public.profiles p join public.roles r on r.id=p.role_id where p.id=p_user and lower(trim(r.name))='admin')
  or exists(select 1 from public.profiles p join public.roles r on r.id=p.role_id where p.id=auth.uid() and lower(trim(r.name))='admin'))
 and (projectdesk.is_admin() or (
  not exists(select 1 from public.work_user_roles u join public.work_roles r on r.id=u.role_id where u.user_id=p_user and r.kind='admin')
  and not exists(select 1 from public.work_user_roles u join public.work_roles r on r.id=u.role_id cross join lateral jsonb_array_elements_text(r.permissions) as entries(permission) where u.user_id=p_user and not public.work_can(entries.permission))))
$$;
create function projectdesk.owns_project(p_id uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.work_projects p join public.work_clients c on c.id=p.client_id where p.id=p_id and
 (p.introduced_by=auth.uid() or p.lead_manager_id=auth.uid() or auth.uid()=any(p.developer_ids) or c.user_id=auth.uid()))
$$;
create function projectdesk.project_allowed(p_id uuid,p_action text) returns boolean language sql stable security definer set search_path='' as $$
 select public.work_can('projects.'||p_action||'.all') or (public.work_can('projects.'||p_action||'.own') and projectdesk.owns_project(p_id))
$$;
create function projectdesk.visible(p_kind text,p_row jsonb) returns boolean language plpgsql stable security definer set search_path='' as $$
declare own boolean; permission text;
begin
 if auth.uid() is null then return false;end if;
 if p_kind='projects' then return projectdesk.project_allowed((p_row->>'id')::uuid,'view');end if;
 if p_kind='milestones' then return projectdesk.project_allowed((p_row->>'project_id')::uuid,'view');end if;
 if p_kind='clients' then
  own:=(p_row->>'owner_id')::uuid=auth.uid() or (p_row->>'user_id')::uuid=auth.uid() or exists(select 1 from public.work_projects p where p.client_id=(p_row->>'id')::uuid and projectdesk.owns_project(p.id));
 elsif p_kind='leads' then own:=(p_row->>'owner_id')::uuid=auth.uid();
 elsif p_kind='earnings' then own:=(p_row->>'beneficiary_id')::uuid=auth.uid();
 else own:=projectdesk.owns_project((p_row->>'project_id')::uuid);end if;
 permission:=case when p_kind='requests' then case when p_row->>'kind'='ticket' then 'tickets' else 'requirements' end else p_kind end;
 return public.work_can(permission||'.view.all') or (public.work_can(permission||'.view.own') and coalesce(own,false));
end $$;

create function projectdesk.recalculate(p_project uuid) returns void language plpgsql set search_path='' as $$
declare p public.work_projects; pref public.work_preferences; ready boolean;
begin
 select * into p from public.work_projects where id=p_project for update;
 if p.progress_mode='milestones' then
  update public.work_projects set progress=coalesce((select round(100.0*count(*) filter(where completed)/nullif(count(*),0),2) from public.work_milestones where project_id=p.id),0),version=version+1,updated_at=now() where id=p.id;
 end if;
 ready:=p.status<>'Cancelled' and case p.commission_trigger when 'project_completed' then p.status='Completed' when 'invoice_paid' then
  p.amount>0 and coalesce((select sum(paid_amount) from public.work_invoices where project_id=p.id),0)>=p.amount else false end;
 if p.status='Cancelled' then
  update public.work_earnings set eligible=false,version=version+1,updated_at=now() where project_id=p.id and not paid and eligible;
 elsif p.commission_trigger<>'manual' then
  update public.work_earnings set eligible=ready,version=version+1,updated_at=now() where project_id=p.id and not paid and eligible is distinct from ready;
 end if;
end $$;

create function public.work_context() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Sign in required' using errcode='42501';end if;
 return jsonb_build_object('isAdmin',projectdesk.is_admin(),'isEmployee',projectdesk.has_kind(auth.uid(),'employee'),'isClient',projectdesk.has_kind(auth.uid(),'client'),
 'permissions',(select coalesce(jsonb_agg(permission),'[]') from jsonb_array_elements(projectdesk.permission_catalog()) as entries(permission) where public.work_can(permission#>>'{}')),
 'roles',coalesce((select jsonb_agg(to_jsonb(r) order by r.name) from public.work_roles r where public.work_can('roles.manage') or public.work_can('users.manage') or exists(select 1 from public.work_user_roles u where u.user_id=auth.uid() and u.role_id=r.id)),'[]'),
 'preferences',(select to_jsonb(p) from public.work_preferences p),
 'people',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.display_name,'employee',projectdesk.has_kind(p.id,'employee'),'client',projectdesk.has_kind(p.id,'client')) order by p.display_name) from public.profiles p where
 p.id=auth.uid() or public.work_can('users.manage') or public.work_can('projects.assign') or exists(select 1 from public.work_projects w where projectdesk.project_allowed(w.id,'view') and (p.id=w.lead_manager_id or p.id=any(w.developer_ids) or p.id=w.introduced_by or exists(select 1 from public.work_clients c where c.id=w.client_id and c.user_id=p.id)))),'[]'),
 'clients',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name)) from public.work_clients c where projectdesk.visible('clients',to_jsonb(c))),'[]'),
 'projects',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'title',p.title,'currency',p.currency,'progress_mode',p.progress_mode,'commission_trigger',p.commission_trigger,'can_progress',projectdesk.project_allowed(p.id,'progress'))) from public.work_projects p where projectdesk.project_allowed(p.id,'view')),'[]'),
 'permissionCatalog',case when public.work_can('roles.manage') then projectdesk.permission_catalog() else '[]'::jsonb end);
end $$;

create function projectdesk.action_allowed(p_kind text,p_row jsonb,p_action text) returns boolean language plpgsql stable security definer set search_path='' as $$
declare own boolean; module text;
begin
 if not projectdesk.visible(p_kind,p_row) then return false;end if;
 if p_kind='milestones' then return projectdesk.project_allowed((p_row->>'project_id')::uuid,'progress');end if;
 if p_kind='earnings' then return p_action='edit' and public.work_can('earnings.manage') and not (p_row->>'paid')::boolean;end if;
 module:=case when p_kind='requests' then case p_row->>'kind' when 'ticket' then 'tickets' else 'requirements' end else p_kind end;
 own:=case when p_kind in('clients','leads') then (p_row->>'owner_id')::uuid=auth.uid() when p_kind='projects' then projectdesk.owns_project((p_row->>'id')::uuid) else projectdesk.owns_project((p_row->>'project_id')::uuid) end;
 return public.work_can(module||'.'||p_action||'.all') or (coalesce(own,false) and public.work_can(module||'.'||p_action||'.own'));
end $$;

create function projectdesk.related_details(p_kind text,p_row jsonb) returns jsonb language sql stable security definer set search_path='' as $$
 select case when p_kind in('requests','milestones','invoices','earnings') then coalesce((
  select jsonb_build_object('project_title',p.title,'project_currency',p.currency,'commission_trigger',p.commission_trigger)
  from public.work_projects p where p.id=(p_row->>'project_id')::uuid),'{}'::jsonb) else '{}'::jsonb end
 ||case when p_kind='earnings' then jsonb_build_object('beneficiary_name',(select display_name from public.profiles where id=(p_row->>'beneficiary_id')::uuid)) else '{}'::jsonb end
$$;

create function public.work_list(p_kind text,p_page integer default 1,p_search text default '') returns jsonb language plpgsql stable security definer set search_path='' as $$
declare tbl text; result jsonb; filter text;
begin
 if auth.uid() is null then raise exception 'Sign in required' using errcode='42501';end if;
 if p_kind='users' then
  if not public.work_can('users.manage') and not public.work_can('roles.manage') then raise exception 'User management permission required' using errcode='42501';end if;
  return (with matches as (select p.id,p.display_name,p.email,p.phone,public.work_can_manage_credentials(p.id) can_credentials,coalesce((select jsonb_agg(u.role_id) from public.work_user_roles u where u.user_id=p.id),'[]') role_ids from public.profiles p where strpos(lower(p.display_name||' '||p.email),lower(trim(p_search)))>0),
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

create function public.work_save(p_kind text,p_record jsonb) returns uuid language plpgsql security definer set search_path='' as $$
#variable_conflict use_variable
declare
 uid uuid:=auth.uid(); rid uuid:=case when p_kind='preferences' then null else coalesce(nullif(p_record->>'id','')::uuid,gen_random_uuid()) end; old jsonb; tbl text; own boolean; permitted boolean;
 pref public.work_preferences; project public.work_projects; client public.work_clients; role public.work_roles; earning public.work_earnings;
 project_id uuid; client_id uuid; manager uuid; developers uuid[]; source text; rate numeric; amount numeric; paid numeric; progress numeric;
 employee boolean; permission text; user_id uuid; status text; item jsonb;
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
  if earning.paid and (amount<>(old->>'amount')::numeric or status='Cancelled' or p_record->>'currency' is distinct from old->>'currency') then raise exception 'Paid commission projects cannot change their amount, currency or be cancelled';end if;
  insert into public.work_projects(id,title,description,client_id,lead_id,introduced_by,origin,lead_manager_id,developer_ids,amount,currency,status,progress,policy,commission_trigger,progress_mode)
   values(rid,trim(p_record->>'title'),coalesce(p_record->>'description',''),client_id,nullif(p_record->>'lead_id','')::uuid,uid,source,manager,developers,amount,coalesce(old->>'currency',pref.currency),status,progress,coalesce(p_record->>'policy',pref.project_policy),coalesce(old->>'commission_trigger',pref.commission_trigger),coalesce(old->>'progress_mode',pref.progress_mode))
   on conflict(id) do update set title=excluded.title,description=excluded.description,client_id=excluded.client_id,lead_id=excluded.lead_id,lead_manager_id=excluded.lead_manager_id,developer_ids=excluded.developer_ids,amount=excluded.amount,status=excluded.status,progress=excluded.progress,policy=excluded.policy,version=work_projects.version+1,updated_at=now();
  rate:=case source when 'employee' then pref.employee_rate else pref.client_rate end;
  insert into public.work_earnings(project_id,beneficiary_id,rate,amount) values(rid,uid,rate,round(amount*rate/100,2))
   on conflict on constraint work_earnings_project_id_key do update set amount=round(amount*work_earnings.rate/100,2),version=work_earnings.version+1,updated_at=now() where not work_earnings.paid;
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

create function public.work_delete(p_kind text,p_id uuid,p_version bigint) returns void language plpgsql security definer set search_path='' as $$
#variable_conflict use_variable
declare tbl text; old jsonb; own boolean; project_id uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('projectdesk:write',0));
 if p_kind='roles' then
  if not public.work_can('roles.manage') then raise exception 'Role management permission required';end if;
  if exists(select 1 from public.work_roles where id=p_id and system_role) then raise exception 'System roles cannot be deleted';end if;
  if exists(select 1 from public.work_user_roles where role_id=p_id) then raise exception 'Remove user assignments before deleting this role';end if;
  delete from public.work_roles where id=p_id and version=p_version;if not found then raise exception 'Role changed or no longer exists';end if;return;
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

-- Tables are deliberately not exposed for direct writes or reads. Every public
-- entry point checks the authenticated user's combined role permissions.
do $$ declare t text;begin
 foreach t in array array['work_roles','work_user_roles','work_preferences','work_clients','work_leads','work_projects','work_milestones','work_requests','work_invoices','work_earnings'] loop
  execute format('alter table public.%I enable row level security',t);
  execute format('revoke all on public.%I from public,anon,authenticated',t);
 end loop;
end $$;
revoke all on all functions in schema projectdesk from public,anon,authenticated;
revoke all on function public.work_can(text),public.work_can_manage_credentials(uuid),public.work_context(),public.work_list(text,integer,text),public.work_save(text,jsonb),public.work_delete(text,uuid,bigint) from public,anon;
grant execute on function public.work_can(text),public.work_can_manage_credentials(uuid),public.work_context(),public.work_list(text,integer,text),public.work_save(text,jsonb),public.work_delete(text,uuid,bigint) to authenticated;
notify pgrst,'reload schema';
