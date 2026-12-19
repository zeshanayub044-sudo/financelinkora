-- Ensure every newly created organization's starter chart has the same
-- reporting classifications as the original starter-chart backfill.
-- The create_organization RPC inserts starter accounts without explicitly
-- setting reporting_class, so classify those reserved codes on insert.
create or replace function private.classify_starter_reporting_class()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.reporting_class is null then
    new.reporting_class := case
      when new.code = '1000' and new.type = 'asset' then 'cash'
      when new.code = '1100' and new.type = 'asset' then 'bank'
      when new.code = '1200' and new.type = 'asset' then 'receivable'
      when new.code = '2000' and new.type = 'liability' then 'payable'
      else new.reporting_class
    end;
  end if;
  return new;
end;
$$;

revoke all on function private.classify_starter_reporting_class() from public, anon, authenticated;

drop trigger if exists classify_starter_reporting_class on public.accounts;
create trigger classify_starter_reporting_class
before insert on public.accounts
for each row execute function private.classify_starter_reporting_class();
