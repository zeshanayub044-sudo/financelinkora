-- Restrict full invoice history to organization owners and administrators.
drop policy if exists financial_documents_read on public.financial_documents;
create policy financial_documents_read on public.financial_documents for select to authenticated using (
 private.has_role(org_id,array['owner','administrator','accountant','finance_manager','approver','auditor','viewer','employee']::public.member_role[])
 and (private.has_role(org_id,array['owner','administrator']::public.member_role[]) or issue_date>=current_date-6));
drop policy if exists financial_document_lines_read on public.financial_document_lines;
create policy financial_document_lines_read on public.financial_document_lines for select to authenticated using (
 private.has_role(org_id,array['owner','administrator','accountant','finance_manager','approver','auditor','viewer','employee']::public.member_role[])
 and (private.has_role(org_id,array['owner','administrator']::public.member_role[]) or exists(select 1 from public.financial_documents d where d.org_id=financial_document_lines.org_id and d.id=financial_document_lines.document_id and d.issue_date>=current_date-6)));
drop policy if exists financial_document_payments_read on public.financial_document_payments;
create policy financial_document_payments_read on public.financial_document_payments for select to authenticated using (
 private.has_role(org_id,array['owner','administrator','accountant','finance_manager','approver','auditor','viewer','employee']::public.member_role[])
 and (private.has_role(org_id,array['owner','administrator']::public.member_role[]) or exists(select 1 from public.financial_documents d where d.org_id=financial_document_payments.org_id and d.id=financial_document_payments.document_id and d.issue_date>=current_date-6)));
drop policy if exists je_read on public.journal_entries;
create policy je_read on public.journal_entries for select to authenticated using (
 private.has_role(org_id,array['owner','administrator','accountant','finance_manager','approver','auditor','viewer','employee']::public.member_role[])
 and (private.has_role(org_id,array['owner','administrator']::public.member_role[]) or entry_kind not in ('sales_invoice','purchase_bill','customer_payment','supplier_payment') or exists(
  select 1 from public.financial_documents d where d.org_id=journal_entries.org_id and (d.journal_entry_id=journal_entries.id or exists(select 1 from public.financial_document_payments p where p.org_id=journal_entries.org_id and p.document_id=d.id and p.journal_entry_id=journal_entries.id)) and d.issue_date>=current_date-6)));
drop policy if exists jl_read on public.journal_lines;
create policy jl_read on public.journal_lines for select to authenticated using (
 private.has_role(org_id,array['owner','administrator','accountant','finance_manager','approver','auditor','viewer','employee']::public.member_role[])
 and (private.has_role(org_id,array['owner','administrator']::public.member_role[]) or exists(select 1 from public.journal_entries e where e.org_id=journal_lines.org_id and e.id=journal_lines.entry_id and (
  e.entry_kind not in ('sales_invoice','purchase_bill','customer_payment','supplier_payment') or exists(select 1 from public.financial_documents d where d.org_id=e.org_id and (d.journal_entry_id=e.id or exists(select 1 from public.financial_document_payments p where p.org_id=e.org_id and p.document_id=d.id and p.journal_entry_id=e.id)) and d.issue_date>=current_date-6)))));