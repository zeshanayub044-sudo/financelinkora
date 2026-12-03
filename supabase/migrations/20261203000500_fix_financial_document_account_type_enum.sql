-- Compare enum-typed account columns with enum-typed CASE expressions.
-- Without the cast PostgreSQL resolves CASE as text and cannot compare it to
-- public.account_type, breaking both invoice and bill draft creation/editing.
create or replace function public.create_financial_document_draft(
  p_org uuid,p_document_type text,p_party uuid,p_document_number text,p_issue_date date,p_due_date date,
  p_control_account uuid,p_lines jsonb
) returns uuid language plpgsql security definer set search_path = ''
as $$
declare actor uuid:=auth.uid();doc_id uuid;item jsonb;line_account uuid;line_amount numeric;line_description text;
begin
  if actor is null then raise exception 'Not authenticated'; end if;
  if not private.has_role(p_org,array['owner','administrator','accountant','finance_manager']::public.member_role[]) then
    raise exception 'Not authorized to create receivables or payables';
  end if;
  if p_document_type not in ('invoice','bill') then raise exception 'Choose invoice or bill'; end if;
  if not exists(select 1 from public.organizations o where o.id=p_org and o.accounting_method='accrual') then
    raise exception 'Invoices and bills currently require accrual accounting; cash-basis document posting is not implemented';
  end if;
  if nullif(trim(p_document_number),'') is null or length(p_document_number)>80 then raise exception 'Document number is required'; end if;
  if p_issue_date is null or p_due_date is null or p_due_date<p_issue_date then raise exception 'Enter a valid document and due date'; end if;
  if p_lines is null or jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)<1 or jsonb_array_length(p_lines)>1000 then
    raise exception 'A document needs between 1 and 1000 lines';
  end if;
  if not exists(select 1 from public.financial_parties p where p.org_id=p_org and p.id=p_party and p.is_active
      and p.party_type=case when p_document_type='invoice' then 'customer' else 'supplier' end) then
    raise exception 'Choose an active customer or supplier of the matching type';
  end if;
  if not exists(select 1 from public.accounts a where a.org_id=p_org and a.id=p_control_account and a.is_active
      and ((p_document_type='invoice' and a.type='asset' and a.reporting_class='receivable')
        or (p_document_type='bill' and a.type='liability' and a.reporting_class='payable'))) then
    raise exception 'Choose an active receivable or payable control account';
  end if;
  insert into public.financial_documents(org_id,document_type,document_number,party_id,control_account_id,issue_date,due_date,created_by)
    values(p_org,p_document_type,trim(p_document_number),p_party,p_control_account,p_issue_date,p_due_date,actor) returning id into doc_id;
  for item in select value from jsonb_array_elements(p_lines) loop
    if jsonb_typeof(item)<>'object' then raise exception 'Document lines must be objects'; end if;
    line_account:=(item->>'account_id')::uuid;
    line_amount:=(item->>'amount')::numeric;
    line_description:=nullif(trim(item->>'description'),'');
    if line_amount is null or line_amount<=0 or line_amount::text in ('NaN','Infinity','-Infinity') or line_amount<>round(line_amount,4) then
      raise exception 'Document lines need finite amounts greater than zero with at most four decimal places';
    end if;
    if line_description is null or length(line_description)>500 then raise exception 'Enter a line description'; end if;
    if not exists(select 1 from public.accounts a where a.org_id=p_org and a.id=line_account and a.is_active
        and a.type=(case when p_document_type='invoice' then 'revenue' else 'expense' end)::public.account_type) then
      raise exception 'Invoice lines require active revenue accounts; bill lines require active expense accounts';
    end if;
    insert into public.financial_document_lines(org_id,document_id,account_id,description,amount)
      values(p_org,doc_id,line_account,line_description,line_amount);
  end loop;
  return doc_id;
end;
$$;

create or replace function public.update_financial_document_draft(
  p_document uuid,p_party uuid,p_document_number text,p_issue_date date,p_due_date date,
  p_control_account uuid,p_lines jsonb
) returns void language plpgsql security definer set search_path = ''
as $$
declare d public.financial_documents%rowtype;actor uuid:=auth.uid();lines jsonb;line_item jsonb;line_account uuid;line_amount numeric;line_description text;
begin
  if actor is null then raise exception 'Not authenticated'; end if;
  select * into d from public.financial_documents where id=p_document for update;
  if not found then raise exception 'Financial document not found'; end if;
  if d.created_by<>actor then raise exception 'Only the draft creator may edit this document'; end if;
  if not private.has_role(d.org_id,array['owner','administrator','accountant','finance_manager']::public.member_role[]) then raise exception 'Not authorized to edit this document'; end if;
  if d.status<>'draft' then raise exception 'Only draft documents can be edited'; end if;
  if p_due_date is null or p_issue_date is null or p_due_date<p_issue_date then raise exception 'Enter a valid document and due date'; end if;
  if p_lines is null or jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)<1 or jsonb_array_length(p_lines)>1000 then raise exception 'A document needs between 1 and 1000 lines'; end if;
  if not exists(select 1 from public.financial_parties p where p.org_id=d.org_id and p.id=p_party and p.is_active
      and p.party_type=case when d.document_type='invoice' then 'customer' else 'supplier' end) then raise exception 'Choose an active party of the matching type'; end if;
  if nullif(trim(p_document_number),'') is null or length(p_document_number)>80 then raise exception 'Document number is required'; end if;
  if not exists(select 1 from public.accounts a where a.org_id=d.org_id and a.id=p_control_account and a.is_active
      and ((d.document_type='invoice' and a.type='asset' and a.reporting_class='receivable')
        or (d.document_type='bill' and a.type='liability' and a.reporting_class='payable'))) then raise exception 'Choose an active control account'; end if;
  delete from public.financial_document_lines where org_id=d.org_id and document_id=d.id;
  for line_item in select value from jsonb_array_elements(p_lines) loop
    if jsonb_typeof(line_item)<>'object' then raise exception 'Document lines must be objects'; end if;
    line_account:=(line_item->>'account_id')::uuid;
    line_amount:=(line_item->>'amount')::numeric;
    line_description:=nullif(trim(line_item->>'description'),'');
    if line_amount is null or line_amount<=0 or line_amount::text in ('NaN','Infinity','-Infinity') or line_amount<>round(line_amount,4) then raise exception 'Document line amount is invalid'; end if;
    if line_description is null or length(line_description)>500 then raise exception 'Enter a line description'; end if;
    if not exists(select 1 from public.accounts a where a.org_id=d.org_id and a.id=line_account and a.is_active
        and a.type=(case when d.document_type='invoice' then 'revenue' else 'expense' end)::public.account_type) then raise exception 'Document line account has the wrong account type'; end if;
    insert into public.financial_document_lines(org_id,document_id,account_id,description,amount)
      values(d.org_id,d.id,line_account,line_description,line_amount);
  end loop;
  update public.financial_documents set party_id=p_party,document_number=trim(p_document_number),issue_date=p_issue_date,
    due_date=p_due_date,control_account_id=p_control_account,updated_at=now() where id=d.id;
  if d.journal_entry_id is not null then
    lines:=private.document_journal_lines(d.id);
    perform public.update_journal_entry_draft(d.journal_entry_id,p_issue_date,trim(p_document_number),'Document '||trim(p_document_number),lines);
  end if;
end;
$$;
