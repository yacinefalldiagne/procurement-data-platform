-- =========================================================
-- 0. Nettoyage (le script est rejouable)
-- =========================================================
DROP TABLE IF EXISTS mart.bridge_marche_fournisseur CASCADE;
DROP TABLE IF EXISTS mart.fact_marches CASCADE;
DROP TABLE IF EXISTS mart.dim_acheteur CASCADE;
DROP TABLE IF EXISTS mart.dim_fournisseur CASCADE;
DROP TABLE IF EXISTS mart.dim_cpv CASCADE;
DROP TABLE IF EXISTS mart.dim_date CASCADE;
DROP TABLE IF EXISTS mart.tmp_courant;

-- =========================================================
-- 1. Table de travail : lignes actuelles, valides et normalisées
-- =========================================================
CREATE TABLE mart.tmp_courant AS
SELECT
    m.row_id,
    m.uid,
    m.marche_id,
    staging.try_int(m.modification_id)                          AS modif,
    CASE
        WHEN m.nature IS NULL THEN 'Non renseigné'
        WHEN upper(m.nature) IN ('MARCHE', 'MARCHÉ') THEN 'Marché'
        WHEN upper(m.nature) LIKE 'ACCORD%CADRE' THEN 'Accord-cadre'
        WHEN upper(m.nature) IN ('MARCHE SUBSEQUENT', 'MARCHÉ SUBSÉQUENT') THEN 'Marché subséquent'
        WHEN upper(m.nature) IN ('MARCHE DE PARTENARIAT', 'MARCHÉ DE PARTENARIAT') THEN 'Marché de partenariat'
        WHEN upper(m.nature) IN ('MARCHE DE DEFENSE OU DE SECURITE', 'MARCHÉ DE DÉFENSE OU DE SÉCURITÉ') THEN 'Marché de défense ou de sécurité'
        ELSE initcap(lower(m.nature))
    END                                                         AS nature,
    COALESCE(initcap(lower(m.type)), 'Non renseigné')           AS type_marche,
    COALESCE(m.procedure, 'Non renseignée')                     AS procedure,
    m.objet,
    COALESCE(left(m.code_cpv, 8), 'INCONNU')                    AS cpv_code,
    m.duree_mois,
    m.offres_recues,
    m.date_notification,
    m.date_publication,
    m.montant_anomalie,
    max(m.montant) OVER (PARTITION BY m.uid)                    AS montant_brut,
    max(CASE WHEN m.montant > 0 AND m.montant <= 1000000000
              AND m.montant_anomalie IS NULL THEN m.montant END)
        OVER (PARTITION BY m.uid)                               AS montant_marche_propre,
    -- acheteur
    COALESCE(m.acheteur_id, 'INCONNU')                          AS acheteur_id,
    m.acheteur_nom, m.acheteur_categorie, m.acheteur_commune_nom,
    m.acheteur_departement_code, m.acheteur_departement_nom, m.acheteur_region_nom,
    -- titulaire : identifiant et type normalisés
    CASE WHEN m.titulaire_id IS NULL OR m.titulaire_id ~ '^[Xx]+$'
         THEN 'INCONNU' ELSE m.titulaire_id END                 AS titulaire_id,
    CASE
        WHEN m.titulaire_id IS NULL OR m.titulaire_id ~ '^[Xx]+$'              THEN 'INCONNU'
        WHEN upper(m.titulaire_type_identifiant) = 'SIRET'                     THEN 'SIRET'
        WHEN upper(m.titulaire_type_identifiant) IN ('TVA', 'TVA_INTRACOMMUNAUTAIRE') THEN 'TVA'
        WHEN upper(m.titulaire_type_identifiant) IN ('HORS_UE', 'HORS-UE', 'HORS UE') THEN 'HORS_UE'
        ELSE COALESCE(upper(m.titulaire_type_identifiant), 'NON_RENSEIGNE')
    END                                                         AS titulaire_type_id,
    m.titulaire_nom, m.titulaire_categorie, m.titulaire_activite_code,
    m.titulaire_departement_nom, m.titulaire_region_nom
