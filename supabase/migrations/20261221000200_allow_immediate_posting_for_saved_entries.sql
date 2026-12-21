create or replace function public.create_and_post_journal_entry(
  p_org uuid,
  p_entry_date date,
  p_reference text,
  p_description text,
  p_currency character,
  p_exchange_rate numeric,
  p_entry_kind text,
  p_lines jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  actor uuid := auth.uid();
  new_entry uuid;
begin
  if actor is null then raise exception 'Not authenticated'; end if;
  if not private.has_role(p_org, array['owner','administrator','accountant','finance_manager']::public.member_role[]) then
    raise exception 'Not authorized to create transactions';
  end if;
  if p_entry_kind not in ('income','expense','general','opening_balance','bank_transfer') then
    raise exception 'Unsupported transaction type';
  end if;
  if p_entry_date is null then raise exception 'Transaction date is required'; end if;
  new_entry := public.create_journal_entry_draft(
    p_org, p_entry_date, p_reference, p_description,
    p_currency, p_exchange_rate, p_entry_kind, p_lines
  );
  perform private.validate_journal_entry(new_entry);
  update public.journal_entries
  set status = 'posted'::public.entry_status, posted_at = now()
  where id = new_entry and org_id = p_org and status = 'draft';
  if not found then raise exception 'Transaction could not be posted'; end if;
  return new_entry;
end;
$function$;
revoke all on function public.create_and_post_journal_entry(uuid,date,text,text,character,numeric,text,jsonb) from public, anon;
grant execute on function public.create_and_post_journal_entry(uuid,date,text,text,character,numeric,text,jsonb) to authenticated;
