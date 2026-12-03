-- The journal-entry trigger validates linked document/payment lines by calling
-- private.document_journal_lines(). Keep that helper private (it is tenant data)
-- and run the trigger in its trusted database-owner context instead of granting
-- direct execute access to authenticated clients.
alter function private.guard_financial_document_entry() security definer;
alter function private.guard_financial_document_entry() owner to postgres;
