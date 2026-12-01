-- Schéma initial de MicroCRM pour PostgreSQL. Produit par Hibernate à partir des entités (Person, Organization,
-- AuditedEntity), puis relu : PostgresSchemaTests lance l'application avec `ddl-auto=validate`, donc un écart avec les
-- entités fait échouer le démarrage. Ne jamais modifier ce fichier une fois appliqué quelque part : ajouter une
-- migration V2, V3… Compatible avec la version précédente de l'application (ajouter d'abord, supprimer plus tard).

-- Identifiants par blocs de 50 (GenerationType.AUTO) : chaque instance du back réserve un bloc, donc plusieurs
-- instances n'obtiennent jamais le même identifiant.
create sequence organization_seq start with 1 increment by 50;
create sequence person_seq start with 1 increment by 50;

create table organization (
    id bigint not null,
    created_at timestamp(6) not null,
    updated_at timestamp(6) not null,
    name varchar(255),
    constraint pk_organization primary key (id)
);

create table person (
    id bigint not null,
    created_at timestamp(6) not null,
    updated_at timestamp(6) not null,
    bio varchar(255),
    email varchar(255),
    first_name varchar(255),
    last_name varchar(255),
    phone varchar(255),
    constraint pk_person primary key (id)
);

create table organization_persons (
    organizations_id bigint not null,
    persons_id bigint not null,
    constraint fk_organization_persons_person foreign key (persons_id) references person,
    constraint fk_organization_persons_organization foreign key (organizations_id) references organization
);

-- Ajouts à la sortie d'Hibernate : PostgreSQL n'indexe pas les clés étrangères, et la recherche par adresse
-- électronique (PersonRepository.findByEmail) est un appel de l'API.
create index idx_organization_persons_person on organization_persons (persons_id);
create index idx_organization_persons_organization on organization_persons (organizations_id);
create index idx_person_email on person (email);
