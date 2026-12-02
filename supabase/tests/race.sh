#!/usr/bin/env bash
# هجمات التزامن: عشرات الطلبات في نفس اللحظة لتجاوز الحدود
DB=aqari_security_test
PSQL="${PSQL:-sudo -u postgres psql}"
OWNER=c1000000-0000-0000-0000-000000000001
PROP=c2000000-0000-0000-0000-000000000001
RACER=c9000000-0000-0000-0000-000000000009
$PSQL -q -d $DB -c "insert into auth.users (id, phone, phone_confirmed_at) values ('$RACER','+22239999999',now()) on conflict do nothing" >/dev/null 2>&1

as_user() { # $1 = user, $2 = sql
  $PSQL -q -d $DB -v ON_ERROR_STOP=0 >/dev/null 2>&1 <<SQL
set role authenticated; select set_config('request.jwt.claim.sub', '$1', false);
$2
SQL
}

before_docs=$($PSQL -tA -d $DB -c "select count(*) from public.property_documents where property_id='$PROP'")
for i in $(seq 1 25); do as_user $OWNER "insert into public.property_documents (property_id, doc_type, path) values ('$PROP','other','$OWNER/properties/race/$i.jpg');" & done; wait
docs=$($PSQL -tA -d $DB -c "select count(*) from public.property_documents where property_id='$PROP'")

for i in $(seq 1 12); do as_user $RACER "insert into public.identity_verifications (user_id, nni, id_front_path, selfie_path) values (auth.uid(), '99999999$(printf %02d $i)', '$RACER/identity/f$i.jpg', '$RACER/identity/s$i.jpg');" & done; wait
ids=$($PSQL -tA -d $DB -c "select count(*) from public.identity_verifications where user_id='$RACER'")

$PSQL -q -d $DB -c "update public.properties set status='draft' where id='$PROP'" >/dev/null 2>&1
for i in $(seq 1 40); do as_user $OWNER "insert into public.property_media (property_id, kind, path) values ('$PROP','image','$OWNER/$PROP/race-$i.jpg');" & done; wait
media=$($PSQL -tA -d $DB -c "select count(*) from public.property_media where property_id='$PROP'")

verdict() { if [ "$2" -gt "$3" ]; then echo "VULNERABLE ❌"; else echo "SAFE ✅"; fi; }
echo ""
echo "هجمات التزامن (طلبات متوازية في نفس اللحظة):"
echo " D1 وثائق الإعلان (الحد 10): $docs           $(verdict x $docs 10)"
echo " D2 طلبات التوثيق اليومية (الحد 3): $ids    $(verdict x $ids 3)"
echo " D3 صور الإعلان (الحد 25): $media            $(verdict x $media 25)"
