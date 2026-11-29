-- Installation / mise à jour depuis le téléphone : coller ces 3 lignes dans Supabase > SQL Editor, puis Run.
-- (Supabase télécharge supabase.sql depuis GitHub et l'exécute : rien de long à coller.)
create extension if not exists http with schema extensions;
do $$ begin execute (select content from extensions.http_get('https://raw.githubusercontent.com/nitmarseille/Projet-1/7d87dee88d15bd5ca877fe6f3e42d2594e70cde3/supabase.sql')); end $$;
select role, label as nom, code from garde_codes order by role, id;
