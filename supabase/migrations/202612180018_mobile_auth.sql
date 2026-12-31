-- Populate the initial contact number for phone-authenticated users.
create or replace function public.sync_user_profile() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  insert into public.profiles(id,display_name,email,phone) values(new.id,
    left(coalesce(nullif(trim(new.raw_user_meta_data->>'full_name'),''),'Member '||left(new.id::text,6)),100),
    coalesce(new.email,''),case when coalesce(new.phone,'')<>'' then '+'||ltrim(new.phone,'+') else '' end)
  on conflict(id) do update set email=excluded.email,updated_at=clock_timestamp();
  return new;
end; $$;

update public.profiles p set phone='+'||ltrim(u.phone,'+')
from auth.users u where u.id=p.id and p.phone='' and coalesce(u.phone,'')<>'';

-- Keep login numbers searchable even if a user edits their contact number.
create or replace function public.work_list(p_kind text,p_page integer default 1,p_search text default '') returns jsonb language plpgsql stable security definer set search_path='' as $$
declare tbl text; result jsonb; filter text;
begin
 if auth.uid() is null then raise exception 'Sign in required' using errcode='42501';end if;
 if p_kind='users' then
  if not public.work_can('users.manage') and not public.work_can('roles.manage') then raise exception 'User management permission required' using errcode='42501';end if;
  return (with matches as (select p.id,p.display_name,p.email,p.phone,case when coalesce(u.phone,'')<>'' then '+'||ltrim(u.phone,'+') else '' end login_phone,public.work_can_manage_credentials(p.id) can_credentials,coalesce((select jsonb_agg(u.role_id) from public.work_user_roles u where u.user_id=p.id),'[]') role_ids from public.profiles p join auth.users u on u.id=p.id where strpos(lower(p.display_name||' '||p.email||' '||p.phone||' '||coalesce(u.phone,'')||' +'||ltrim(coalesce(u.phone,''),'+')),lower(trim(p_search)))>0),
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
