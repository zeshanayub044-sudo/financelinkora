-- Qualify CTE source columns that share names with RETURNS TABLE output
-- parameters, avoiding PL/pgSQL variable/column ambiguity.
create or replace function public.tax_activity_exact(p_org uuid,p_from date,p_to date)
returns table(tax_code_id uuid,code text,name text,rate text,sales_tax text,purchase_tax text,net_tax text)
language plpgsql stable security invoker set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Not authenticated'; end if;
  if p_from is null or p_to is null or p_from>p_to then raise exception 'Choose a valid tax reporting period'; end if;
  if not private.has_role(p_org,array['owner','administrator','finance_manager','accountant','approver','auditor','viewer']::public.member_role[]) then raise exception 'Not authorized to view this organization'; end if;
  return query
  with recursive source_lines as (
    select d.id document_id,d.org_id,d.document_type,l.tax_code_id,l.tax_amount,e.id entry_id,e.entry_date,0 depth,e.status
    from public.financial_documents d join public.journal_entries e on e.org_id=d.org_id and e.id=d.journal_entry_id
    join public.financial_document_lines l on l.org_id=d.org_id and l.document_id=d.id
    where d.org_id=p_org and e.status in ('posted','reversed') and l.tax_code_id is not null
  ), journal_chain as (
    select * from source_lines
    union all
    select c.document_id,c.org_id,c.document_type,c.tax_code_id,c.tax_amount,child.id,child.entry_date,c.depth+1,child.status
    from journal_chain c join public.journal_entries child on child.org_id=c.org_id and child.reverses_id=c.entry_id
    where child.status in ('posted','reversed')
  ), movements as (
    select c.tax_code_id,c.document_type,
      case when mod(c.depth,2)=0 then c.tax_amount else -c.tax_amount end amount
    from journal_chain c
    where c.status in ('posted','reversed') and c.entry_date between p_from and p_to
  ), totals as (
    select m.tax_code_id,coalesce(sum(m.amount) filter(where m.document_type='invoice'),0) sales,
      coalesce(sum(m.amount) filter(where m.document_type='bill'),0) purchases
    from movements m group by m.tax_code_id
  )
  select t.id,t.code,t.name,t.rate::text,x.sales::text,x.purchases::text,(x.sales-x.purchases)::text
  from totals x join public.tax_codes t on t.org_id=p_org and t.id=x.tax_code_id order by t.code;
end;
$$;
