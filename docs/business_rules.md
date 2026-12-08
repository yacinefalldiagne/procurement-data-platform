# Règles métiers

## Grain et version retenue
- `fact_marches` contient **une ligne par marché** (`uid`).
- Un marché a plusieurs versions (`modification_id` 0, 1, 2...). Seules les lignes `donnees_actuelles = true` sont retenues, puis la version la plus élevée.
- Un marché peut avoir plusieurs titulaires : le montant est répété sur chaque ligne (constaté sur 99,8 % des marchés à plusieurs titulaires). On ne l'additionne donc jamais ligne par ligne.

## Exclusions du `mart`
- Lignes dont `donnees_actuelles` n'est pas `true` (anciennes versions et lignes sans information).
- Lignes sans `uid`.
- Date de notification absente, antérieure au 01/01/2000 ou postérieure à la date du jour.
- Contrats de concession (régime juridique différent des marchés).
- Les doublons exacts sont absorbés par le choix d'une seule ligne par `uid`.

## Montants
| Champ | Règle |
|---|---|
| `montant` | Maximum des montants bruts du marché |
| `montant_exploitable` | Maximum des montants du marché qui sont > 0, <= 1 milliard d'euros et sans drapeau `montant_anomalie` ; sinon `NULL` |
| `montant_engage` | `montant_exploitable` hors accords-cadres : KPI principal du dashboard |
| Plafonds d'accords-cadres | `montant_exploitable` des accords-cadres, à présenter séparément |

- La valeur **9 999 999 999** est un montant « bouchon » saisi quand le montant est inconnu ; elle est exclue par le seuil d'un milliard.
- Le montant d'un accord-cadre est généralement un plafond maximal et non une dépense. Cette hypothèse reste à confirmer dans la documentation de la source.
- Le montant couvre la durée entière du marché : le KPI s'appelle **montant notifié**, pas « dépenses ».

## Normalisations
- `nature` : regroupement des écritures en majuscules ou sans accent (`MARCHE` = `Marché`, `ACCORD-CADRE` = `Accord-cadre`...).
- Type d'identifiant du titulaire : `Siret` / `siret` = `SIRET` ; `TVA_INTRACOMMUNAUTAIRE` = `TVA` ; `HORS_UE` / `HORS-UE` / `HORS UE` = `HORS_UE`.
- Identifiant titulaire vide ou en `XXXX...` : `INCONNU`.
- `code_cpv` : 8 premiers caractères ; `INCONNU` si vide.

## Fournisseur principal
`fournisseur_principal_key` est le titulaire de la ligne retenue (version la plus récente, puis plus petit `row_id`). Le choix est arbitraire pour les marchés à plusieurs titulaires. La table `bridge_marche_fournisseur` liste tous les titulaires.

## Période d'analyse
- Avant 2018, les données sont quasi inexistantes ; 2018 est partielle. Le dashboard est filtré sur **2019 et après**.
- L'année en cours est incomplète.
- L'augmentation des montants en 2024 coïncide avec le changement de mode de publication des acheteurs (1er janvier 2024). C'est une hypothèse : elle ne prouve pas une hausse réelle des achats.