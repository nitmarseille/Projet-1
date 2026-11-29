-- Installation / mise à jour depuis le téléphone : coller ces 3 lignes dans Supabase > SQL Editor, puis Run.
-- (Supabase télécharge supabase.sql depuis GitHub et l'exécute : rien de long à coller.)
create extension if not exists http with schema extensions;
do $$ begin execute (select content from extensions.http_get('https://raw.githubusercontent.com/nitmarseille/Projet-1/c00e38578d5c58c2c1d5044e7fe02dde30510c24/supabase.sql')); end $$;
select role, label as nom, code from garde_codes order by role, id;
