# Règles de qualité

Chaque règle insère les lignes concernées dans `dq.anomalies` (avec `row_id`, colonne et valeur). **Aucune ligne n'est supprimée** : les écarts sont signalés, l'exclusion se décide dans le `mart`.

| Code | Règle | Dimension | Sévérité | Contrôle |
|---|---|---|---|---|
| R01 | montant_manquant | complétude | moyenne | `montant` vide ou illisible |
| R02 | montant_nul_ou_negatif | validité | haute | `montant <= 0` |
| R03 | montant_aberrant | validité | moyenne | `montant > 1 000 000 000` |
| R04 | date_notification_manquante | complétude | haute | date vide ou illisible |
| R05 | date_notification_incoherente | validité | haute | date < 2000-01-01 ou postérieure à aujourd'hui |
| R06 | publication_avant_notification | cohérence | faible | `date_publication < date_notification` |
| R07 | champ_obligatoire_vide | complétude | haute | `uid`, `acheteur_id`, `objet` ou `code_cpv` vide |
| R08 | siret_invalide | validité | moyenne | SIRET du titulaire qui échoue au contrôle de Luhn (exception La Poste) |
| R09 | doublon_cle | unicité | haute | même `uid`, titulaire, type d'identifiant et `modification_id` |
| R10 | nature_non_normalisee | uniformité | faible | `nature` en majuscules |
| R11 | donnees_actuelles_manquant | complétude | moyenne | `donnees_actuelles` vide |
| R12 | montant_signale_par_la_source | validité | haute | `montant_anomalie` = `suspect` ou `aberrant` |

## Lecture des résultats
- `dq.v_synthese` donne le nombre d'anomalies et leur part par règle.
- Une même ligne peut enfreindre plusieurs règles : le total d'anomalies n'est pas un nombre de lignes défectueuses.
- Les contrôles portent sur `staging.marches`, donc aussi sur les anciennes versions des marchés.
- R08 inclut de faux identifiants (`XXXXXXXXXXXXXXXX`) et de vraies erreurs de saisie de la source.
- R10 est corrigée dans le `mart` ; elle sert à mesurer l'écart de la source.

## Pour ajouter une règle
1. Ajouter une ligne dans l'`INSERT INTO dq.rules` de `sql/quality/01_rules.sql`.
2. Ajouter un `INSERT INTO dq.anomalies ... SELECT '<code>', row_id, ...`.
3. Relancer `python src/run_pipeline.py --from-step qualite`.