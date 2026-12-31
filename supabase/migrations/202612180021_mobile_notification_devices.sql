create table public.mobile_notification_devices (
  user_id uuid not null references auth.users(id) on delete cascade,
  installation_id uuid not null,
  token text not null check (char_length(token) between 1 and 4096),
  platform text not null check (platform in ('android', 'ios')),
  updated_at timestamptz not null default now(),
  primary key (user_id, installation_id)
);

alter table public.mobile_notification_devices enable row level security;
revoke all on public.mobile_notification_devices from anon, authenticated;
grant select, insert, update, delete on public.mobile_notification_devices to authenticated;
grant select, delete on public.mobile_notification_devices to service_role;
create policy mobile_notification_devices_owner on public.mobile_notification_devices
  for all to authenticated using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
