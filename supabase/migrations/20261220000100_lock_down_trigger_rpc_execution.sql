-- Keep internal DDL/audit trigger functions out of the PostgREST RPC surface.
-- These functions are invoked by PostgreSQL triggers/event triggers only.
revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
revoke execute on function public.trg_audit() from public, anon, authenticated;
revoke execute on function public.trg_entry_number() from public, anon, authenticated;
