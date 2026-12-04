-- Fonction de contrôle d'un SIRET (clé de Luhn + exception La Poste)
CREATE OR REPLACE FUNCTION dq.siret_valide(s text) RETURNS boolean AS $$
DECLARE
    total integer := 0;
    d integer;
    i integer;
BEGIN
    IF s IS NULL OR s !~ '^[0-9]{14}$' THEN
        RETURN false;
    END IF;
    FOR i IN 1..14 LOOP
        d := substr(s, i, 1)::integer;
        IF left(s, 9) <> '356000000' AND i % 2 = 1 THEN
            d := d * 2;
            IF d > 9 THEN d := d - 9; END IF;
        END IF;
        total := total + d;
    END LOOP;
    IF left(s, 9) = '356000000' THEN
        RETURN total % 5 = 0;   -- exception La Poste
    END IF;
    RETURN total % 10 = 0;
END;
$$ LANGUAGE plpgsql IMMUTABLE;

-- Recalcul complet à chaque exécution
DROP VIEW IF EXISTS dq.v_synthese;
DROP TABLE IF EXISTS dq.anomalies CASCADE;
DROP TABLE IF EXISTS dq.rules CASCADE;

CREATE TABLE dq.rules (
    rule_code   text PRIMARY KEY,
    rule_name   text NOT NULL,
    dimension   text NOT NULL,
    severity    text NOT NULL,
    description text NOT NULL
);

INSERT INTO dq.rules VALUES
('R01', 'montant_manquant',               'complétude', 'moyenne', 'Le montant est vide ou illisible'),
('R02', 'montant_nul_ou_negatif',         'validité',   'haute',   'Le montant est inférieur ou égal à 0'),
('R03', 'montant_aberrant',               'validité',   'moyenne', 'Le montant dépasse 1 milliard d''euros'),
('R04', 'date_notification_manquante',    'complétude', 'haute',   'La date de notification est vide ou illisible'),
('R05', 'date_notification_incoherente',  'validité',   'haute',   'Date avant 2000 ou dans le futur'),
('R06', 'publication_avant_notification', 'cohérence',  'faible',  'La date de publication précède la date de notification'),
('R07', 'champ_obligatoire_vide',         'complétude', 'haute',   'uid, acheteur_id, objet ou code_cpv vide'),
('R08', 'siret_invalide',                 'validité',   'moyenne', 'Le SIRET du titulaire échoue au contrôle de Luhn'),
('R09', 'doublon_cle',                    'unicité',    'haute',   'Même uid, titulaire, type d''identifiant et modification_id déjà présents'),
('R10', 'nature_non_normalisee',          'uniformité', 'faible',  'Nature écrite en majuscules (MARCHE, ACCORD-CADRE)'),
('R11', 'donnees_actuelles_manquant',     'complétude', 'moyenne', 'Le champ donnees_actuelles est vide'),
('R12', 'montant_signale_par_la_source',  'validité',   'haute',   'montant_anomalie vaut suspect ou aberrant dans le jeu de données source');

CREATE TABLE dq.anomalies (
    anomaly_id  bigserial PRIMARY KEY,
    rule_code   text NOT NULL REFERENCES dq.rules (rule_code),
    row_id      bigint NOT NULL,
    column_name text,
    value       text,
    detected_at timestamptz NOT NULL DEFAULT now()
);

-- R01
INSERT INTO dq.anomalies (rule_code, row_id, column_name, value)
SELECT 'R01', row_id, 'montant', NULL FROM staging.marches WHERE montant IS NULL;

-- R02
INSERT INTO dq.anomalies (rule_code, row_id, column_name, value)
SELECT 'R02', row_id, 'montant', montant::text FROM staging.marches WHERE montant <= 0;

-- R03
INSERT INTO dq.anomalies (rule_code, row_id, column_name, value)
SELECT 'R03', row_id, 'montant', montant::text FROM staging.marches WHERE montant > 1000000000;

