-- A reversal reason is workflow metadata, but it is necessarily present on
-- the reversal draft created by reverse_journal_entry(). Keep every other
-- workflow field database-managed and only allow the reason on a valid reversal.
create or replace function public.trg_entry_guard()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if tg_op='DELETE' then
    if old.status<>'draft' then raise exception 'Only draft entries may be deleted'; end if;
    if old.created_by is distinct from auth.uid() and current_user<>'postgres' then
      raise exception 'Only the creator may delete a draft entry';
    end if;
    return old;
  end if;
  if tg_op='INSERT' then
    if new.status<>'draft' or new.approved_by is not null or new.posted_at is not null then
      raise exception 'Journal entries must be created as drafts';
    end if;
    if new.submitted_at is not null or new.rejected_at is not null or new.rejected_by is not null
       or new.rejection_reason is not null
       or (new.reversal_reason is not null and (new.entry_kind<>'reversal' or new.reverses_id is null)) then
      raise exception 'Workflow metadata is database-managed';
    end if;
    if current_user<>'postgres' and (new.entry_kind='reversal' or new.reverses_id is not null) then
      raise exception 'Reversals must be created through reverse_journal_entry';
    end if;
    if new.created_by is distinct from auth.uid() and current_user<>'postgres' then
      raise exception 'The creator must be the authenticated user';
    end if;
    return new;
  end if;
  if current_user<>'postgres' and old.status<>'draft' then raise exception 'Only draft entries may be edited'; end if;
  if new.id is distinct from old.id or new.org_id is distinct from old.org_id
     or new.created_by is distinct from old.created_by or new.entry_no is distinct from old.entry_no
     or new.entry_kind is distinct from old.entry_kind or new.reverses_id is distinct from old.reverses_id
     or new.created_at is distinct from old.created_at then
    raise exception 'Journal entry identity fields are immutable';
  end if;
  if current_user<>'postgres' and (
       new.status is distinct from old.status or new.approved_by is distinct from old.approved_by
       or new.posted_at is distinct from old.posted_at or new.submitted_at is distinct from old.submitted_at
       or new.rejected_at is distinct from old.rejected_at or new.rejected_by is distinct from old.rejected_by
       or new.rejection_reason is distinct from old.rejection_reason or new.reversal_reason is distinct from old.reversal_reason) then
    raise exception 'Workflow fields may only be changed by accounting functions';
  end if;
  return new;
end;
$$;
