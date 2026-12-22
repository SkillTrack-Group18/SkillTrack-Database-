#!/usr/bin/env bash
# SkillTrack | Group 18 | Database
# Creates a fresh LOCAL database, applies every migration in order (same order Flyway uses),
# runs the schema tests, and optionally loads the dev seed data.
#
#   bash docs/database/apply_local.sh            # fresh DB + migrations + tests
#   bash docs/database/apply_local.sh --seed     # ... and also load demo data
#
# Connection settings come from the standard PostgreSQL variables (defaults shown):
#   PGHOST=localhost  PGPORT=5432  PGUSER=postgres  PGPASSWORD=<your password>
# Database name: DB_NAME (default skilltrack_dev)
#
# WARNING: this DROPS and recreates the database named in DB_NAME.

set -euo pipefail

DB_NAME="${DB_NAME:-skilltrack_dev}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MIGRATIONS="$ROOT/src/main/resources/db/migration"

echo ">> Recreating database '$DB_NAME'"
psql -q -v ON_ERROR_STOP=1 -d postgres -c "DROP DATABASE IF EXISTS \"$DB_NAME\"" -c "CREATE DATABASE \"$DB_NAME\""

echo ">> Applying migrations"
for f in $(ls "$MIGRATIONS"/V*.sql | sort); do
    echo "   $(basename "$f")"
    psql -q -v ON_ERROR_STOP=1 -d "$DB_NAME" -f "$f"
done

echo ">> Running schema tests"
psql -q -v ON_ERROR_STOP=1 -d "$DB_NAME" -f "$ROOT/docs/database/tests/schema_tests.sql" 2>&1 | grep -E "PASS|FAIL|ERROR" || true

if [[ "${1:-}" == "--seed" ]]; then
    echo ">> Loading dev seed data"
    psql -q -v ON_ERROR_STOP=1 -d "$DB_NAME" -f "$ROOT/src/main/resources/db/dev/seed_dev_data.sql"
fi

echo ">> Done. Connect with: psql -d $DB_NAME"
