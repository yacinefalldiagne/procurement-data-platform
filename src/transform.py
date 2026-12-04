import logging
import os
import time
from pathlib import Path

from dotenv import load_dotenv
from sqlalchemy import create_engine

load_dotenv()
logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("transform")

SQL_DIR = Path("sql/transform")


def run_sql_files(sql_dir: Path = SQL_DIR) -> None:
    engine = create_engine(os.getenv("DB_URL"))
    conn = engine.raw_connection()
    try:
        cur = conn.cursor()
        for path in sorted(sql_dir.glob("*.sql")):
            log.info("Exécution de %s ...", path.name)
            start = time.time()
            cur.execute(path.read_text(encoding="utf-8"))
            conn.commit()
            log.info("%s terminé en %.0f s", path.name, time.time() - start)
    finally:
        conn.close()


if __name__ == "__main__":
    run_sql_files()