-- R04
INSERT INTO dq.anomalies (rule_code, row_id, column_name, value)
SELECT 'R04', row_id, 'date_notification', NULL FROM staging.marches WHERE date_notification IS NULL;

-- R05
INSERT INTO dq.anomalies (rule_code, row_id, column_name, value)
SELECT 'R05', row_id, 'date_notification', date_notification::text
FROM staging.marches
WHERE date_notification < DATE '2000-01-01' OR date_notification > CURRENT_DATE;

-- R06
INSERT INTO dq.anomalies (rule_code, row_id, column_name, value)
SELECT 'R06', row_id, 'date_publication', date_publication::text
FROM staging.marches
WHERE date_publication < date_notification;

-- R07 : une ligne d'anomalie par champ vide
INSERT INTO dq.anomalies (rule_code, row_id, column_name, value)
SELECT 'R07', m.row_id, v.col, NULL
FROM staging.marches m
CROSS JOIN LATERAL (VALUES
    ('uid', m.uid), ('acheteur_id', m.acheteur_id),
    ('objet', m.objet), ('code_cpv', m.code_cpv)
) AS v(col, val)
WHERE v.val IS NULL;

-- R08 : on valide chaque SIRET distinct une seule fois, puis on remonte les lignes
WITH ids AS (
    SELECT DISTINCT titulaire_id
    FROM staging.marches
    WHERE upper(titulaire_type_identifiant) = 'SIRET' AND titulaire_id IS NOT NULL
),
mauvais AS (
    SELECT titulaire_id FROM ids WHERE NOT dq.siret_valide(titulaire_id)
)
INSERT INTO dq.anomalies (rule_code, row_id, column_name, value)
SELECT 'R08', m.row_id, 'titulaire_id', m.titulaire_id
FROM staging.marches m
JOIN mauvais b ON b.titulaire_id = m.titulaire_id
WHERE upper(m.titulaire_type_identifiant) = 'SIRET';

-- R09 : on garde la première occurrence, on signale les suivantes
INSERT INTO dq.anomalies (rule_code, row_id, column_name, value)
SELECT 'R09', row_id, 'uid', uid
FROM (
    SELECT row_id, uid,
           row_number() OVER (
               PARTITION BY uid, titulaire_id, titulaire_type_identifiant, modification_id
               ORDER BY row_id
           ) AS rn
    FROM staging.marches
) t
WHERE rn > 1;

-- R10
INSERT INTO dq.anomalies (rule_code, row_id, column_name, value)
SELECT 'R10', row_id, 'nature', nature
FROM staging.marches
WHERE nature = upper(nature) AND nature ~ '[A-Z]';

-- R11
INSERT INTO dq.anomalies (rule_code, row_id, column_name, value)
SELECT 'R11', row_id, 'donnees_actuelles', NULL
FROM staging.marches WHERE donnees_actuelles IS NULL;

-- R12
INSERT INTO dq.anomalies (rule_code, row_id, column_name, value)
SELECT 'R12', row_id, 'montant', montant_anomalie
FROM staging.marches
WHERE montant_anomalie IS NOT NULL;

CREATE INDEX idx_dq_anomalies_rule ON dq.anomalies (rule_code);
CREATE INDEX idx_dq_anomalies_row  ON dq.anomalies (row_id);
ANALYZE dq.anomalies;

-- Vue de synthèse (sera utilisée par la page "Qualité des données" de Power BI)
CREATE OR REPLACE VIEW dq.v_synthese AS
SELECT r.rule_code, r.rule_name, r.dimension, r.severity,
       count(a.anomaly_id) AS nb_anomalies,
       round(100.0 * count(a.anomaly_id) / (SELECT count(*) FROM staging.marches), 3) AS pct_des_lignes
FROM dq.rules r
LEFT JOIN dq.anomalies a USING (rule_code)
GROUP BY r.rule_code, r.rule_name, r.dimension, r.severity
ORDER BY r.rule_code;