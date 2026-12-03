-- Preserve the trusted trigger execution context after replacing its body.
alter function private.guard_financial_document_entry() security definer;
alter function private.guard_financial_document_entry() owner to postgres;
