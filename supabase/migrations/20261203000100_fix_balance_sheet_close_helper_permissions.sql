-- Keep fiscal-year close lookup inside the caller's RLS context.
-- The previous balance_sheet() called a SECURITY DEFINER helper whose EXECUTE
-- privilege is intentionally revoked from authenticated users. Granting access
-- to that helper would expose cross-tenant close metadata, so inline the lookup
-- and let fiscal_year_closings RLS restrict the rows visible to the caller.
create or replace function public.balance_sheet(p_org uuid,p_as_of date)
returns table(section text,code text,name text,balance numeric)
language sql stable security invoker set search_path = ''
as $$
  with last_close as (
    select max(c.fiscal_year_end) fiscal_year_end
    from public.fiscal_year_closings c
    where c.org_id=p_org and c.fiscal_year_end<=p_as_of
      and (c.status='posted' or (c.status='reversed' and c.reversal_date>p_as_of))
  ), account_balances as (
    select a.id,a.code,a.name,a.type,
      case when a.type='asset' then coalesce(sum(l.base_debit-l.base_credit),0)
           else coalesce(sum(l.base_credit-l.base_debit),0) end balance
    from public.accounts a
    left join public.journal_entries e on e.org_id=a.org_id and e.status in ('posted','reversed') and e.entry_date<=p_as_of
    left join public.journal_lines l on l.account_id=a.id and l.org_id=a.org_id and l.entry_id=e.id
    where a.org_id=p_org and a.type in ('asset','liability','equity') group by a.id,a.code,a.name,a.type
  ), current_earnings as (
    select coalesce(sum(l.base_credit-l.base_debit),0) amount
    from public.accounts a join public.journal_lines l on l.account_id=a.id and l.org_id=a.org_id
    join public.journal_entries e on e.id=l.entry_id and e.org_id=l.org_id cross join last_close lc
    where a.org_id=p_org and a.type in ('revenue','expense') and e.status in ('posted','reversed') and e.entry_date<=p_as_of
      and e.entry_date>coalesce(lc.fiscal_year_end,date '-infinity') and e.entry_kind<>'closing'
      and not(e.entry_kind='reversal' and exists(select 1 from public.journal_entries source
        where source.org_id=e.org_id and source.id=e.reverses_id and source.entry_kind='closing'))
  )
  select case b.type when 'asset' then 'assets' when 'liability' then 'liabilities' else 'equity' end,b.code,b.name,b.balance
    from account_balances b
  union all select 'equity','3999','Current earnings',amount from current_earnings where amount<>0
  order by 1,2;
$$;

revoke all on function public.balance_sheet(uuid,date) from public,anon,authenticated;
grant execute on function public.balance_sheet(uuid,date) to authenticated;
