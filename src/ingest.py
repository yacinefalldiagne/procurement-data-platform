import io
import json
import logging
import os
import sys
from pathlib import Path

import pandas as pd
import pyarrow as pa
import pyarrow.parquet as pq
import requests
from dotenv import load_dotenv
from sqlalchemy import create_engine

load_dotenv()
logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("ingest")

DATASET_API = "https://www.data.gouv.fr/api/1/datasets/608c055b35eb4e6ee20eb325/"
DATA_DIR = Path("data")
PARQUET_FILE = DATA_DIR / "decp.parquet"
TABLE = "raw.decp"
BATCH_SIZE = 50_000


def find_parquet_url() -> str:
    """Interroge l'API data.gouv.fr et retourne l'URL du plus gros fichier parquet."""
    resp = requests.get(DATASET_API, timeout=60)
    resp.raise_for_status()
    candidates = [
        r for r in resp.json()["resources"]
        if (r.get("format") or "").lower() == "parquet" and r.get("filesize")
    ]
    if not candidates:
        raise RuntimeError(
            "Aucun fichier parquet trouvé via l'API. Télécharge-le à la main "
            f"depuis la page du jeu de données et place-le dans {PARQUET_FILE}"
        )
    best = max(candidates, key=lambda r: r["filesize"])
    log.info("Ressource choisie : %s (%.0f Mo)", best.get("title"), best["filesize"] / 1e6)
    return best["url"]


  
def download(url: str, force: bool = False) -> None:
    DATA_DIR.mkdir(exist_ok=True)
    if PARQUET_FILE.exists() and not force:
        log.info("Fichier déjà présent, téléchargement ignoré (--force pour forcer).")
        return

    part = PARQUET_FILE.with_suffix(".parquet.part")
    if force and part.exists():
        part.unlink()

    for attempt in range(1, MAX_RETRIES + 1):
        done = part.stat().st_size if part.exists() else 0
        headers = {"Range": f"bytes={done}-"} if done else {}
        log.info("Tentative %d/%d (déjà %.0f Mo)", attempt, MAX_RETRIES, done / 1e6)
        try:
            with requests.get(url, stream=True, headers=headers, timeout=(30, 60)) as r:
                if r.status_code == 416:  # fichier déjà complet
                    break
                r.raise_for_status()
                # 206 = le serveur reprend où on s'est arrêté, sinon on repart de zéro
                mode = "ab" if r.status_code == 206 else "wb"
                with open(part, mode) as f:
                    for chunk in r.iter_content(chunk_size=1024 * 1024):
                        f.write(chunk)
            break
        except requests.exceptions.RequestException as e:
            log.warning("Téléchargement interrompu : %s", type(e).__name__)
            time.sleep(5)
    else:
        raise RuntimeError(
            "Échec du téléchargement après plusieurs tentatives. "
            f"Télécharge le fichier à la main et place-le dans {PARQUET_FILE}"
        )

    part.replace(PARQUET_FILE)
    try:
        pq.ParquetFile(PARQUET_FILE)  # vérifie que le fichier n'est pas corrompu
    except Exception:
        PARQUET_FILE.unlink()
        raise RuntimeError("Fichier parquet corrompu, relance le script.")
    log.info("Téléchargé : %.0f Mo", PARQUET_FILE.stat().st_size / 1e6)

def batch_to_dataframe(batch: pa.RecordBatch) -> pd.DataFrame:
    """Convertit un lot en DataFrame 100 % texte (les colonnes imbriquées deviennent du JSON)."""
    cols = {}
    for name, arr in zip(batch.schema.names, batch.columns):
        if pa.types.is_nested(arr.type):
            cols[name] = [
                None if v is None else json.dumps(v, default=str, ensure_ascii=False)
                for v in arr.to_pylist()
            ]
        else:
            cols[name] = arr.cast(pa.string()).to_pandas()
    return pd.DataFrame(cols)


def quote(name: str) -> str:
    return '"' + name.replace('"', '""') + '"'


def load_to_postgres() -> int:
    engine = create_engine(os.getenv("DB_URL"))
    pf = pq.ParquetFile(PARQUET_FILE)
    columns = pf.schema_arrow.names
    log.info("%d lignes, %d colonnes dans le fichier", pf.metadata.num_rows, len(columns))

    col_defs = ", ".join(f"{quote(c)} TEXT" for c in columns)
    col_list = ", ".join(quote(c) for c in columns)

    conn = engine.raw_connection()
    try:
        cur = conn.cursor()
        cur.execute(f"DROP TABLE IF EXISTS {TABLE}")
        cur.execute(f"CREATE TABLE {TABLE} ({col_defs}, _loaded_at TIMESTAMPTZ DEFAULT now())")
        conn.commit()

        total = 0
        for batch in pf.iter_batches(batch_size=BATCH_SIZE):
            df = batch_to_dataframe(batch)
            buf = io.StringIO()
            df.to_csv(buf, index=False, header=False)
            buf.seek(0)
            cur.copy_expert(f"COPY {TABLE} ({col_list}) FROM STDIN WITH (FORMAT csv)", buf)
            conn.commit()
            total += len(df)
            log.info("%d lignes chargées", total)
        return total
    finally:
        conn.close()


    
  

def main(force: bool = False) -> int:
    if PARQUET_FILE.exists() and not force:
        log.info("Fichier local trouvé : %s", PARQUET_FILE)
    else:
        download(find_parquet_url(), force=force)
    n = load_to_postgres()
    log.info("Terminé : %d lignes dans %s", n, TABLE)
    return n


if __name__ == "__main__":
    main(force="--force" in sys.argv)