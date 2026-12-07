# Procurement Data Platform

Pipeline de données de bout en bout sur les marchés publics français (DECP) :
ingestion automatisée, contrôles de qualité, modélisation et restitution Power BI.

## Objectif

Centraliser des données publiques d'achats dans PostgreSQL, vérifier leur qualité,
signaler les écarts et préparer un dataset pour un tableau de bord de suivi des achats.

## Stack

Python (pandas, SQLAlchemy) · SQL · PostgreSQL 16 · Docker · Power BI · Git

## Architecture

    Source DECP (data.gouv.fr)
            │
            ▼
      raw  (données brutes)
            │
            ▼
      staging  (nettoyage, typage)
            │
            ▼
      mart  (modèle en étoile)  ───►  Power BI
            │
      dq  (anomalies qualité)

## Démarrage rapide

    docker compose up -d
    python -m venv .venv
    .venv\Scripts\activate
    pip install -r requirements.txt
    python src/test_connection.py

## Structure du dépôt

    src/       scripts Python (ingestion, transformation, qualité)
    sql/       schémas, modèle en étoile, règles qualité
    docs/      dictionnaire de données, règles métiers
    powerbi/   mesures DAX, captures du dashboard

## Avancement

- [x] Environnement : PostgreSQL (Docker), schémas raw / staging / mart / dq
- [x] Ingestion des données DECP
- [x] Transformation et modèle en étoile
- [x] Contrôles qualité
- [x] Automatisation
- [x] Dashboard Power BI
- [x] Documentation complète
