-- Re-closing a fiscal year after reversing a prior closing journal must
-- recompute operational income/expense activity without counting the old close
-- and its reversal as ordinary revenue/expense activity.
create or replace function private.fiscal_year_close_lines(p_org uuid,p_start date,p_end date,p_retained uuid)
returns table(account_id uuid,debit numeric,credit numeric)
language sql stable security definer set search_path = ''
as $$
  with activity as (
    select a.id account_id,coalesce(sum(l.base_debit-l.base_credit),0)::numeric(30,4) net_debit
    from public.accounts a join public.journal_lines l on l.org_id=a.org_id and l.account_id=a.id
    join public.journal_entries e on e.org_id=l.org_id and e.id=l.entry_id
    where a.org_id=p_org and a.type in ('revenue','expense')
      and e.status in ('posted','reversed') and e.entry_date<=p_end
      and e.entry_kind<>'closing'
      and not (e.entry_kind='reversal' and exists(
        select 1 from public.journal_entries source
        where source.org_id=e.org_id and source.id=e.reverses_id and source.entry_kind='closing'
      ))
    group by a.id
  ), lines as (
    select x.account_id,greatest(-x.net_debit,0)::numeric(30,4) debit,greatest(x.net_debit,0)::numeric(30,4) credit
      from activity x where x.net_debit<>0
    union all
    select p_retained,greatest(sum(x.net_debit),0)::numeric(30,4),greatest(-sum(x.net_debit),0)::numeric(30,4)
      from activity x having sum(x.net_debit)<>0
  )
  select l.account_id,l.debit,l.credit from lines l where l.debit<>0 or l.credit<>0 order by l.account_id;
$$;
