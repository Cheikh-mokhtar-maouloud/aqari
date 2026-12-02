#!/usr/bin/env bash
# يشغّل اختبارات الاختراق على قاعدة PostgreSQL محلية فارغة
# الاستعمال: bash supabase/tests/run.sh   (يتطلب PostgreSQL 15+ و psql)
set -euo pipefail
DIR="$(cd "$(dirname "$0")/.." && pwd)"
DB=aqari_security_test
PSQL="${PSQL:-sudo -u postgres psql}"
$PSQL -q -c "drop database if exists $DB" -c "create database $DB" >/dev/null
$PSQL -q -d $DB -v ON_ERROR_STOP=1 -f "$DIR/tests/supabase_stub.sql" >/dev/null 2>&1 || { echo "فشل تحميل البيئة"; exit 1; }
for f in $(ls "$DIR"/migrations/*.sql | sort); do
  $PSQL -q -d $DB -v ON_ERROR_STOP=1 -f "$f" >/dev/null 2>&1 || { echo "فشل تطبيق $f"; $PSQL -q -d $DB -v ON_ERROR_STOP=1 -f "$f"; exit 1; }
done
$PSQL -d $DB -f "$DIR/tests/attacks.sql" 2>&1 | grep -v -E '^(set_config|-+|\(1 row\)|DO|SELECT [0-9]+|UPDATE|INSERT|CREATE|GRANT|SET|RESET)?$' | grep -v -E '^ *(set_config|00000000|check) *$' | grep -v '^ *$' | grep -v -E '^ +[0-9a-f-]{36}$'
$PSQL -d $DB -f "$DIR/tests/attacks2.sql" 2>&1 | grep -v -E '^(set_config|-+|\(1 row\)|DO|SELECT [0-9]+|UPDATE|INSERT|CREATE|GRANT|SET|RESET)?$' | grep -v -E '^ *(set_config|00000000|check2|ok2) *$' | grep -v '^ *$' | grep -v -E '^ +[0-9a-f-]{36}$'
$PSQL -d $DB -f "$DIR/tests/attacks3.sql" 2>&1 | grep -v -E '^(set_config|-+|\(1 row\)|DO|SELECT [0-9]+|UPDATE|INSERT|CREATE|GRANT|SET|RESET)?$' | grep -v -E '^ *(set_config|00000000|check3|ok3) *$' | grep -v '^ *$' | grep -v -E '^ +[0-9a-f-]{36}$'
PSQL="$PSQL" bash "$DIR/tests/race.sh"
