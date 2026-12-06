"""One-time official extension setup; no observational data is transformed."""

from pathlib import Path
import duckdb

root = Path(__file__).resolve().parents[1]
cache = root / ".duckdb_extensions"
cache.mkdir(exist_ok=True)
with duckdb.connect(config={"extension_directory": str(cache)}) as connection:
    connection.execute("INSTALL excel FROM 'https://extensions.duckdb.org';")
    connection.execute("LOAD excel;")
    print("DuckDB", duckdb.__version__)
    print(
        connection.execute(
            "SELECT extension_name, extension_version, installed_from "
            "FROM duckdb_extensions() WHERE extension_name = 'excel'"
        ).fetchone()
    )