FROM staging.marches m
WHERE m.donnees_actuelles IS TRUE
  AND m.uid IS NOT NULL
  AND m.date_notification BETWEEN DATE '2000-01-01' AND CURRENT_DATE
  AND (m.nature IS NULL OR upper(m.nature) NOT LIKE 'CONCESSION%');

CREATE INDEX ON mart.tmp_courant (uid);

-- =========================================================
-- 2. Dimensions
-- =========================================================
CREATE TABLE mart.dim_date AS
SELECT
    to_char(d, 'YYYYMMDD')::int                AS date_key,
    d::date                                    AS date,
    extract(year FROM d)::int                  AS annee,
    extract(quarter FROM d)::int               AS trimestre,
    extract(month FROM d)::int                 AS mois,
    (ARRAY['Janvier','Février','Mars','Avril','Mai','Juin','Juillet',
           'Août','Septembre','Octobre','Novembre','Décembre'])[extract(month FROM d)::int] AS nom_mois,
    to_char(d, 'YYYY-MM')                      AS annee_mois,
    extract(isodow FROM d)::int                AS jour_semaine
FROM generate_series(DATE '2000-01-01', DATE '2030-12-31', INTERVAL '1 day') AS g(d);

CREATE TABLE mart.dim_acheteur AS
SELECT row_number() OVER (ORDER BY acheteur_id) AS acheteur_key, t.*
FROM (
    SELECT DISTINCT ON (acheteur_id)
        acheteur_id, acheteur_nom, acheteur_categorie, acheteur_commune_nom,
        acheteur_departement_code, acheteur_departement_nom, acheteur_region_nom
    FROM mart.tmp_courant
    ORDER BY acheteur_id, date_notification DESC, row_id DESC
) t;

CREATE TABLE mart.dim_fournisseur AS
SELECT row_number() OVER (ORDER BY titulaire_id, titulaire_type_id) AS fournisseur_key, t.*
FROM (
    SELECT DISTINCT ON (titulaire_id, titulaire_type_id)
        titulaire_id,
        titulaire_type_id,
        CASE WHEN titulaire_type_id = 'SIRET' THEN left(titulaire_id, 9) END AS siren,
        titulaire_nom, titulaire_categorie, titulaire_activite_code,
        titulaire_departement_nom, titulaire_region_nom
    FROM mart.tmp_courant
    ORDER BY titulaire_id, titulaire_type_id, date_notification DESC, row_id DESC
) t;

CREATE TABLE mart.dim_cpv AS
SELECT row_number() OVER (ORDER BY cpv_code) AS cpv_key,
       cpv_code,
       CASE WHEN cpv_code ~ '^[0-9]{8}$' THEN left(cpv_code, 2) END AS cpv_division,
       CASE WHEN cpv_code ~ '^[0-9]{8}$' THEN left(cpv_code, 3) END AS cpv_groupe
FROM (SELECT DISTINCT cpv_code FROM mart.tmp_courant) t;

ALTER TABLE mart.dim_date        ADD PRIMARY KEY (date_key);
ALTER TABLE mart.dim_acheteur    ADD PRIMARY KEY (acheteur_key);
ALTER TABLE mart.dim_fournisseur ADD PRIMARY KEY (fournisseur_key);
ALTER TABLE mart.dim_cpv         ADD PRIMARY KEY (cpv_key);
CREATE UNIQUE INDEX ON mart.dim_acheteur (acheteur_id);
CREATE UNIQUE INDEX ON mart.dim_fournisseur (titulaire_id, titulaire_type_id);
CREATE UNIQUE INDEX ON mart.dim_cpv (cpv_code);

