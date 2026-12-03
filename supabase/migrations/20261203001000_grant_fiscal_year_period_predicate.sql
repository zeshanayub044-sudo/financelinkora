-- The accounting-period trigger runs in the caller's context and invokes this
-- non-sensitive fiscal-year boundary predicate. Grant only authenticated users
-- the execute privilege needed for that trigger; keep it unavailable to anon.
revoke all on function private.is_fiscal_year_end_period(uuid,date,date) from public,anon,authenticated;
grant execute on function private.is_fiscal_year_end_period(uuid,date,date) to authenticated;
