-- Immediate invoice, bill and payment posting with employee seven-day visibility.
CREATE OR REPLACE FUNCTION public.correct_and_resubmit_financial_document_payment(p_payment uuid, p_payment_date date, p_account uuid, p_amount numeric, p_reference text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare payment public.financial_document_payments%rowtype;d public.financial_documents%rowtype;actor uuid:=auth.uid();
  entry_state public.entry_status;rejection text;total_reserved numeric(30,4);document_total numeric(30,4);lines jsonb;
begin
  if actor is null then raise exception 'Not authenticated'; end if;
  select doc.* into d from public.financial_documents doc
    join public.financial_document_payments pay on pay.org_id=doc.org_id and pay.document_id=doc.id
    where pay.id=p_payment for update of doc;
  if not found then raise exception 'Payment not found'; end if;
  select * into payment from public.financial_document_payments where org_id=d.org_id and id=p_payment for update;
  if payment.created_by<>actor then raise exception 'Only the payment creator may correct it'; end if;
  if not private.has_role(d.org_id,array['owner','administrator','accountant','finance_manager']::public.member_role[]) then raise exception 'Not authorized to correct this payment'; end if;
  if d.status<>'issued' or payment.journal_entry_id is null then raise exception 'Payment is not eligible for correction'; end if;
  select status,rejection_reason into entry_state,rejection from public.journal_entries where org_id=d.org_id and id=payment.journal_entry_id for update;
  if not found or entry_state<>'draft' or nullif(trim(rejection),'') is null then raise exception 'Only a rejected payment draft can be corrected'; end if;
  if p_payment_date is null then raise exception 'Payment date is required'; end if;
  perform private.assert_open_period(d.org_id,p_payment_date);
  if p_amount is null or p_amount<=0 or p_amount::text in ('NaN','Infinity','-Infinity') or p_amount<>round(p_amount,4) then raise exception 'Payment amount must be finite, positive, and have at most four decimal places'; end if;
  if length(coalesce(p_reference,''))>120 then raise exception 'Payment reference is too long'; end if;
  if not exists(select 1 from public.accounts a where a.org_id=d.org_id and a.id=p_account and a.is_active and a.type='asset' and a.reporting_class in ('cash','bank')) then raise exception 'Choose an active cash or bank account'; end if;
  select coalesce(sum(l.amount+l.tax_amount),0) into document_total from public.financial_document_lines l where l.org_id=d.org_id and l.document_id=d.id;
  select coalesce(sum(other.amount),0) into total_reserved from public.financial_document_payments other
    join public.journal_entries e on e.org_id=other.org_id and e.id=other.journal_entry_id
    where other.org_id=d.org_id and other.document_id=d.id and other.id<>payment.id and e.status in ('submitted','pending_approval','approved','posted');
  if p_amount+total_reserved>document_total then raise exception 'Payment exceeds the unpaid document balance'; end if;
  update public.financial_document_payments set payment_date=p_payment_date,account_id=p_account,amount=p_amount,reference=nullif(trim(p_reference),'') where id=payment.id;
  if d.document_type='invoice' then
    lines:=jsonb_build_array(jsonb_build_object('account_id',p_account,'debit',p_amount::text,'credit','0','memo','Customer receipt'),
      jsonb_build_object('account_id',d.control_account_id,'debit','0','credit',p_amount::text,'memo','Reduce accounts receivable'));
  else
    lines:=jsonb_build_array(jsonb_build_object('account_id',d.control_account_id,'debit',p_amount::text,'credit','0','memo','Reduce accounts payable'),
      jsonb_build_object('account_id',p_account,'debit','0','credit',p_amount::text,'memo','Supplier payment'));
  end if;
  perform public.update_journal_entry_draft(payment.journal_entry_id,p_payment_date,nullif(trim(p_reference),''),'Payment for '||d.document_number,lines);
  update public.journal_entries set rejection_reason=null,rejected_at=null,rejected_by=null where org_id=d.org_id and id=payment.journal_entry_id;
  perform private.validate_journal_entry(payment.journal_entry_id);
  update public.journal_entries set status='posted',posted_at=now() where org_id=d.org_id and id=payment.journal_entry_id and status='draft';
  if not found then raise exception 'Corrected payment could not be posted'; end if;
  return payment.journal_entry_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_and_post_financial_document(p_org uuid, p_document_type text, p_party uuid, p_document_number text, p_issue_date date, p_due_date date, p_control_account uuid, p_lines jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare doc_id uuid;
begin
  doc_id:=public.create_financial_document_draft(p_org,p_document_type,p_party,p_document_number,p_issue_date,p_due_date,p_control_account,p_lines);
  perform public.submit_financial_document(doc_id);
  return doc_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.record_financial_document_payment(p_document uuid, p_payment_date date, p_account uuid, p_amount numeric, p_reference text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d public.financial_documents%rowtype;actor uuid:=auth.uid();reserved numeric(30,4);gross_total numeric(30,4);
  org_currency char(3);new_payment uuid;journal_id uuid;payment_lines jsonb;
begin
  if actor is null then raise exception 'Not authenticated'; end if;
  select * into d from public.financial_documents where id=p_document for update;
  if not found then raise exception 'Financial document not found'; end if;
  if not private.has_role(d.org_id,array['owner','administrator','accountant','finance_manager']::public.member_role[]) then raise exception 'Not authorized to record payments'; end if;
  if d.status<>'issued' then raise exception 'Payments require an issued invoice or bill'; end if;
  if p_payment_date is null then raise exception 'Payment date is required'; end if;
  perform private.assert_open_period(d.org_id,p_payment_date);
  if p_amount is null or p_amount<=0 or p_amount::text in ('NaN','Infinity','-Infinity') or p_amount<>round(p_amount,4) then raise exception 'Payment amount must be finite, positive, and have at most four decimal places'; end if;
  if length(coalesce(p_reference,''))>120 then raise exception 'Payment reference is too long'; end if;
  if not exists(select 1 from public.accounts a where a.org_id=d.org_id and a.id=p_account and a.is_active and a.type='asset' and a.reporting_class in ('cash','bank')) then raise exception 'Choose an active cash or bank account'; end if;
  select coalesce(sum(l.amount+l.tax_amount),0) into gross_total from public.financial_document_lines l where l.org_id=d.org_id and l.document_id=d.id;
  select coalesce(sum(p.amount),0) into reserved from public.financial_document_payments p join public.journal_entries e on e.org_id=p.org_id and e.id=p.journal_entry_id where p.org_id=d.org_id and p.document_id=d.id and e.status in ('submitted','pending_approval','approved','posted');
  if p_amount+reserved>gross_total then raise exception 'Payment exceeds the unpaid document balance'; end if;
  insert into public.financial_document_payments(org_id,document_id,payment_date,account_id,amount,reference,created_by)
    values(d.org_id,d.id,p_payment_date,p_account,p_amount,nullif(trim(p_reference),''),actor) returning id into new_payment;
  if d.document_type='invoice' then
    payment_lines:=jsonb_build_array(jsonb_build_object('account_id',p_account,'debit',p_amount::text,'credit','0','memo','Customer receipt'),
      jsonb_build_object('account_id',d.control_account_id,'debit','0','credit',p_amount::text,'memo','Reduce accounts receivable'));
  else
    payment_lines:=jsonb_build_array(jsonb_build_object('account_id',d.control_account_id,'debit',p_amount::text,'credit','0','memo','Reduce accounts payable'),
      jsonb_build_object('account_id',p_account,'debit','0','credit',p_amount::text,'memo','Supplier payment'));
  end if;
  select base_currency into org_currency from public.organizations where id=d.org_id;
  journal_id:=public.create_journal_entry_draft(d.org_id,p_payment_date,nullif(trim(p_reference),''),'Payment for '||d.document_number,org_currency,1,
    case when d.document_type='invoice' then 'customer_payment' else 'supplier_payment' end,payment_lines);
  update public.financial_document_payments set journal_entry_id=journal_id where id=new_payment;
  perform private.validate_journal_entry(journal_id);
  update public.journal_entries set status='posted',posted_at=now() where org_id=d.org_id and id=journal_id and status='draft';
  if not found then raise exception 'Payment journal could not be posted'; end if;
  return journal_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.resubmit_financial_document_payment(p_payment uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare payment public.financial_document_payments%rowtype;d public.financial_documents%rowtype;actor uuid:=auth.uid();
  document_id uuid;amount_reserved numeric(30,4);document_total numeric(30,4);lines jsonb;journal_state public.entry_status;
begin
  if actor is null then raise exception 'Not authenticated'; end if;
  select pay.document_id into document_id from public.financial_document_payments pay where pay.id=p_payment;
  if not found then raise exception 'Payment not found'; end if;
  select * into d from public.financial_documents where id=document_id for update;
  if not found then raise exception 'Financial document not found'; end if;
  select * into payment from public.financial_document_payments where id=p_payment and org_id=d.org_id for update;
  if not found then raise exception 'Payment not found'; end if;
  if payment.created_by<>actor then raise exception 'Only the payment creator may resubmit it'; end if;
  if not private.has_role(d.org_id,array['owner','administrator','accountant','finance_manager']::public.member_role[]) then raise exception 'Not authorized to resubmit this payment'; end if;
  if d.status<>'issued' or payment.journal_entry_id is null then raise exception 'Payment is not eligible for resubmission'; end if;
  select status into journal_state from public.journal_entries where org_id=d.org_id and id=payment.journal_entry_id for update;
  if not found or journal_state<>'draft' then raise exception 'Only a rejected payment draft can be resubmitted'; end if;
  if not exists(select 1 from public.accounts a where a.org_id=d.org_id and a.id=payment.account_id and a.is_active and a.type='asset' and a.reporting_class in ('cash','bank')) then raise exception 'The payment cash or bank account is no longer active'; end if;
  select coalesce(sum(l.amount+l.tax_amount),0) into document_total from public.financial_document_lines l where l.org_id=d.org_id and l.document_id=d.id;
  select coalesce(sum(p.amount),0) into amount_reserved from public.financial_document_payments p
    join public.journal_entries e on e.org_id=p.org_id and e.id=p.journal_entry_id
    where p.org_id=d.org_id and p.document_id=d.id and p.id<>payment.id and e.status in ('submitted','pending_approval','approved','posted');
  if payment.amount+amount_reserved>document_total then raise exception 'Payment now exceeds the unpaid document balance'; end if;
  if d.document_type='invoice' then
    lines:=jsonb_build_array(jsonb_build_object('account_id',payment.account_id,'debit',payment.amount::text,'credit','0','memo','Customer receipt'),
      jsonb_build_object('account_id',d.control_account_id,'debit','0','credit',payment.amount::text,'memo','Reduce accounts receivable'));
  else
    lines:=jsonb_build_array(jsonb_build_object('account_id',d.control_account_id,'debit',payment.amount::text,'credit','0','memo','Reduce accounts payable'),
      jsonb_build_object('account_id',payment.account_id,'debit','0','credit',payment.amount::text,'memo','Supplier payment'));
  end if;
  perform public.update_journal_entry_draft(payment.journal_entry_id,payment.payment_date,payment.reference,'Payment for '||d.document_number,lines);
  update public.journal_entries set rejection_reason=null,rejected_at=null,rejected_by=null where org_id=d.org_id and id=payment.journal_entry_id;
  perform private.validate_journal_entry(payment.journal_entry_id);
  update public.journal_entries set status='posted',posted_at=now() where org_id=d.org_id and id=payment.journal_entry_id and status='draft';
  if not found then raise exception 'Payment could not be posted'; end if;
  return payment.journal_entry_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.submit_financial_document(p_document uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d public.financial_documents%rowtype;actor uuid:=auth.uid();org_currency char(3);journal_id uuid;lines jsonb;
begin
  if actor is null then raise exception 'Not authenticated'; end if;
  select * into d from public.financial_documents where id=p_document for update;
  if not found then raise exception 'Financial document not found'; end if;
  if d.created_by<>actor then raise exception 'Only the creator may post this document'; end if;
  if not private.has_role(d.org_id,array['owner','administrator','accountant','finance_manager']::public.member_role[]) then
    raise exception 'Not authorized to post this document';
  end if;
  if d.status<>'draft' then raise exception 'Only draft documents can be posted'; end if;
  if not exists(select 1 from public.organizations o where o.id=d.org_id and o.accounting_method='accrual') then
    raise exception 'Invoices and bills currently require accrual accounting';
  end if;
  perform private.assert_open_period(d.org_id,d.issue_date);
  lines:=private.document_journal_lines(d.id);
  select base_currency into org_currency from public.organizations where id=d.org_id;
  if d.journal_entry_id is null then
    journal_id:=public.create_journal_entry_draft(d.org_id,d.issue_date,d.document_number,
      initcap(d.document_type)||' '||d.document_number,org_currency,1,
      case when d.document_type='invoice' then 'sales_invoice' else 'purchase_bill' end,lines);
  else
    journal_id:=d.journal_entry_id;
    perform public.update_journal_entry_draft(journal_id,d.issue_date,d.document_number,
      initcap(d.document_type)||' '||d.document_number,lines);
  end if;
  update public.financial_documents set journal_entry_id=journal_id,status='in_review',updated_at=now() where id=d.id;
  perform private.validate_journal_entry(journal_id);
  update public.journal_entries set status='posted',posted_at=now()
    where org_id=d.org_id and id=journal_id and status='draft';
  if not found then raise exception 'Document journal could not be posted'; end if;
  return journal_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.update_and_post_financial_document(p_document uuid, p_party uuid, p_document_number text, p_issue_date date, p_due_date date, p_control_account uuid, p_lines jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.update_financial_document_draft(p_document,p_party,p_document_number,p_issue_date,p_due_date,p_control_account,p_lines);
  perform public.submit_financial_document(p_document);
end;
$function$;


alter policy financial_documents_read on public.financial_documents using (
 private.has_role(org_id,array['owner'::public.member_role,'administrator'::public.member_role,'accountant'::public.member_role,'finance_manager'::public.member_role,'approver'::public.member_role,'auditor'::public.member_role,'viewer'::public.member_role,'employee'::public.member_role])
 and (not private.has_role(org_id,array['employee'::public.member_role]) or issue_date >= current_date-6)
);
alter policy financial_document_lines_read on public.financial_document_lines using (
 private.has_role(org_id,array['owner'::public.member_role,'administrator'::public.member_role,'accountant'::public.member_role,'finance_manager'::public.member_role,'approver'::public.member_role,'auditor'::public.member_role,'viewer'::public.member_role,'employee'::public.member_role])
 and (not private.has_role(org_id,array['employee'::public.member_role]) or exists(select 1 from public.financial_documents d where d.org_id=financial_document_lines.org_id and d.id=financial_document_lines.document_id and d.issue_date>=current_date-6))
);
alter policy financial_document_payments_read on public.financial_document_payments using (
 private.has_role(org_id,array['owner'::public.member_role,'administrator'::public.member_role,'accountant'::public.member_role,'finance_manager'::public.member_role,'approver'::public.member_role,'auditor'::public.member_role,'viewer'::public.member_role,'employee'::public.member_role])
 and (not private.has_role(org_id,array['employee'::public.member_role]) or exists(select 1 from public.financial_documents d where d.org_id=financial_document_payments.org_id and d.id=financial_document_payments.document_id and d.issue_date>=current_date-6))
);
alter policy je_read on public.journal_entries using (
 private.has_role(org_id,array['owner'::public.member_role,'administrator'::public.member_role,'accountant'::public.member_role,'finance_manager'::public.member_role,'approver'::public.member_role,'auditor'::public.member_role,'viewer'::public.member_role,'employee'::public.member_role])
 and (not private.has_role(org_id,array['employee'::public.member_role]) or entry_kind not in ('sales_invoice','purchase_bill','customer_payment','supplier_payment')
  or exists(select 1 from public.financial_documents d where d.org_id=journal_entries.org_id
   and (d.journal_entry_id=journal_entries.id or exists(select 1 from public.financial_document_payments p where p.org_id=journal_entries.org_id and p.document_id=d.id and p.journal_entry_id=journal_entries.id))
   and d.issue_date>=current_date-6))
);
alter policy jl_read on public.journal_lines using (
 private.has_role(org_id,array['owner'::public.member_role,'administrator'::public.member_role,'accountant'::public.member_role,'finance_manager'::public.member_role,'approver'::public.member_role,'auditor'::public.member_role,'viewer'::public.member_role,'employee'::public.member_role])
 and (not private.has_role(org_id,array['employee'::public.member_role]) or exists(select 1 from public.journal_entries e where e.org_id=journal_lines.org_id and e.id=journal_lines.entry_id
  and (e.entry_kind not in ('sales_invoice','purchase_bill','customer_payment','supplier_payment')
   or exists(select 1 from public.financial_documents d where d.org_id=e.org_id
    and (d.journal_entry_id=e.id or exists(select 1 from public.financial_document_payments p where p.org_id=e.org_id and p.document_id=d.id and p.journal_entry_id=e.id))
    and d.issue_date>=current_date-6))))
);
revoke all on function public.create_and_post_financial_document(uuid,text,uuid,text,date,date,uuid,jsonb) from public,anon,authenticated;
revoke all on function public.update_and_post_financial_document(uuid,uuid,text,date,date,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.create_and_post_financial_document(uuid,text,uuid,text,date,date,uuid,jsonb) to authenticated;
grant execute on function public.update_and_post_financial_document(uuid,uuid,text,date,date,uuid,jsonb) to authenticated;
