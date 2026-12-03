-- The journal-entry guard recognizes the database owner as the trusted
-- SECURITY DEFINER context for creating reversal entries. Make that ownership
-- explicit instead of relying on whichever role applied the migration.
alter function public.reverse_journal_entry(uuid,date,text) owner to postgres;
