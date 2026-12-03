-- Restore tax-aware invoice and bill journal construction.
-- The enum-cast fix replaced this helper with a pre-tax implementation,
-- so restore tax liability/recoverable tax journal lines while retaining enum-safe checks.
create or replace function private.document_journal_lines(p_document uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare d public.financial_documents%rowtype;gross_total numeric(30,4);lines jsonb;
begin
  select * into d from public.financial_documents where id=p_document;
  if not found then raise exception 'Financial document not found'; end if;
  if not exists(select 1 from public.organizations o where o.id=d.org_id and o.accounting_method='accrual') then raise exception 'Invoices and bills currently require accrual accounting'; end if;
  if not exists(select 1 from public.financial_parties p where p.org_id=d.org_id and p.id=d.party_id and p.is_active and p.party_type=case when d.document_type='invoice' then 'customer' else 'supplier' end) then raise exception 'Source customer or supplier is no longer active'; end if;
  if not exists(select 1 from public.accounts a where a.org_id=d.org_id and a.id=d.control_account_id and a.is_active and ((d.document_type='invoice' and a.type='asset' and a.reporting_class='receivable') or (d.document_type='bill' and a.type='liability' and a.reporting_class='payable'))) then raise exception 'Source receivable or payable account is no longer active'; end if;
  if exists(select 1 from public.financial_document_lines l join public.accounts a on a.org_id=l.org_id and a.id=l.account_id where l.org_id=d.org_id and l.document_id=d.id and (not a.is_active or a.type<>(case when d.document_type='invoice' then 'revenue' else 'expense' end)::public.account_type)) then raise exception 'Source line uses an inactive or unsupported account'; end if;
  if exists(select 1 from public.financial_document_lines l where l.org_id=d.org_id and l.document_id=d.id and l.tax_code_id is not null and (
      not exists(select 1 from public.tax_codes t where t.org_id=l.org_id and t.id=l.tax_code_id and d.issue_date>=t.effective_from and (t.effective_to is null or d.issue_date<=t.effective_to)
        and ((d.document_type='invoice' and t.scope in ('sales','both')) or (d.document_type='bill' and t.scope in ('purchases','both')))
        and t.rate=l.tax_rate and l.tax_amount=round(l.amount*t.rate/100,4)
        and l.tax_account_id=case when d.document_type='invoice' then t.sales_account_id else t.purchase_account_id end)
      or (l.tax_amount>0 and not exists(select 1 from public.accounts a where a.org_id=l.org_id and a.id=l.tax_account_id and a.is_active and a.type=(case when d.document_type='invoice' then 'liability' else 'asset' end)::public.account_type)))) then raise exception 'Document tax setup is no longer valid'; end if;
  select coalesce(sum(l.amount+l.tax_amount),0) into gross_total from public.financial_document_lines l where l.org_id=d.org_id and l.document_id=d.id;
  if gross_total<=0 then raise exception 'Add at least one positive document line'; end if;
  if d.document_type='invoice' then
    select jsonb_build_array(jsonb_build_object('account_id',d.control_account_id,'debit',gross_total::text,'credit','0','memo','Accounts receivable'))
      || coalesce(jsonb_agg(jsonb_build_object('account_id',l.account_id,'debit','0','credit',l.amount::text,'memo',l.description) order by l.id),'[]'::jsonb)
      || coalesce(jsonb_agg(jsonb_build_object('account_id',l.tax_account_id,'debit','0','credit',l.tax_amount::text,'memo','Tax · '||t.code) order by l.id) filter(where l.tax_amount>0),'[]'::jsonb)
      into lines from public.financial_document_lines l left join public.tax_codes t on t.org_id=l.org_id and t.id=l.tax_code_id where l.org_id=d.org_id and l.document_id=d.id;
  else
    select coalesce(jsonb_agg(jsonb_build_object('account_id',l.account_id,'debit',l.amount::text,'credit','0','memo',l.description) order by l.id),'[]'::jsonb)
      || coalesce(jsonb_agg(jsonb_build_object('account_id',l.tax_account_id,'debit',l.tax_amount::text,'credit','0','memo','Recoverable tax · '||t.code) order by l.id) filter(where l.tax_amount>0),'[]'::jsonb)
      || jsonb_build_array(jsonb_build_object('account_id',d.control_account_id,'debit','0','credit',gross_total::text,'memo','Accounts payable'))
      into lines from public.financial_document_lines l left join public.tax_codes t on t.org_id=l.org_id and t.id=l.tax_code_id where l.org_id=d.org_id and l.document_id=d.id;
  end if;
  return lines;
end;
$$;
