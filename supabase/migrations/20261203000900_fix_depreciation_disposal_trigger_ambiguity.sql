-- Qualify depreciation trigger locals to avoid collisions with table columns.
create or replace function private.guard_depreciation_after_disposal()
returns trigger language plpgsql set search_path = ''
as $$
declare v_run_id uuid; v_period_end date;
begin
  if new.entry_kind<>'depreciation' or new.status not in ('submitted','pending_approval','approved','posted') then return new; end if;
  select r.id,r.period_end into v_run_id,v_period_end from public.asset_depreciation_runs r
    where r.org_id=new.org_id and r.journal_entry_id=new.id for update;
  if v_run_id is null then return new; end if;
  if exists(select 1 from public.asset_depreciation_lines dl join public.fixed_asset_disposals d on d.org_id=dl.org_id and d.asset_id=dl.asset_id
    where dl.org_id=new.org_id and dl.run_id=v_run_id and d.status<>'reversed' and d.disposal_date<v_period_end) then
    raise exception 'Depreciation cannot be submitted after an asset disposal has been initiated';
  end if;
  return new;
end;
$$;
revoke all on function private.guard_depreciation_after_disposal() from public,anon,authenticated;
