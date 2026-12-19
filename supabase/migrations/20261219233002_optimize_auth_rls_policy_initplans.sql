alter policy profile_self on public.user_profiles
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

alter policy je_delete on public.journal_entries
  using (
    status = 'draft'::entry_status
    and created_by = (select auth.uid())
    and private.has_role(org_id, array['owner'::member_role, 'administrator'::member_role, 'accountant'::member_role, 'finance_manager'::member_role])
  );

alter policy je_insert on public.journal_entries
  with check (
    private.has_role(org_id, array['owner'::member_role, 'administrator'::member_role, 'accountant'::member_role, 'finance_manager'::member_role])
    and created_by = (select auth.uid())
    and status = 'draft'::entry_status
  );

alter policy je_update on public.journal_entries
  using (
    status = 'draft'::entry_status
    and created_by = (select auth.uid())
    and private.has_role(org_id, array['owner'::member_role, 'administrator'::member_role, 'accountant'::member_role, 'finance_manager'::member_role])
  )
  with check (
    status = 'draft'::entry_status
    and created_by = (select auth.uid())
    and private.has_role(org_id, array['owner'::member_role, 'administrator'::member_role, 'accountant'::member_role, 'finance_manager'::member_role])
  );

alter policy jl_delete on public.journal_lines
  using (
    private.has_role(org_id, array['owner'::member_role, 'administrator'::member_role, 'accountant'::member_role, 'finance_manager'::member_role])
    and exists (
      select 1 from public.journal_entries e
      where e.id = journal_lines.entry_id
        and e.org_id = journal_lines.org_id
        and e.status = 'draft'::entry_status
        and e.created_by = (select auth.uid())
    )
  );

alter policy jl_insert on public.journal_lines
  with check (
    private.has_role(org_id, array['owner'::member_role, 'administrator'::member_role, 'accountant'::member_role, 'finance_manager'::member_role])
    and exists (
      select 1 from public.journal_entries e
      where e.id = journal_lines.entry_id
        and e.org_id = journal_lines.org_id
        and e.status = 'draft'::entry_status
        and e.created_by = (select auth.uid())
    )
  );

alter policy jl_update on public.journal_lines
  using (
    private.has_role(org_id, array['owner'::member_role, 'administrator'::member_role, 'accountant'::member_role, 'finance_manager'::member_role])
    and exists (
      select 1 from public.journal_entries e
      where e.id = journal_lines.entry_id
        and e.org_id = journal_lines.org_id
        and e.status = 'draft'::entry_status
        and e.created_by = (select auth.uid())
    )
  )
  with check (
    private.has_role(org_id, array['owner'::member_role, 'administrator'::member_role, 'accountant'::member_role, 'finance_manager'::member_role])
    and exists (
      select 1 from public.journal_entries e
      where e.id = journal_lines.entry_id
        and e.org_id = journal_lines.org_id
        and e.status = 'draft'::entry_status
        and e.created_by = (select auth.uid())
    )
  );
