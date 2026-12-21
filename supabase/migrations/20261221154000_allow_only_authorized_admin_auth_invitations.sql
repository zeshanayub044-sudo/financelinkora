create table if not exists public.admin_auth_invites (
  id uuid primary key default gen_random_uuid(),
  email text not null,
  org_id uuid not null references public.organizations(id) on delete cascade,
  invited_by uuid not null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '30 minutes'),
  consumed_at timestamptz
);
create index if not exists admin_auth_invites_email_pending_idx
  on public.admin_auth_invites (lower(email), expires_at)
  where consumed_at is null;
alter table public.admin_auth_invites enable row level security;
revoke all on public.admin_auth_invites from public, anon, authenticated;
grant select, insert, update, delete on public.admin_auth_invites to service_role;

create or replace function private.reject_uninvited_auth_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  invitation_id uuid;
begin
  select i.id into invitation_id
  from public.admin_auth_invites i
  where lower(i.email) = lower(new.email)
    and i.consumed_at is null
    and i.expires_at > now()
  order by i.created_at desc
  limit 1
  for update;

  if invitation_id is null then
    raise exception using
      errcode = '42501',
      message = 'Self-service signup is disabled. Ask an organization administrator for an invitation.';
  end if;

  update public.admin_auth_invites set consumed_at = now() where id = invitation_id;
  return new;
end;
$function$;

-- Authorization records remain inaccessible through the Data API; this policy
-- is defense in depth and does not grant table privileges to authenticated users.
create policy admin_auth_invites_admin_read on public.admin_auth_invites
  for select to authenticated
  using (private.has_role(org_id, array['owner','administrator']::public.member_role[]));
