-- Restore tax-aware document draft RPCs after the account-type enum fix.
-- The earlier enum fix accidentally replaced the tax-enabled RPC bodies with
-- pre-tax versions. Keep both tax snapshots and enum-safe account validation.
create or replace function public.create_financial_document_draft(
  p_org uuid,p_document_type text,p_party uuid,p_document_number text,p_issue_date date,p_due_date date,p_control_account uuid,p_lines jsonb
) returns uuid language plpgsql security definer set search_path = ''
as $$
declare actor uuid:=auth.uid();doc_id uuid;item jsonb;line_account uuid;line_amount numeric;line_description text;tax_id uuid;tax_rate numeric;tax_amount numeric;tax_account uuid;
begin
  if actor is null then raise exception 'Not authenticated'; end if;
  if not private.has_role(p_org,array['owner','administrator','accountant','finance_manager']::public.member_role[]) then raise exception 'Not authorized to create receivables or payables'; end if;
  if p_document_type not in ('invoice','bill') then raise exception 'Choose invoice or bill'; end if;
  if not exists(select 1 from public.organizations o where o.id=p_org and o.accounting_method='accrual') then raise exception 'Invoices and bills currently require accrual accounting'; end if;
  if nullif(trim(p_document_number),'') is null or length(p_document_number)>80 then raise exception 'Document number is required'; end if;
  if p_issue_date is null or p_due_date is null or p_due_date<p_issue_date then raise exception 'Enter a valid document and due date'; end if;
  if p_lines is null or jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)<1 or jsonb_array_length(p_lines)>1000 then raise exception 'A document needs between 1 and 1000 lines'; end if;
  if not exists(select 1 from public.financial_parties p where p.org_id=p_org and p.id=p_party and p.is_active and p.party_type=case when p_document_type='invoice' then 'customer' else 'supplier' end) then raise exception 'Choose an active customer or supplier of the matching type'; end if;
  if not exists(select 1 from public.accounts a where a.org_id=p_org and a.id=p_control_account and a.is_active and ((p_document_type='invoice' and a.type='asset' and a.reporting_class='receivable') or (p_document_type='bill' and a.type='liability' and a.reporting_class='payable'))) then raise exception 'Choose an active receivable or payable control account'; end if;
  insert into public.financial_documents(org_id,document_type,document_number,party_id,control_account_id,issue_date,due_date,created_by) values(p_org,p_document_type,trim(p_document_number),p_party,p_control_account,p_issue_date,p_due_date,actor) returning id into doc_id;
  for item in select value from jsonb_array_elements(p_lines) loop
    if jsonb_typeof(item)<>'object' then raise exception 'Document lines must be objects'; end if;
    line_account:=(item->>'account_id')::uuid;line_amount:=(item->>'amount')::numeric;line_description:=nullif(trim(item->>'description'),'');tax_id:=nullif(item->>'tax_code_id','')::uuid;
    if line_amount is null or line_amount<=0 or line_amount::text in ('NaN','Infinity','-Infinity') or line_amount<>round(line_amount,4) then raise exception 'Document lines need finite amounts greater than zero with at most four decimal places'; end if;
    if line_description is null or length(line_description)>500 then raise exception 'Enter a line description'; end if;
    if not exists(select 1 from public.accounts a where a.org_id=p_org and a.id=line_account and a.is_active and a.type=(case when p_document_type='invoice' then 'revenue' else 'expense' end)::public.account_type) then raise exception 'Invoice lines require active revenue accounts; bill lines require active expense accounts'; end if;
    select r.tax_rate,r.tax_amount,r.tax_account_id into tax_rate,tax_amount,tax_account from private.resolve_document_tax(p_org,p_document_type,p_issue_date,tax_id,line_amount,true) r;
    insert into public.financial_document_lines(org_id,document_id,account_id,description,amount,tax_code_id,tax_rate,tax_amount,tax_account_id)
      values(p_org,doc_id,line_account,line_description,line_amount,tax_id,tax_rate,tax_amount,tax_account);
  end loop;
  return doc_id;
