# Procurement Data Platform

Pipeline de données de bout en bout sur les **marchés publics français** (DECP) : ingestion automatisée, contrôles de qualité, modélisation en étoile et dashboard Power BI.

## Ce que fait le projet

- Télécharge chaque jour le fichier consolidé des DECP (data.gouv.fr, format parquet) et le charge dans PostgreSQL (environ 3,4 M de lignes).
- Organise les données en trois couches : `raw` (brut), `staging` (typé et nettoyé), `mart` (modèle en étoile).
- Applique 12 règles de qualité et trace chaque écart dans `dq.anomalies`, sans supprimer de données.
- Alimente un dashboard Power BI de suivi des achats et de qualité des données.

## Architecture

```mermaid
flowchart LR
    A[data.gouv.fr: DECP consolidées] -->|Python| B[(raw)]
    B -->|SQL| C[(staging)]
    C -->|SQL| D[(dq)]
    C -->|SQL| E[(mart)]
    D --> E
    E --> F[Power BI]
    D --> F
```

## Stack

Python (pandas, pyarrow, SQLAlchemy, psycopg2) · SQL · PostgreSQL 16 · Docker · Power BI (DAX) · Git

## Démarrage rapide (Windows PowerShell)

```powershell
docker compose up -d
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
```

Crée un fichier `.env` à la racine :

```
DB_URL=postgresql+psycopg2://procurement:procurement@localhost:5432/procurement
```

Puis lance le pipeline complet :

```powershell
python src/run_pipeline.py                      # complet (utilise data/decp.parquet s'il existe)
python src/run_pipeline.py --refresh            # retélécharge les données du jour
python src/run_pipeline.py --from-step mart     # reprend à une étape
```

## Structure du dépôt

```
src/      ingest.py, transform.py, quality.py, build_mart.py, run_pipeline.py
sql/      transform/ (staging), quality/ (règles), mart/ (modèle en étoile)
docs/     dictionnaire de données, règles métiers, règles qualité, flux
powerbi/  mesures DAX et captures du dashboard
```

## Dashboard

Page 1 : suivi des achats (montant notifié, nombre de marchés, courbe mensuelle, top acheteurs, répartition par nature et par région).
Page 2 : qualité des données (anomalies par règle, historique du pipeline).

![Suivi des achats](powerbi/page1_suivi_achats.png)
![Qualité des données](powerbi/page2_qualite.png)

## Documentation

- [Dictionnaire de données](docs/data_dictionary.md)
- [Règles métiers](docs/business_rules.md)
- [Règles de qualité](docs/data_quality_rules.md)
- [Flux de données et fonctionnement](docs/pipeline_flow.md)

## Points d'attention

- Le montant d'un marché couvre sa durée entière : le KPI est un **montant notifié**, pas une dépense annuelle.
- Les montants d'accords-cadres sont présentés à part (probablement des plafonds).
- Le dashboard est filtré sur 2019 et après : les années précédentes sont presque vides.
- Le top fournisseurs porte sur le titulaire principal ; la table `bridge_marche_fournisseur` contient les cotraitants.

## Pistes d'amélioration

- Chargement incrémental plutôt qu'un rechargement complet.
- Libellés CPV officiels dans `dim_cpv`.
- Tests automatisés et intégration continue (GitHub Actions).

## Source des données

Données essentielles de la commande publique consolidées (format tabulaire), data.gouv.fr.
