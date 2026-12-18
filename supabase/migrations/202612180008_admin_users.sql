-- Only users assigned the Admin role in Supabase may read this list.
create or replace function public.admin_users(p_page integer default 1,p_page_size integer default 25,p_search text default '')
returns jsonb language plpgsql stable security definer set search_path='' as $function$
begin
  if auth.uid() is null or not exists(
    select 1 from public.profiles p join public.roles r on r.id=p.role_id
    where p.id=auth.uid() and lower(trim(r.name))='admin'
  ) then
    raise exception 'Administrator access required' using errcode='42501';
  end if;
  return (
    with matches as materialized(
      select p.id,p.display_name,p.email,p.phone,p.created_at,p.updated_at,
        coalesce(r.name,'Not assigned') role_name
      from public.profiles p left join public.roles r on r.id=p.role_id
      where coalesce(trim(p_search),'')='' or
        strpos(lower(concat_ws(' ',p.display_name,p.email,p.phone,r.name)),lower(trim(p_search)))>0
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
revoke all on function public.admin_users(integer,integer,text) from public,anon;
grant execute on function public.admin_users(integer,integer,text) to authenticated;
notify pgrst,'reload schema';