end;
$$;
create or replace function public.update_financial_document_draft(p_document uuid,p_party uuid,p_document_number text,p_issue_date date,p_due_date date,p_control_account uuid,p_lines jsonb)
returns void language plpgsql security definer set search_path = ''
as $$
declare d public.financial_documents%rowtype;actor uuid:=auth.uid();lines jsonb;item jsonb;line_account uuid;line_amount numeric;line_description text;tax_id uuid;tax_rate numeric;tax_amount numeric;tax_account uuid;
begin
  if actor is null then raise exception 'Not authenticated'; end if;
  select * into d from public.financial_documents where id=p_document for update;
  if not found then raise exception 'Financial document not found'; end if;
  if d.created_by<>actor then raise exception 'Only the draft creator may edit this document'; end if;
  if not private.has_role(d.org_id,array['owner','administrator','accountant','finance_manager']::public.member_role[]) then raise exception 'Not authorized to edit this document'; end if;
  if d.status<>'draft' then raise exception 'Only draft documents can be edited'; end if;
  if p_due_date is null or p_issue_date is null or p_due_date<p_issue_date then raise exception 'Enter a valid document and due date'; end if;
  if p_lines is null or jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)<1 or jsonb_array_length(p_lines)>1000 then raise exception 'A document needs between 1 and 1000 lines'; end if;
  if not exists(select 1 from public.financial_parties p where p.org_id=d.org_id and p.id=p_party and p.is_active and p.party_type=case when d.document_type='invoice' then 'customer' else 'supplier' end) then raise exception 'Choose an active party of the matching type'; end if;
  if nullif(trim(p_document_number),'') is null or length(p_document_number)>80 then raise exception 'Document number is required'; end if;
  if not exists(select 1 from public.accounts a where a.org_id=d.org_id and a.id=p_control_account and a.is_active and ((d.document_type='invoice' and a.type='asset' and a.reporting_class='receivable') or (d.document_type='bill' and a.type='liability' and a.reporting_class='payable'))) then raise exception 'Choose an active control account'; end if;
  delete from public.financial_document_lines where org_id=d.org_id and document_id=d.id;
  for item in select value from jsonb_array_elements(p_lines) loop
    if jsonb_typeof(item)<>'object' then raise exception 'Document lines must be objects'; end if;
    line_account:=(item->>'account_id')::uuid;line_amount:=(item->>'amount')::numeric;line_description:=nullif(trim(item->>'description'),'');tax_id:=nullif(item->>'tax_code_id','')::uuid;
    if line_amount is null or line_amount<=0 or line_amount::text in ('NaN','Infinity','-Infinity') or line_amount<>round(line_amount,4) then raise exception 'Document line amount is invalid'; end if;
    if line_description is null or length(line_description)>500 then raise exception 'Enter a line description'; end if;
    if not exists(select 1 from public.accounts a where a.org_id=d.org_id and a.id=line_account and a.is_active and a.type=(case when d.document_type='invoice' then 'revenue' else 'expense' end)::public.account_type) then raise exception 'Document line account has the wrong account type'; end if;
    select r.tax_rate,r.tax_amount,r.tax_account_id into tax_rate,tax_amount,tax_account from private.resolve_document_tax(d.org_id,d.document_type,p_issue_date,tax_id,line_amount,false) r;
    insert into public.financial_document_lines(org_id,document_id,account_id,description,amount,tax_code_id,tax_rate,tax_amount,tax_account_id) values(d.org_id,d.id,line_account,line_description,line_amount,tax_id,tax_rate,tax_amount,tax_account);
  end loop;
  update public.financial_documents set party_id=p_party,document_number=trim(p_document_number),issue_date=p_issue_date,due_date=p_due_date,control_account_id=p_control_account,updated_at=now() where id=d.id;
  if d.journal_entry_id is not null then
    lines:=private.document_journal_lines(d.id);
    perform public.update_journal_entry_draft(d.journal_entry_id,p_issue_date,trim(p_document_number),'Document '||trim(p_document_number),lines);
  end if;
end;
$$;

-- Fix the PL/pgSQL record/SQL alias collision when checking active payments
-- before reversing a sales invoice or purchase bill.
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
        where pay.org_id=new.org_id and pay.document_id=(select docrow.id from public.financial_documents docrow where docrow.org_id=new.org_id and docrow.journal_entry_id=new.id)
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


