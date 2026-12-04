-- Fonctions de conversion sécurisées : valeur invalide -> NULL (jamais d'erreur)
CREATE OR REPLACE FUNCTION staging.try_numeric(t text) RETURNS numeric AS $$
    SELECT CASE WHEN btrim(t) ~ '^-?[0-9]+(\.[0-9]+)?$' THEN btrim(t)::numeric END
$$ LANGUAGE sql IMMUTABLE;

CREATE OR REPLACE FUNCTION staging.try_int(t text) RETURNS integer AS $$
    SELECT CASE WHEN btrim(t) ~ '^-?[0-9]{1,9}$' THEN btrim(t)::integer END
$$ LANGUAGE sql IMMUTABLE;

CREATE OR REPLACE FUNCTION staging.try_bool(t text) RETURNS boolean AS $$
    SELECT CASE
        WHEN lower(btrim(t)) IN ('true', 't', '1', 'oui') THEN true
        WHEN lower(btrim(t)) IN ('false', 'f', '0', 'non') THEN false
    END
$$ LANGUAGE sql IMMUTABLE;

CREATE OR REPLACE FUNCTION staging.try_date(t text) RETURNS date AS $$
BEGIN
    IF t ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}' THEN
        RETURN left(t, 10)::date;
    END IF;
    RETURN NULL;
EXCEPTION WHEN others THEN
    RETURN NULL;  -- date impossible (ex : 2026-02-30)
END;
$$ LANGUAGE plpgsql IMMUTABLE;

-- Table staging : typée, renommée, sans les colonnes inutiles
DROP TABLE IF EXISTS staging.marches CASCADE;

CREATE TABLE staging.marches AS
SELECT
    row_number() OVER ()                                   AS row_id,
    NULLIF(btrim("uid"), '')                               AS uid,
    NULLIF(btrim("id"), '')                                AS marche_id,
    NULLIF(btrim("nature"), '')                            AS nature,
    NULLIF(btrim("type"), '')                              AS type,
    NULLIF(btrim("procedure"), '')                         AS procedure,
    NULLIF(btrim("objet"), '')                             AS objet,
    NULLIF(btrim("codeCPV"), '')                           AS code_cpv,
    staging.try_numeric("montant")                         AS montant,
    staging.try_numeric("montant_rationalise")             AS montant_rationalise,
    NULLIF(btrim("montant_anomalie"), '')                  AS montant_anomalie,
    NULLIF(btrim("montant_anomalie_raisons"), '')          AS montant_anomalie_raisons,
    staging.try_int("dureeMois")                           AS duree_mois,
    staging.try_int("offresRecues")                        AS offres_recues,
    staging.try_date("dateNotification")                   AS date_notification,
    staging.try_date("datePublicationDonnees")             AS date_publication,
    NULLIF(btrim("formePrix"), '')                         AS forme_prix,
    staging.try_bool("marcheInnovant")                     AS marche_innovant,
    staging.try_bool("sousTraitanceDeclaree")              AS sous_traitance_declaree,
    NULLIF(btrim("idAccordCadre"), '')                     AS id_accord_cadre,
    -- acheteur
    NULLIF(btrim("acheteur_id"), '')                       AS acheteur_id,
    NULLIF(btrim("acheteur_nom"), '')                      AS acheteur_nom,
    NULLIF(btrim("acheteur_categorie"), '')                AS acheteur_categorie,
    NULLIF(btrim("acheteur_commune_nom"), '')              AS acheteur_commune_nom,
    NULLIF(btrim("acheteur_departement_code"), '')         AS acheteur_departement_code,
    NULLIF(btrim("acheteur_departement_nom"), '')          AS acheteur_departement_nom,
    NULLIF(btrim("acheteur_region_nom"), '')               AS acheteur_region_nom,
    -- titulaire (fournisseur)
    NULLIF(btrim("titulaire_id"), '')                      AS titulaire_id,
    NULLIF(btrim("titulaire_typeIdentifiant"), '')         AS titulaire_type_identifiant,
    NULLIF(btrim("titulaire_nom"), '')                     AS titulaire_nom,
    NULLIF(btrim("titulaire_categorie"), '')               AS titulaire_categorie,
    NULLIF(btrim("titulaire_activite_code"), '')           AS titulaire_activite_code,
    NULLIF(btrim("titulaire_departement_nom"), '')         AS titulaire_departement_nom,
    NULLIF(btrim("titulaire_region_nom"), '')              AS titulaire_region_nom,
    -- historique des modifications et traçabilité
    NULLIF(btrim("modification_id"), '')                   AS modification_id,
    staging.try_bool("donneesActuelles")                   AS donnees_actuelles,
    NULLIF(btrim("sourceDataset"), '')                     AS source_dataset,
    NULLIF(btrim("sourceFile"), '')                        AS source_file,
    "_loaded_at"                                           AS loaded_at
FROM raw.decp;

ALTER TABLE staging.marches ADD PRIMARY KEY (row_id);
CREATE INDEX idx_staging_marches_uid ON staging.marches (uid);
CREATE INDEX idx_staging_marches_date ON staging.marches (date_notification);
ANALYZE staging.marches;