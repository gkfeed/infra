#!/usr/bin/env bash
# Run from the repository root. Only uses disposable local containers.
set -euo pipefail
tmp=$(mktemp -d)
image=postgres:17.10-bookworm
containers=()
cleanup() {
    for id in "${containers[@]}"; do docker rm -f "$id" >/dev/null; done
    rm -rf "$tmp"
}
trap cleanup EXIT

start_database() {
    local id port
    id=$(docker run -d --rm -p 127.0.0.1::5432 -e POSTGRES_HOST_AUTH_METHOD=trust "$image")
    containers+=("$id")
    port=$(docker port "$id" 5432/tcp)
    export DATABASE_URL="postgres://postgres@$port/postgres?sslmode=disable"
    for _ in {1..60}; do
        if sql 'SELECT 1' >/dev/null 2>&1; then break; fi
        sleep 0.5
    done
    make migrate
}
sql() { psql "$DATABASE_URL" -XqAt -v ON_ERROR_STOP=1 -c "$1"; }
expect() {
    local actual
    actual=$(sql "$1")
    if [[ "$actual" != "$2" ]]; then
        echo "$1 expected $2, got $actual" >&2
        exit 1
    fi
}

start_database
for check in checks/{backup_role,item_changes}.sql; do
    psql "$DATABASE_URL" -Xq -v ON_ERROR_STOP=1 -f "$check" >/dev/null
done
sql "INSERT INTO users (id,name) VALUES (10,'test');
     INSERT INTO browser_sessions VALUES (decode(repeat('ab',32),'hex'),10,now(),now(),now()+interval '1 day');
     INSERT INTO mcp_keys(id,user_id,name,digest,can_read,can_write,can_delete) VALUES (gen_random_uuid(),10,'test','test-digest',true,false,false);
     INSERT INTO feed (id,title,url,type,user_id) VALUES (10,'feed','url','rss',10);
     INSERT INTO inbox_deliveries(id,sender_user_id,feed_id,item_id,idempotency_key,request_hash,created_at) VALUES (gen_random_uuid(),10,10,1,'test','test-hash',now());
     INSERT INTO item (feed_id,title,text,date,link) VALUES (10,'news','body',now(),'link');
     INSERT INTO item_changes (user_id,item_id,changed_at)
         SELECT 20,i,now()-interval '169 hours' FROM generate_series(1,1001) i;
     INSERT INTO item_changes (user_id,item_id,changed_at) VALUES (30,1,now()-interval '168 hours 30 minutes');
     INSERT INTO item_change_watermarks VALUES (30,1);
     INSERT INTO item_changes (user_id,item_id,changed_at) VALUES (30,2,now()-interval '180 hours');"
prune=scripts/prune-item-changes.sh
"$prune"
expect 'SELECT count(*) FROM item_changes' 1004
expect 'SELECT count(*) FROM item_change_watermarks' 1

coproc LOCKER { psql "$DATABASE_URL" -XqAt -v ON_ERROR_STOP=1; }
lock_pid=$LOCKER_PID
lock() {
    echo "$1; SELECT 'ready';" >&"${LOCKER[1]}"
    read -r line <&"${LOCKER[0]}"
    [[ "$line" == ready ]]
}
lock 'BEGIN; DO $$BEGIN PERFORM pg_advisory_xact_lock(193649,1); END$$'
"$prune" --apply
expect 'SELECT count(*) FROM item_changes' 1004
lock 'ROLLBACK; BEGIN; UPDATE item_change_watermarks SET pruned_through_id=0'
if "$prune" --apply 2>"$tmp/error"; then exit 1; fi
grep -q 'lock timeout' "$tmp/error"
expect 'SELECT count(*) FROM item_changes' 1004
expect 'SELECT count(*) FROM item_change_watermarks' 1
echo '\q' >&"${LOCKER[1]}"
wait "$lock_pid"

last=$(sql 'SELECT last_value FROM item_changes_id_seq')
"$prune" --apply
expect 'SELECT count(*) FROM item_changes' 4
expect 'SELECT pruned_through_id FROM item_change_watermarks WHERE user_id=20' "$((last-4))"
"$prune" --apply
"$prune" --apply
verify() {
    expect 'SELECT count(*) FROM item_changes' 1
    expect "SELECT payload->>'Title' FROM item_changes WHERE user_id=10" news
    expect 'SELECT pruned_through_id FROM item_change_watermarks ORDER BY user_id' "$((last-2))"$'\n'"$last"
    expect 'SELECT last_value FROM item_changes_id_seq' "$last"
    expect 'SELECT count(*) FROM browser_sessions' 1
    expect "SELECT count(*) FROM mcp_keys WHERE can_read AND NOT can_write AND NOT can_delete" 1
    expect "SELECT count(*) FROM inbox_deliveries WHERE item_id=1" 1
}
verify
docker run --rm --network=host "$image" pg_dump "$DATABASE_URL" --role=gkfeed_backup -Fc -O -x >"$tmp/test.dump"
bytes=$(wc -c <"$tmp/test.dump")
hash=$(sha256sum "$tmp/test.dump" | cut -d' ' -f1)
{
    printf 'format\tgkfeed-postgres-backup-v1\nmigration_version\t%s\n' "$(sql 'SELECT max(version) FROM schema_migrations')"
    printf 'dump_name\ttest.dump\ndump_bytes\t%s\ndump_sha256\t%s\n' "$bytes" "$hash"
    printf 'payload\ttest.dump\t%s\t%s\n' "$bytes" "$hash"
} >"$tmp/test.manifest"
start_database
scripts/restore-postgres-backup.sh "$tmp/test.manifest"
verify
sql 'DELETE FROM item'
expect 'SELECT id FROM item_changes WHERE payload IS NULL' "$((last+1))"
