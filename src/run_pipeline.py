import argparse
import logging
import os
import time
from pathlib import Path

from dotenv import load_dotenv
from sqlalchemy import create_engine, text

from ingest import main as ingest_main
from transform import run_sql_files

load_dotenv()
Path("logs").mkdir(exist_ok=True)
# force=True : remplace la configuration posée par les autres modules à l'import
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s",
    handlers=[logging.StreamHandler(), logging.FileHandler("logs/pipeline.log", encoding="utf-8")],
    force=True,
)
log = logging.getLogger("pipeline")

STEPS = [
    ("ingestion", lambda args: ingest_main(force=args.refresh)),
    ("staging",   lambda args: run_sql_files(Path("sql/transform"))),
    ("qualite",   lambda args: run_sql_files(Path("sql/quality"))),
    ("mart",      lambda args: run_sql_files(Path("sql/mart"))),
]

engine = create_engine(os.getenv("DB_URL"))


def init_log_table() -> None:
    with engine.begin() as conn:
        conn.execute(text("""
            CREATE TABLE IF NOT EXISTS dq.pipeline_runs (
                run_id     bigserial PRIMARY KEY,
                run_ts     timestamptz NOT NULL DEFAULT now(),
                step       text NOT NULL,
                status     text NOT NULL,
                duration_s numeric,
                message    text
            )
        """))


def record(step: str, status: str, duration: float, message: str = "") -> None:
    with engine.begin() as conn:
        conn.execute(
            text("INSERT INTO dq.pipeline_runs (step, status, duration_s, message) "
                 "VALUES (:s, :st, :d, :m)"),
            {"s": step, "st": status, "d": round(duration, 1), "m": message[:500]},
        )


def final_checks() -> None:
    """Contrôles de cohérence après la construction du mart."""
    with engine.connect() as conn:
        fact = conn.execute(text("SELECT count(*) FROM mart.fact_marches")).scalar()
        expected = conn.execute(text("""
            SELECT count(DISTINCT uid) FROM staging.marches
            WHERE donnees_actuelles
              AND date_notification BETWEEN DATE '2000-01-01' AND CURRENT_DATE
              AND (nature IS NULL OR upper(nature) NOT LIKE 'CONCESSION%')
        """)).scalar()
    if fact == 0:
        raise RuntimeError("fact_marches est vide")
    if fact != expected:
        raise RuntimeError(f"Incohérence : {fact} marchés dans le mart, {expected} attendus")
    log.info("Contrôle final OK : %d marchés dans fact_marches", fact)


def main() -> None:
    parser = argparse.ArgumentParser(description="Pipeline DECP")
    parser.add_argument("--refresh", action="store_true",
                        help="retélécharge le fichier DECP depuis data.gouv.fr")
    parser.add_argument("--from-step", choices=[s for s, _ in STEPS], default="ingestion",
                        help="reprend le pipeline à partir de cette étape")
    args = parser.parse_args()

    init_log_table()
    names = [s for s, _ in STEPS]
    to_run = STEPS[names.index(args.from_step):]

    start_all = time.time()
    log.info("=== Démarrage du pipeline (%s) ===", ", ".join(s for s, _ in to_run))
    for name, func in to_run:
        log.info("--- Étape : %s ---", name)
        t0 = time.time()
        try:
            func(args)
        except Exception as e:
            record(name, "ECHEC", time.time() - t0, f"{type(e).__name__}: {e}")
            log.exception("Échec à l'étape %s", name)
            raise SystemExit(1)
        record(name, "OK", time.time() - t0)
        log.info("Étape %s terminée en %.0f s", name, time.time() - t0)

    try:
        final_checks()
        record("controle_final", "OK", 0)
    except Exception as e:
        record("controle_final", "ECHEC", 0, str(e))
        log.error("Contrôle final en échec : %s", e)
        raise SystemExit(1)

    log.info("=== Pipeline terminé en %.0f s ===", time.time() - start_all)


if __name__ == "__main__":
    main()