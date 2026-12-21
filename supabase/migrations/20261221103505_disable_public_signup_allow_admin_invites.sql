-- Disable public self-service Auth signups at the database boundary.
-- Admin invitations created through Supabase Auth set invited_at and remain allowed.
create or replace function private.reject_uninvited_auth_user()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.invited_at is null then
    raise exception using errcode = '42501', message = 'Self-service signup is disabled. Ask an organization administrator for an invitation.';
  end if;
  return new;
end;
$function$;

drop trigger if exists linkora_block_uninvited_auth_users on auth.users;
create trigger linkora_block_uninvited_auth_users before insert on auth.users for each row execute function private.reject_uninvited_auth_user();

-- Keep invitation authorization records inaccessible to ordinary members.
-- The table has no authenticated table grants; this scoped policy is an additional RLS boundary.
create policy admin_auth_invites_admin_read on public.admin_auth_invites
  for select to authenticated
  using (private.has_role(org_id, array['owner','administrator']::public.member_role[]));
