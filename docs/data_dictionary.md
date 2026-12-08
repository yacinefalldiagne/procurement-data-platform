# Dictionnaire de données

Source : DECP consolidées (format tabulaire), data.gouv.fr, fichier parquet.

## Schéma `raw`

| Table      | Description                                                                                                                   |
| ---------- | ----------------------------------------------------------------------------------------------------------------------------- |
| `raw.decp` | Copie du fichier source : 66 colonnes, toutes en `TEXT`, plus `_loaded_at` (horodatage du chargement). Aucune transformation. |

## Schéma `staging`

`staging.marches` : une ligne par ligne du fichier source (marché x titulaire x version), typée et renommée en `snake_case`.

| Colonne                                                               | Type               | Description                                                                                |
| --------------------------------------------------------------------- | ------------------ | ------------------------------------------------------------------------------------------ |
| `row_id`                                                              | bigint             | Identifiant technique de la ligne (recréé à chaque reconstruction)                         |
| `uid`                                                                 | text               | Identifiant du marché                                                                      |
| `marche_id`                                                           | text               | Identifiant fourni par l'acheteur                                                          |
| `modification_id`                                                     | text               | Numéro de version du marché (0, 1, 2...)                                                   |
| `donnees_actuelles`                                                   | boolean            | `true` si la ligne est la dernière version                                                 |
| `nature`                                                              | text               | Marché, accord-cadre... (casse brute de la source)                                         |
| `type`, `procedure`, `objet`, `code_cpv`                              | text               | Type de contrat, procédure, objet, code CPV                                                |
| `montant`                                                             | numeric            | Montant brut de la source                                                                  |
| `montant_rationalise`, `montant_anomalie`, `montant_anomalie_raisons` | numeric / text     | Colonnes calculées par le producteur de la source ; seule `montant_anomalie` est exploitée |
| `duree_mois`, `offres_recues`                                         | integer            | Durée et nombre d'offres                                                                   |
| `date_notification`, `date_publication`                               | date               | Dates (NULL si illisibles)                                                                 |
| `acheteur_*`                                                          | text               | Identifiant, nom, catégorie, commune, département, région                                  |
| `titulaire_*`                                                         | text               | Identifiant, type d'identifiant, nom, catégorie, activité, département, région             |
| `source_dataset`, `source_file`, `loaded_at`                          | text / timestamptz | Traçabilité                                                                                |

## Schéma `mart`

### `mart.fact_marches` : une ligne par marché (dernière version)

| Colonne                                                                         | Type         | Description                                                    |
| ------------------------------------------------------------------------------- | ------------ | -------------------------------------------------------------- |
| `marche_key`                                                                    | bigint       | Clé technique                                                  |
| `uid`                                                                           | text         | Identifiant du marché (unique)                                 |
| `marche_id`                                                                     | text         | Identifiant acheteur                                           |
| `source_row_id`                                                                 | bigint       | Ligne de `staging.marches` retenue                             |
| `acheteur_key`, `fournisseur_principal_key`, `cpv_key`, `date_notification_key` | bigint / int | Clés vers les dimensions                                       |
| `date_publication`                                                              | date         | Date de publication des données                                |
| `nature`                                                                        | text         | Nature normalisée (Marché, Accord-cadre, Marché subséquent...) |
| `type_marche`, `procedure`, `objet`                                             | text         | Type, procédure, objet                                         |
| `duree_mois`, `offres_recues`                                                   | integer      | Durée, nombre d'offres                                         |
| `montant`                                                                       | numeric      | Montant brut (maximum des lignes du marché)                    |
| `montant_anomalie`                                                              | text         | Drapeau de la source (`suspect`, `aberrant`)                   |
| `montant_valide`                                                                | boolean      | `true` si un montant exploitable existe                        |
| `montant_exploitable`                                                           | numeric      | Montant > 0, <= 1 milliard €, non signalé par la source        |
| `est_accord_cadre`                                                              | boolean      | `true` pour les accords-cadres                                 |
| `montant_engage`                                                                | numeric      | `montant_exploitable` hors accords-cadres (KPI principal)      |
| `nb_titulaires`                                                                 | bigint       | Nombre de titulaires du marché                                 |
| `nb_anomalies`                                                                  | bigint       | Anomalies de qualité sur la ligne retenue                      |

### Dimensions

| Table                       | Colonnes                                                                                                                                                                                                                  |
| --------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `dim_acheteur`              | `acheteur_key`, `acheteur_id`, `acheteur_nom`, `acheteur_categorie`, `acheteur_commune_nom`, `acheteur_departement_code`, `acheteur_departement_nom`, `acheteur_region_nom`                                               |
| `dim_fournisseur`           | `fournisseur_key`, `titulaire_id`, `titulaire_type_id` (SIRET, TVA, HORS_UE, INCONNU...), `siren`, `titulaire_nom`, `titulaire_categorie`, `titulaire_activite_code`, `titulaire_departement_nom`, `titulaire_region_nom` |
| `dim_cpv`                   | `cpv_key`, `cpv_code`, `cpv_division` (2 chiffres), `cpv_groupe` (3 chiffres)                                                                                                                                             |
| `dim_date`                  | `date_key` (AAAAMMJJ), `date`, `annee`, `trimestre`, `mois`, `nom_mois`, `annee_mois`, `jour_semaine`                                                                                                                     |
| `bridge_marche_fournisseur` | `marche_key`, `fournisseur_key` : tous les titulaires de chaque marché                                                                                                                                                    |

## Schéma `dq`

| Objet              | Description                                                                        |
| ------------------ | ---------------------------------------------------------------------------------- |
| `dq.rules`         | Catalogue des 12 règles (code, nom, dimension, sévérité, description)              |
| `dq.anomalies`     | Une ligne par écart : `rule_code`, `row_id`, `column_name`, `value`, `detected_at` |
| `dq.v_synthese`    | Vue : nombre d'anomalies et pourcentage par règle                                  |
| `dq.pipeline_runs` | Historique des exécutions : étape, statut, durée, message                          |
