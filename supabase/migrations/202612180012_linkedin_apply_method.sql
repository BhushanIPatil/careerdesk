-- Support LinkedIn applications separately from LinkedIn messages.
create or replace function careerdesk_internal.application_methods(p_methods jsonb)
returns jsonb language plpgsql immutable set search_path='' as $function$
declare method jsonb;begin
  if jsonb_typeof(p_methods) is distinct from 'array' then raise exception 'Application methods must be a list';end if;
  if jsonb_array_length(p_methods)>100 then raise exception 'Too many application methods';end if;
  for method in select value from jsonb_array_elements(p_methods) loop
    if jsonb_typeof(method) is distinct from 'object' then raise exception 'Invalid application method';end if;
    if exists(select 1 from unnest(array['id','type','reference','date','notes']) as fields(key) where jsonb_typeof(method->key) is distinct from 'string') then raise exception 'Invalid application method fields';end if;
    if coalesce(method->>'type','') not in('email','linkedin','linkedin_apply','whatsapp','call','career_site','other') or coalesce(trim(method->>'id'),'')='' or length(method->>'id')>100 or length(method->>'reference')>1000 or length(method->>'notes')>4000 then raise exception 'Invalid application method details';end if;
    if method->>'date'<>'' and ((method->>'date') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or careerdesk_internal.safe_date(method->>'date') is null) then raise exception 'Invalid application method date';end if;
  end loop;
  if (select count(distinct value->>'id') from jsonb_array_elements(p_methods))<>jsonb_array_length(p_methods) then raise exception 'Duplicate application methods';end if;
  return p_methods;
end;
$function$;

revoke all on function careerdesk_internal.application_methods(jsonb) from public,anon,authenticated;
notify pgrst,'reload schema';
