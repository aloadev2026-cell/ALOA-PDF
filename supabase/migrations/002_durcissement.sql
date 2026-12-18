alter function aloa.num(text) set search_path = '';
alter function aloa.nouvelle_cle() set search_path = '';
revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
