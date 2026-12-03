-- Use unambiguous local variable names where they overlap fixed-asset table
-- columns (period_start, period_end, run_id).
create or replace function public.create_fixed_asset_depreciation_draft(p_org uuid,p_period_end date)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare
  actor uuid:=auth.uid();
  v_period_start date;
  v_period_end date;
  org_currency char(3);
  v_run_id uuid;
  v_journal_id uuid;
  lines jsonb;
begin
  if actor is null then raise exception 'Not authenticated'; end if;
  if not private.has_role(p_org,array['owner','administrator','accountant','finance_manager']::public.member_role[]) then raise exception 'Not authorized to create depreciation entries'; end if;
  if p_period_end is null then raise exception 'Depreciation period end is required'; end if;
  v_period_start:=date_trunc('month',p_period_end)::date;
  v_period_end:=(date_trunc('month',p_period_end)+interval '1 month - 1 day')::date;
  if p_period_end<>v_period_end then raise exception 'Choose the final calendar day of the depreciation month'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_org::text||v_period_end::text,2));
  if not exists(select 1 from public.organizations o where o.id=p_org and o.accounting_method='accrual') then raise exception 'Fixed-asset depreciation requires accrual accounting'; end if;
  perform private.assert_open_period(p_org,v_period_end);
  if exists(
    select 1 from public.fixed_assets a
    cross join lateral generate_series(
      date_trunc('month',a.in_service_date)::date,
      (v_period_start-interval '1 month')::date,
      interval '1 month'
    ) m(month_start)
    where a.org_id=p_org and a.status='active' and a.in_service_date<=v_period_end
      and ((extract(year from m.month_start)-extract(year from a.in_service_date))*12+extract(month from m.month_start)-extract(month from a.in_service_date)+1)<=a.useful_life_months
      and not exists(select 1 from public.asset_depreciation_lines dl where dl.org_id=a.org_id and dl.asset_id=a.id
        and dl.period_end=(m.month_start+interval '1 month - 1 day')::date and dl.status='posted')
  ) then raise exception 'Post every earlier eligible monthly depreciation period before continuing'; end if;
  if not exists(select 1 from public.fixed_assets a where a.org_id=p_org and a.status='active' and a.in_service_date<=v_period_end
      and ((extract(year from v_period_end)-extract(year from a.in_service_date))*12+extract(month from v_period_end)-extract(month from a.in_service_date)+1)<=a.useful_life_months
      and not exists(select 1 from public.asset_depreciation_lines dl where dl.org_id=a.org_id and dl.asset_id=a.id and dl.period_end=v_period_end and dl.status<>'reversed')) then
    raise exception 'No active, not-yet-depreciated fixed assets are eligible for this month'; end if;
  insert into public.asset_depreciation_runs(org_id,period_start,period_end,created_by)
    values(p_org,v_period_start,v_period_end,actor) returning id into v_run_id;
  insert into public.asset_depreciation_lines(org_id,run_id,asset_id,period_end,amount)
  select p_org,v_run_id,a.id,v_period_end,
    least(round((a.cost-a.residual_value)/a.useful_life_months,4),
      (a.cost-a.residual_value)-round((a.cost-a.residual_value)/a.useful_life_months,4)*(
        (extract(year from v_period_end)-extract(year from a.in_service_date))*12+extract(month from v_period_end)-extract(month from a.in_service_date)
      ))
  from public.fixed_assets a
  where a.org_id=p_org and a.status='active' and a.in_service_date<=v_period_end
    and ((extract(year from v_period_end)-extract(year from a.in_service_date))*12+extract(month from v_period_end)-extract(month from a.in_service_date)+1)<=a.useful_life_months
    and not exists(select 1 from public.asset_depreciation_lines dl where dl.org_id=a.org_id and dl.asset_id=a.id and dl.period_end=v_period_end and dl.status<>'reversed');
  select jsonb_agg(x.line order by x.account_id,x.side) into lines from (
    select fa.depreciation_expense_account_id account_id,1 side,jsonb_build_object('account_id',fa.depreciation_expense_account_id,'debit',dl.amount::text,'credit','0','memo','Depreciation · '||fa.asset_code) line
    from public.asset_depreciation_lines dl join public.fixed_assets fa on fa.org_id=dl.org_id and fa.id=dl.asset_id where dl.org_id=p_org and dl.run_id=v_run_id
    union all
    select fa.accumulated_depreciation_account_id,2,jsonb_build_object('account_id',fa.accumulated_depreciation_account_id,'debit','0','credit',dl.amount::text,'memo','Accumulated depreciation · '||fa.asset_code)
    from public.asset_depreciation_lines dl join public.fixed_assets fa on fa.org_id=dl.org_id and fa.id=dl.asset_id where dl.org_id=p_org and dl.run_id=v_run_id
  ) x;
  select base_currency into org_currency from public.organizations where id=p_org;
  v_journal_id:=public.create_journal_entry_draft(p_org,v_period_end,'DEP-'||to_char(v_period_end,'YYYY-MM'),'Monthly straight-line depreciation',org_currency,1,'depreciation',lines);
  update public.asset_depreciation_runs set journal_entry_id=v_journal_id where org_id=p_org and id=v_run_id;
  perform public.submit_journal_entry(v_journal_id);
  return v_journal_id;
end;
$$;
