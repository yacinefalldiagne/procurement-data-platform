import os
from dotenv import load_dotenv
from sqlalchemy import create_engine, text

load_dotenv()
engine = create_engine(os.getenv("DB_URL"))

with engine.connect() as conn:
    schemas = conn.execute(text(
        "SELECT schema_name FROM information_schema.schemata "
        "WHERE schema_name IN ('raw','staging','mart','dq') ORDER BY 1"
    )).fetchall()
    print("Connexion OK. Schémas :", [s[0] for s in schemas])