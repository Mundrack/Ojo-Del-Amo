#!/bin/bash
# uso: run.sh probe.sql  -> antepone \set ON_ERROR_STOP y begin; helpers y la sonda; siempre termina con rollback
S=/c/Users/mateo/AppData/Local/Temp/claude/C--Users-mateo-WORK-SPACE-OjoDelAmo-Ojo-Del-Amo/25efdbcb-21cb-43f0-8933-24c22f0736a9/scratchpad
( echo '\set ON_ERROR_STOP on'; echo 'begin;'; cat $S/helpers.sql; cat "$S/$1"; echo; echo 'rollback;' ) | docker exec -i supabase_db_Ojo-Del-Amo psql -U postgres -d postgres -v ON_ERROR_STOP=1 2>&1
