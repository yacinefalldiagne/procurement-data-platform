# Flux de données

```mermaid
flowchart LR
    A[data.gouv.fr: DECP consolidées, parquet] -->|ingest.py| B[(raw.decp)]
    B -->|sql/transform/01_staging.sql| C[(staging.marches)]
    C -->|sql/quality/01_rules.sql| D[(dq.anomalies et dq.v_synthese)]
    C -->|sql/mart/01_mart.sql| E[(mart: modèle en étoile)]
    D --> E
    E --> F[Power BI]
    D --> F
```

## Étapes (`python src/run_pipeline.py`)

| Étape          | Rôle                                                                                                                 | Durée constatée   |
| -------------- | -------------------------------------------------------------------------------------------------------------------- | ----------------- |
| ingestion      | Télécharge le parquet (reprise en cas de coupure), le charge dans `raw.decp` par `COPY` et par lots de 50 000 lignes | environ 4-5 min   |
| staging        | Typage sûr (une valeur illisible devient `NULL`), renommage, `row_id`                                                | environ 2,5 min   |
| qualite        | Recalcule les 12 règles et la vue de synthèse                                                                        | environ 2,5 min   |
| mart           | Dimensions, table de faits, table de liaison, clés étrangères                                                        | environ 3 min     |
| controle_final | Le nombre de marchés du `mart` doit égaler celui attendu depuis `staging`                                            | quelques secondes |

## Modèle en étoile

```mermaid
erDiagram
    FACT_MARCHES }o--|| DIM_ACHETEUR : acheteur_key
    FACT_MARCHES }o--|| DIM_FOURNISSEUR : fournisseur_principal_key
    FACT_MARCHES }o--|| DIM_CPV : cpv_key
    FACT_MARCHES }o--|| DIM_DATE : date_notification_key
    FACT_MARCHES ||--o{ BRIDGE_MARCHE_FOURNISSEUR : marche_key
    DIM_FOURNISSEUR ||--o{ BRIDGE_MARCHE_FOURNISSEUR : fournisseur_key
```

## Fonctionnement et reprise

- **Rejouable** : chaque script supprime puis recrée ses objets, donc le résultat est le même à chaque exécution.
- **Reprise** : `--from-step staging|qualite|mart` relance à partir d'une étape sans retélécharger.
- **Traçabilité** : logs dans `logs/pipeline.log`, historique en base dans `dq.pipeline_runs` (les échecs y sont aussi enregistrés).
- **Ordre obligatoire** : ingestion, staging, qualité, puis mart (`row_id` est recréé à chaque reconstruction de staging).
- **Planification** : `run_pipeline.bat` + tâche planifiée Windows (le PC et Docker Desktop doivent être allumés).
