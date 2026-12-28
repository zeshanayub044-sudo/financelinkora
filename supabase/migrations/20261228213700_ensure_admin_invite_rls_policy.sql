-- Restore the explicit admin-scoped RLS policy on invitation authorization rows.
-- Table privileges remain revoked from anon/authenticated; this policy is defense in depth.
drop policy if exists admin_auth_invites_admin_read on public.admin_auth_invites;
create policy admin_auth_invites_admin_read on public.admin_auth_invites
  for select to authenticated
  using (private.has_role(org_id, array['owner','administrator']::public.member_role[]));