-- =========================================================
-- 3. Table de faits : une ligne par marché (dernière version)
-- =========================================================
CREATE TABLE mart.fact_marches AS
WITH marche AS (
    SELECT DISTINCT ON (uid) *
    FROM mart.tmp_courant
    ORDER BY uid, modif DESC NULLS LAST, row_id
),
nb AS (
    SELECT uid, count(DISTINCT titulaire_id || '|' || titulaire_type_id) AS nb_titulaires
    FROM mart.tmp_courant
    GROUP BY uid
),
anom AS (
    SELECT row_id, count(*) AS nb_anomalies
    FROM dq.anomalies
    GROUP BY row_id
)
SELECT
    row_number() OVER (ORDER BY m.uid)                         AS marche_key,
    m.uid,
    m.marche_id,
    m.row_id                                                   AS source_row_id,
    a.acheteur_key,
    f.fournisseur_key                                          AS fournisseur_principal_key,
    c.cpv_key,
    to_char(m.date_notification, 'YYYYMMDD')::int              AS date_notification_key,
    m.date_publication,
    m.nature,
    m.type_marche,
    m.procedure,
    m.objet,
    m.duree_mois,
    m.offres_recues,
    m.montant_brut                                             AS montant,
    m.montant_anomalie,
    (m.montant_marche_propre IS NOT NULL)                      AS montant_valide,
    m.montant_marche_propre                                    AS montant_exploitable,
    (m.nature = 'Accord-cadre')                                AS est_accord_cadre,
    CASE WHEN m.nature <> 'Accord-cadre'
         THEN m.montant_marche_propre END                      AS montant_engage,
    nb.nb_titulaires,
    COALESCE(an.nb_anomalies, 0)                               AS nb_anomalies
FROM marche m
JOIN nb                    ON nb.uid = m.uid
JOIN mart.dim_acheteur a   ON a.acheteur_id = m.acheteur_id
JOIN mart.dim_fournisseur f ON f.titulaire_id = m.titulaire_id
                           AND f.titulaire_type_id = m.titulaire_type_id
JOIN mart.dim_cpv c        ON c.cpv_code = m.cpv_code
LEFT JOIN anom an          ON an.row_id = m.row_id;

ALTER TABLE mart.fact_marches ADD PRIMARY KEY (marche_key);
CREATE UNIQUE INDEX ON mart.fact_marches (uid);

-- =========================================================
-- 4. Table de liaison : tous les titulaires d'un marché (cotraitants)
-- =========================================================
CREATE TABLE mart.bridge_marche_fournisseur AS
SELECT DISTINCT f.marche_key, d.fournisseur_key
FROM mart.tmp_courant t
JOIN mart.fact_marches f    ON f.uid = t.uid
JOIN mart.dim_fournisseur d ON d.titulaire_id = t.titulaire_id
                           AND d.titulaire_type_id = t.titulaire_type_id;

ALTER TABLE mart.bridge_marche_fournisseur ADD PRIMARY KEY (marche_key, fournisseur_key);

-- =========================================================
-- 5. Clés étrangères (garantissent l'intégrité du modèle)
-- =========================================================
ALTER TABLE mart.fact_marches
    ADD FOREIGN KEY (acheteur_key)                REFERENCES mart.dim_acheteur (acheteur_key),
    ADD FOREIGN KEY (fournisseur_principal_key)   REFERENCES mart.dim_fournisseur (fournisseur_key),
    ADD FOREIGN KEY (cpv_key)                     REFERENCES mart.dim_cpv (cpv_key),
    ADD FOREIGN KEY (date_notification_key)       REFERENCES mart.dim_date (date_key);

ALTER TABLE mart.bridge_marche_fournisseur
    ADD FOREIGN KEY (marche_key)      REFERENCES mart.fact_marches (marche_key),
    ADD FOREIGN KEY (fournisseur_key) REFERENCES mart.dim_fournisseur (fournisseur_key);

CREATE INDEX ON mart.fact_marches (acheteur_key);
CREATE INDEX ON mart.fact_marches (fournisseur_principal_key);
CREATE INDEX ON mart.fact_marches (cpv_key);
CREATE INDEX ON mart.fact_marches (date_notification_key);

DROP TABLE mart.tmp_courant;
ANALYZE;