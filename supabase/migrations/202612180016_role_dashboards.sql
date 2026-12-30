-- Role-specific read models. Company ownership and write rules stay intact.
create function public.work_access() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Sign in required' using errcode='42501';end if;
 return jsonb_build_object('isAdmin',projectdesk.is_admin(),'isEmployee',projectdesk.has_kind(auth.uid(),'employee'),'isClient',projectdesk.has_kind(auth.uid(),'client'),
  'permissions',(select coalesce(jsonb_agg(permission),'[]') from jsonb_array_elements(projectdesk.permission_catalog()) as entries(permission) where public.work_can(permission#>>'{}')));
end $$;

create function public.admin_companies_dashboard(p_page integer default 1,p_search text default '')
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not projectdesk.is_admin() then raise exception 'Administrator access required' using errcode='42501';end if;
 return (
  with companies as materialized (
   select c.*,coalesce(p.display_name,'Former member') owner_name,coalesce(p.email,'') owner_email
   from public.companies c left join public.profiles p on p.id=c.created_by where c.deleted_at is null
  ), applications as materialized (
   select a.value application from companies c cross join lateral jsonb_array_elements(c.applications) a
  ), matches as materialized (
   select * from companies c where strpos(lower(concat_ws(' ',c.name,c.website,c.address,c.owner_name,c.owner_email)),lower(trim(coalesce(p_search,''))))>0
  ), page as (
   select * from matches order by updated_at desc,id limit 25 offset (greatest(coalesce(p_page,1),1)::bigint-1)*25
  )
  select jsonb_build_object(
   'summary',jsonb_build_object('companies',(select count(*) from companies),'contributors',(select count(distinct created_by) from companies),
    'applications',(select count(*) from applications),'interviews',(select count(*) from applications where application->>'status'='Interview'),
    'offers',(select count(*) from applications where application->>'status'='Offer'),
    'archived',(select count(*) from public.companies where deleted_at is not null),
    'statusCounts',coalesce((select jsonb_object_agg(status,n) from (select coalesce(application->>'status','Not applied') status,count(*) n from applications group by 1) s),'{}')),
   'total',(select count(*) from matches),
   'rows',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'website',c.website,'linkedin',c.linkedin_url,'address',c.address,
    'ownerName',c.owner_name,'ownerEmail',c.owner_email,'updatedAt',c.updated_at,'applications',c.applications,'contacts',c.contacts,'references',c."references") order by c.updated_at desc,c.id) from page c),'[]')
  )
 );
end $$;

create function public.work_dashboard(p_role text,p_page integer default 1,p_search text default '',p_status text default 'active')
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Sign in required' using errcode='42501';end if;
 if p_role='admin' then
  if not projectdesk.is_admin() then raise exception 'Administrator access required' using errcode='42501';end if;
 elsif p_role in('employee','client') then
  if not projectdesk.has_kind(auth.uid(),p_role) then raise exception 'This dashboard requires the corresponding role' using errcode='42501';end if;
 else raise exception 'Unknown dashboard role';end if;
 return (
  with projects as materialized (
   select p.*,c.name client_name,coalesce(m.display_name,'Not assigned') manager_name,
    coalesce((select string_agg(d.display_name,', ' order by d.display_name) from public.profiles d where d.id=any(p.developer_ids)),'') developers
   from public.work_projects p join public.work_clients c on c.id=p.client_id left join public.profiles m on m.id=p.lead_manager_id
   where p_role='admin' or (projectdesk.project_allowed(p.id,'view') and (
    (p_role='employee' and (p.lead_manager_id=auth.uid() or auth.uid()=any(p.developer_ids) or (p.introduced_by=auth.uid() and p.origin='employee')))
    or (p_role='client' and (c.user_id=auth.uid() or (p.introduced_by=auth.uid() and p.origin='client')))))
  ), requests as materialized (
   select r.*,p.title project_title from public.work_requests r join projects p on p.id=r.project_id
   where p_role='admin' or projectdesk.visible('requests',to_jsonb(r))
  ), active_requests as materialized (select * from requests where status in('Open','In progress')),
  matches as materialized (
   select * from projects p where
    (p_status='all' or (p_status='active' and p.status in('New','In progress','On hold')) or p.status=p_status)
    and strpos(lower(concat_ws(' ',p.title,p.client_name,p.manager_name,p.developers)),lower(trim(coalesce(p_search,''))))>0
  ), page as (select * from matches order by updated_at desc,id limit 20 offset (greatest(coalesce(p_page,1),1)::bigint-1)*20),
  amounts as (
   select currency,sum(amount) amount from projects where status<>'Cancelled' group by currency
  ), invoices as (
   select i.*,p.currency from public.work_invoices i join projects p on p.id=i.project_id where p_role='admin' or projectdesk.visible('invoices',to_jsonb(i))
  )
  select jsonb_build_object('role',p_role,
   'summary',jsonb_build_object('projects',(select count(*) from projects),'activeProjects',(select count(*) from projects where status in('New','In progress','On hold')),
    'completedProjects',(select count(*) from projects where status='Completed'),
    'averageProgress',(select coalesce(round(avg(progress) filter(where status in('New','In progress','On hold')),1),0) from projects),
    'activeTickets',(select count(*) from active_requests where kind='ticket'),'activeRequirements',(select count(*) from active_requests where kind='requirement'),
    'clients',case when p_role='admin' then (select count(*) from public.work_clients) else (select count(distinct client_id) from projects) end,
    'leads',case when p_role='admin' then (select count(*) from public.work_leads) else null end,
    'amounts',coalesce((select jsonb_agg(to_jsonb(a) order by currency) from amounts a),'[]'),
    'invoiceTotals',coalesce((select jsonb_agg(to_jsonb(t) order by currency) from (select currency,sum(amount) invoiced,sum(paid_amount) received,sum(amount-paid_amount) outstanding from invoices group by currency) t),'[]'),
    'earnings',case when p_role='admin' then coalesce((select jsonb_agg(to_jsonb(t) order by currency) from (
     select p.currency,sum(e.amount) total,sum(e.amount) filter(where e.eligible and not e.paid) payable,sum(e.amount) filter(where e.paid) paid
     from public.work_earnings e join projects p on p.id=e.project_id group by p.currency) t),'[]') else '[]'::jsonb end),
   'total',(select count(*) from matches),
   'rows',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'title',p.title,'client',p.client_name,'leadManager',p.manager_name,'developers',p.developers,
    'amount',p.amount,'currency',p.currency,'status',p.status,'progress',p.progress,
    'activeTickets',(select count(*) from active_requests r where r.project_id=p.id and r.kind='ticket'),
    'activeRequirements',(select count(*) from active_requests r where r.project_id=p.id and r.kind='requirement')) order by p.updated_at desc,p.id) from page p),'[]'),
   'requests',coalesce((select jsonb_agg(to_jsonb(r) order by r.updated_at desc,r.id) from (
    select id,title,project_title,kind,status,updated_at from (
     select a.*,row_number() over(partition by kind order by updated_at desc,id) recent_order from active_requests a
    ) recent where recent_order<=5
   ) r),'[]')
  )
 );
end $$;

revoke all on function public.work_access(),public.admin_companies_dashboard(integer,text),public.work_dashboard(text,integer,text,text) from public,anon;
grant execute on function public.work_access(),public.admin_companies_dashboard(integer,text),public.work_dashboard(text,integer,text,text) to authenticated;
notify pgrst,'reload schema';
