-- Jeu de données fictives pour les tests de charge (environnement jetable uniquement) : 1 000 organisations et
-- 10 000 personnes, dix par organisation. Identifiants à partir de 1 000 000 pour ne pas croiser les séquences.
-- Lancement : kubectl -n microcrm-staging exec -i microcrm-db-0 -- sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < scripts/essais/charge/remplir.sql
begin;
insert into organization (id, created_at, updated_at, name)
select 1000000 + n, now(), now(), 'Organisation ' || n from generate_series(1, 1000) as n;
insert into person (id, created_at, updated_at, bio, email, first_name, last_name, phone)
select 1000000 + n, now(), now(), repeat('Texte fictif. ', 10), 'personne' || n || '@example.net', 'Prenom' || n, 'Nom' || n,
       '0100000000'
from generate_series(1, 10000) as n;
insert into organization_persons (organizations_id, persons_id)
select 1000001 + (n - 1) % 1000, 1000000 + n from generate_series(1, 10000) as n;
commit;
analyze;
