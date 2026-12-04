from pathlib import Path

from transform import run_sql_files

if __name__ == "__main__":
    run_sql_files(Path("sql/quality"))