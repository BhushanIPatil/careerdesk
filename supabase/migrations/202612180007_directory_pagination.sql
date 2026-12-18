-- Hydrate private details only after selecting a page of company IDs.
create or replace function careerdesk_internal.directory_record(p_company public.companies)
returns jsonb language sql stable security definer set search_path='' as $function$
select c.source_data
  ||jsonb_build_object('status','Not applied','priority','Normal','role','','notes','','followup','','appliedDate','','followupDate','','extra','{}'::jsonb)
  ||coalesce(apps.items->0,'{}'::jsonb)
  ||jsonb_build_object('id',c.id,'name',c.name,'website',c.website,'careers',c.careers_url,'email',c.public_email,'linkedin',c.linkedin_url,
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

create or replace function careerdesk_internal.directory_matches(p_query jsonb)
returns table(id text) language sql stable security definer set search_path='' as $function$
 select c.id from public.companies c
 left join lateral (
   select a.*,s.name status_name from public.applications a
   join public.application_statuses s on s.id=a.application_status_id
   where a.company_id=c.id and a.user_id=(select auth.uid())
   order by a.updated_at desc,a.id limit 1
 ) app on true
 where (select auth.uid()) is not null
 and (case when p_query->>'scope' in('personal','tracked') then
   (p_query->>'scope'='personal' and c.created_by=(select auth.uid()))
   or exists(select 1 from public.applications a where a.company_id=c.id and a.user_id=(select auth.uid()))
   or exists(select 1 from public.contacts p where p.company_id=c.id and p.user_id=(select auth.uid()))
   or exists(select 1 from public."references" r where r.company_id=c.id and r.user_id=(select auth.uid()))
 else c.deleted_at is null end)
 and (not(p_query?'ids') or c.id in(select jsonb_array_elements_text(p_query->'ids')))
 and (coalesce(p_query->>'country','')='' or c.country=p_query->>'country')
 and (coalesce(p_query->>'category_id','')='' or c.category_id::text=p_query->>'category_id')
 and (coalesce(p_query->>'status','')='' or coalesce(app.status_name,'Not applied')=p_query->>'status')
 and (coalesce(p_query->>'priority','')='' or coalesce(app.priority,'Normal')=p_query->>'priority')
 and (not coalesce((p_query->>'mine')::boolean,false) or c.created_by=(select auth.uid()))
 and (not coalesce((p_query->>'due')::boolean,false) or
   (app.followup_on<=coalesce(nullif(p_query->>'today','')::date,current_date) and app.status_name not in('Rejected','Withdrawn','Offer')))
 and (not coalesce((p_query->>'hasContacts')::boolean,false) or
   exists(select 1 from public.contacts p where p.company_id=c.id and p.user_id=(select auth.uid())) or
   exists(select 1 from public."references" r where r.company_id=c.id and r.user_id=(select auth.uid())))
 and (coalesce(trim(p_query->>'search'),'')='' or
   strpos(lower(concat_ws(' ',c.name,c.country,c.city,c.industry,c.source_data->>'technologies',c.website,app.role,app.notes)),lower(trim(p_query->>'search')))>0 or
   exists(select 1 from public.contacts p where p.company_id=c.id and p.user_id=(select auth.uid()) and strpos(lower(concat_ws(' ',p.name,p.email,p.role)),lower(trim(p_query->>'search')))>0) or
   exists(select 1 from public."references" r where r.company_id=c.id and r.user_id=(select auth.uid()) and strpos(lower(concat_ws(' ',r.name,r.email,r.relationship)),lower(trim(p_query->>'search')))>0));
$function$;

create or replace function public.directory_page(p_query jsonb default '{}',p_page integer default 1,p_page_size integer default 50)
returns jsonb language sql stable security definer set search_path='' as $function$
 with matches as materialized(select id from careerdesk_internal.directory_matches(p_query)),
 page as (
   select c.id,row_number() over(order by
     case when p_query->>'sort'='updated' then c.updated_at end desc nulls last,
     case when p_query->>'sort'='followup' then (select a.followup_on from public.applications a where a.company_id=c.id and a.user_id=(select auth.uid()) order by a.updated_at desc,a.id limit 1) end asc nulls last,
     lower(c.name),c.id) ordinal
   from matches m join public.companies c on c.id=m.id order by ordinal
   limit least(greatest(coalesce(p_page_size,50),1),500)
   offset (greatest(coalesce(p_page,1),1)::bigint-1)*least(greatest(coalesce(p_page_size,50),1),500)
 )
 select jsonb_build_object('total',(select count(*) from matches),'rows',coalesce((
   select jsonb_agg(careerdesk_internal.directory_record(c) order by p.ordinal)
   from page p join public.companies c on c.id=p.id),'[]'::jsonb));
$function$;

create or replace function public.directory_summary(p_today date default current_date)
returns jsonb language sql stable security definer set search_path='' as $function$
 with my_apps as materialized (
   select a.*,s.name status_name from public.applications a join public.application_statuses s on s.id=a.application_status_id where a.user_id=(select auth.uid())
 ), due as materialized(select * from my_apps where followup_on<=p_today and status_name not in('Rejected','Withdrawn','Offer')),
 countries as (select country,count(*) n from public.companies where deleted_at is null and country<>'' group by country)
 select jsonb_build_object(
   'companyCount',(select count(*) from public.companies where deleted_at is null),
   'applicationCount',(select count(*) from my_apps),
   'statusCounts',coalesce((select jsonb_object_agg(status_name,n) from(select status_name,count(*) n from my_apps group by status_name)s),'{}'),
   'contactCount',(select count(*) from public.contacts where user_id=(select auth.uid())),
   'referenceCount',(select count(*) from public."references" where user_id=(select auth.uid())),
   'dueCount',(select count(*) from due),
   'dueRows',coalesce((select jsonb_agg(careerdesk_internal.directory_record(c)||careerdesk_internal.application_json(original)||jsonb_build_object('id',c.id,'applicationId',a.id,'applicationVersion',a.version::text)) from(select * from due order by followup_on,id limit 5)a join public.applications original on original.id=a.id and original.user_id=a.user_id join public.companies c on c.id=a.company_id),'[]'),
   'countries',coalesce((select jsonb_agg(country order by country) from countries),'[]'),
   'countryTotals',coalesce((select jsonb_agg(jsonb_build_array(country,n) order by n desc,country) from(select * from countries order by n desc,country limit 5)c),'[]')
 ) where (select auth.uid()) is not null;
$function$;
revoke all on function careerdesk_internal.directory_record(public.companies),careerdesk_internal.directory_matches(jsonb) from public,anon,authenticated;
revoke all on function public.directory_page(jsonb,integer,integer),public.directory_summary(date) from public,anon;
grant execute on function public.directory_page(jsonb,integer,integer),public.directory_summary(date) to authenticated;
notify pgrst,'reload schema';
