-- Console installée sur le serveur ALOA : elle appelle aloa.console avec la clé secrète du projet (rôle service_role).
create or replace function public.aloa_console(p jsonb) returns jsonb
  language sql security definer set search_path = aloa, pg_temp as $$ select aloa.console(p) $$;
revoke all on function public.aloa_console(jsonb) from public, anon, authenticated;
grant execute on function public.aloa_console(jsonb) to service_role;
-- Les installeurs sont désormais publiés sur GitHub : versions.fichier contient alors l'URL https du fichier.
comment on column aloa.versions.fichier is 'URL https de l''installeur (version GitHub), ou chemin dans le bucket versions';
