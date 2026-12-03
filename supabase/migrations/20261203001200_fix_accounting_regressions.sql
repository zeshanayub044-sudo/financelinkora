-- Correct remaining accounting workflow and reporting regressions found by pgTAP.
create or replace function public.approve_journal_entry(p_entry uuid)
returns void language plpgsql security definer set search_path = ''
as $$
declare e public.journal_entries%rowtype;
begin
  if auth.uid() is null then raise exception 'Not authenticated'; end if;
  select * into e from public.journal_entries where id=p_entry for update;
  if not found then raise exception 'Entry not found'; end if;
  if not private.has_role(e.org_id,array['owner','administrator','finance_manager','approver']::public.member_role[]) then raise exception 'Not authorized to approve'; end if;
  if e.status<>'pending_approval' then raise exception 'Only pending entries can be approved'; end if;
  if e.created_by=auth.uid() then raise exception 'Maker-checker: the creator cannot approve their own entry'; end if;
  perform private.validate_journal_entry(p_entry);
  update public.journal_entries set status='approved',approved_by=auth.uid() where id=p_entry;
end;
$$;

create or replace function private.guard_financial_document_entry()
returns trigger language plpgsql set search_path = ''
as $$
declare
  d public.financial_documents%rowtype;
  p public.financial_document_payments%rowtype;
  expected jsonb;
begin
  if new.status is not distinct from old.status then return new; end if;
  if new.status='reversed' and new.entry_kind in ('sales_invoice','purchase_bill') then
    if exists(select 1 from public.financial_document_payments pay join public.journal_entries e on e.org_id=pay.org_id and e.id=pay.journal_entry_id
        where pay.org_id=new.org_id and pay.document_id=(select d.id from public.financial_documents d where d.org_id=new.org_id and d.journal_entry_id=new.id)
          and e.status in ('submitted','pending_approval','approved','posted')) then
      raise exception 'An invoice or bill with active payments cannot be reversed';
    end if;
    return new;
  end if;
  if new.status not in ('submitted','pending_approval','approved','posted') then return new; end if;
  if new.entry_kind in ('sales_invoice','purchase_bill') then
    select * into d from public.financial_documents where org_id=new.org_id and journal_entry_id=new.id for update;
    if not found then raise exception 'Invoice or bill journal entry must be linked to its source document'; end if;
    if d.status not in ('in_review','issued') then raise exception 'Source invoice or bill is not awaiting posting'; end if;
    if d.created_by<>new.created_by or d.org_id<>new.org_id
       or (d.document_type='invoice' and new.entry_kind<>'sales_invoice')
       or (d.document_type='bill' and new.entry_kind<>'purchase_bill') then
      raise exception 'Source document does not match the journal entry';
    end if;
    expected:=private.document_journal_lines(d.id);
  elsif new.entry_kind in ('customer_payment','supplier_payment') then
    select * into p from public.financial_document_payments where org_id=new.org_id and journal_entry_id=new.id for update;
    if not found then raise exception 'Payment journal entry must be linked to its source payment'; end if;
    select doc.* into d from public.financial_documents doc where doc.org_id=p.org_id and doc.id=p.document_id;
    if not found then raise exception 'Payment source document not found'; end if;
    if d.status<>'issued' then raise exception 'Payments can only be posted for an issued invoice or bill'; end if;
    if (new.entry_kind='customer_payment' and d.document_type<>'invoice')
       or (new.entry_kind='supplier_payment' and d.document_type<>'bill') then
      raise exception 'Payment journal kind does not match its source document';
    end if;
    if not exists(select 1 from public.accounts a where a.org_id=p.org_id and a.id=p.account_id and a.is_active
        and a.type='asset' and a.reporting_class in ('cash','bank')) then
      raise exception 'Payment source must be an active cash or bank account';
    end if;
    if new.entry_kind='customer_payment' then
      expected:=jsonb_build_array(
        jsonb_build_object('account_id',p.account_id,'debit',p.amount::text,'credit','0'),
        jsonb_build_object('account_id',d.control_account_id,'debit','0','credit',p.amount::text)
      );
    else
      expected:=jsonb_build_array(
        jsonb_build_object('account_id',d.control_account_id,'debit',p.amount::text,'credit','0'),
        jsonb_build_object('account_id',p.account_id,'debit','0','credit',p.amount::text)
      );
    end if;
  else return new;
  end if;
  if exists(
    (select l.account_id,l.debit,l.credit from public.journal_lines l where l.org_id=new.org_id and l.entry_id=new.id
     except all
     select (line->>'account_id')::uuid,coalesce((line->>'debit')::numeric,0),coalesce((line->>'credit')::numeric,0) from jsonb_array_elements(expected) as x(line))
    union all
    (select (line->>'account_id')::uuid,coalesce((line->>'debit')::numeric,0),coalesce((line->>'credit')::numeric,0) from jsonb_array_elements(expected) as x(line)
     except all
     select l.account_id,l.debit,l.credit from public.journal_lines l where l.org_id=new.org_id and l.entry_id=new.id)
  ) then raise exception 'Source document or payment journal lines differ from the linked source'; end if;
  return new;
