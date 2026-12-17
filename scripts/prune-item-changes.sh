#!/bin/sh
set -eu

: "${DATABASE_URL:?set DATABASE_URL to the operator connection}"
case "$#:${1-}" in
    0:|1:--dry-run) apply=false ;;
    1:--apply) apply=true ;;
    *) echo "usage: $0 [--dry-run|--apply]" >&2; exit 2 ;;
esac

# One transaction per invocation.
export PGCONNECT_TIMEOUT=5
exec psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -v apply="$apply" <<'SQL'
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '500ms';
SET LOCAL statement_timeout = '10s';
\if :apply
SELECT pg_try_advisory_xact_lock(193649, 1) AS acquired \gset
\if :acquired
WITH batch AS (
    SELECT id FROM public.item_changes
    WHERE changed_at < transaction_timestamp() - interval '168 hours'
    ORDER BY changed_at, id
    LIMIT 1000 FOR UPDATE
), removed AS (
    DELETE FROM public.item_changes c USING batch
    WHERE c.id = batch.id
    RETURNING c.user_id, c.id
), advanced AS (
    INSERT INTO public.item_change_watermarks AS w (user_id, pruned_through_id)
    SELECT user_id, max(id) FROM removed GROUP BY user_id ORDER BY user_id
    ON CONFLICT (user_id) DO UPDATE
    SET pruned_through_id = greatest(w.pruned_through_id, excluded.pruned_through_id)
    RETURNING user_id
)
SELECT count(*) AS deleted, (SELECT count(*) FROM advanced) AS affected_users
FROM removed;
\else
\echo Skipping batch because another cleanup holds the lock.
\endif
\else
SET TRANSACTION READ ONLY;
SELECT count(*) AS would_delete, count(DISTINCT user_id) AS affected_users,
       min(changed_at) AS oldest
FROM (
    SELECT user_id, changed_at FROM public.item_changes
    WHERE changed_at < transaction_timestamp() - interval '168 hours'
    ORDER BY changed_at, id LIMIT 1000
) batch;
\endif
COMMIT;
SQL
