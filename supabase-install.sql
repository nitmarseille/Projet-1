-- Installation / mise à jour depuis le téléphone : coller ces 3 lignes dans Supabase > SQL Editor, puis Run.
-- (Supabase télécharge supabase.sql depuis GitHub et l'exécute : rien de long à coller.)
create extension if not exists http with schema extensions;
do $$ begin execute (select content from extensions.http_get('https://raw.githubusercontent.com/nitmarseille/Projet-1/6b9c0a854ce397e3741479e64eeda916ad5e78be/supabase.sql')); end $$;
select role, label as nom, code from garde_codes order by role, id;