end;
$$;

create or replace function public.bank_reconciliation_report_exact(p_import uuid)
returns table(
  import_id uuid,account_id uuid,account_name text,base_currency text,
  statement_start_date date,statement_end_date date,opening_balance text,closing_balance text,
  statement_calculated_closing text,ledger_opening_balance text,ledger_closing_balance text,
  opening_difference text,closing_difference text,statement_activity_difference text,
  unmatched_statement_activity text,unmatched_ledger_activity text,unmatched_activity_difference text,
  is_reconciled boolean
)
language sql stable security invoker set search_path = ''
as $$
  with target as (
    select i.id,i.org_id,i.account_id,a.name account_name,o.base_currency::text base_currency,
      i.statement_start_date,i.statement_end_date,i.opening_balance,i.closing_balance
    from public.bank_statement_imports i
    join public.accounts a on a.org_id=i.org_id and a.id=i.account_id
    join public.organizations o on o.id=i.org_id
    where i.id=p_import and i.statement_start_date is not null and i.statement_end_date is not null
      and i.opening_balance is not null and i.closing_balance is not null
  ),
  statement_values as (
    select t.id,coalesce(sum(r.amount),0) statement_activity,
      coalesce(sum(r.amount) filter(where r.matched_journal_line_id is null),0) unmatched_statement
    from target t left join public.bank_statement_rows r on r.org_id=t.org_id and r.import_id=t.id
    group by t.id
  ),
  ledger_values as (
    select t.id,
      coalesce(sum(l.base_debit-l.base_credit) filter(where e.entry_date<t.statement_start_date),0) ledger_opening,
      coalesce(sum(l.base_debit-l.base_credit) filter(where e.entry_date<=t.statement_end_date),0) ledger_closing,
      coalesce(sum(l.base_debit-l.base_credit) filter(where e.entry_date between t.statement_start_date and t.statement_end_date and r.id is null),0) unmatched_ledger
    from target t
    left join public.journal_lines l on l.org_id=t.org_id and l.account_id=t.account_id
    left join public.journal_entries e on e.org_id=l.org_id and e.id=l.entry_id and e.status in ('posted','reversed')
    left join public.bank_statement_rows r on r.org_id=l.org_id and r.matched_journal_line_id=l.id
    group by t.id
  )
  select t.id,t.account_id,t.account_name,t.base_currency,t.statement_start_date,t.statement_end_date,
    t.opening_balance::text,t.closing_balance::text,round(t.opening_balance+s.statement_activity,4)::text,
    lv.ledger_opening::text,lv.ledger_closing::text,round(t.opening_balance-lv.ledger_opening,4)::text,
    round(t.closing_balance-lv.ledger_closing,4)::text,round(t.closing_balance-t.opening_balance-s.statement_activity,4)::text,
    s.unmatched_statement::text,lv.unmatched_ledger::text,round(s.unmatched_statement-lv.unmatched_ledger,4)::text,
    (t.opening_balance=lv.ledger_opening and t.closing_balance=lv.ledger_closing
      and t.closing_balance=t.opening_balance+s.statement_activity)
  from target t join statement_values s on s.id=t.id join ledger_values lv on lv.id=t.id;
$$;

revoke all on function public.approve_journal_entry(uuid) from public,anon,authenticated;
grant execute on function public.approve_journal_entry(uuid) to authenticated;
revoke all on function private.guard_financial_document_entry() from public,anon,authenticated;
revoke all on function public.bank_reconciliation_report_exact(uuid) from public,anon,authenticated;
grant execute on function public.bank_reconciliation_report_exact(uuid) to authenticated;
