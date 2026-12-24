\set ON_ERROR_STOP on
BEGIN;

-- Run on a disposable migrated database. Fixture rows roll back; identity IDs do not.
CREATE FUNCTION pg_temp.expect_sqlstate(statement text, expected text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
    BEGIN
        EXECUTE statement;
    EXCEPTION WHEN OTHERS THEN
        IF SQLSTATE = expected THEN
            RETURN;
        END IF;
        RAISE;
    END;
    RAISE EXCEPTION 'Expected SQLSTATE %: %', expected, statement;
END
$$;

INSERT INTO public.users (name) VALUES ('feed-poll-check') RETURNING id AS user_id \gset
INSERT INTO public.feed (title, url, type, user_id)
VALUES ('poll', 'https://example.invalid/poll', 'rss', :user_id)
RETURNING id AS feed_id \gset

SET LOCAL ROLE gkfeed_parser;
INSERT INTO public.feed_poll_state (feed_id, consecutive_failures) VALUES (:feed_id, 0);
UPDATE public.feed_poll_state SET consecutive_failures = 3, last_success_at = now()
WHERE feed_id = :feed_id;
SELECT * FROM public.feed_poll_state WHERE feed_id = :feed_id;
INSERT INTO public.feed_poll_event (feed_id, kind, feed_title, occurred_at, reason)
VALUES (:feed_id, 'failed', 'poll', now(), 'The source denied access.') RETURNING id;
SELECT pg_temp.expect_sqlstate(
    format('INSERT INTO public.feed_poll_event (feed_id, kind, feed_title, occurred_at)
            VALUES (%s, ''other'', ''poll'', now())', :feed_id), '23514');
SELECT pg_temp.expect_sqlstate('UPDATE public.feed_poll_state SET feed_id = feed_id', '42501');
SELECT pg_temp.expect_sqlstate('DELETE FROM public.feed_poll_state', '42501');
SELECT pg_temp.expect_sqlstate('UPDATE public.feed_poll_event SET kind = kind', '42501');
SELECT pg_temp.expect_sqlstate('DELETE FROM public.feed_poll_event', '42501');

SET LOCAL ROLE gkfeed_api;
SELECT * FROM public.feed_poll_event WHERE feed_id = :feed_id;
SELECT pg_temp.expect_sqlstate('SELECT * FROM public.feed_poll_state', '42501');
SELECT pg_temp.expect_sqlstate('INSERT INTO public.feed_poll_event DEFAULT VALUES', '42501');
SELECT pg_temp.expect_sqlstate('UPDATE public.feed_poll_event SET kind = kind', '42501');
SELECT pg_temp.expect_sqlstate('DELETE FROM public.feed_poll_event', '42501');
-- Feed deletion must remove both tables' rows without direct grants.
DELETE FROM public.feed WHERE id = :feed_id;
RESET ROLE;

DO $$
BEGIN
    IF EXISTS (SELECT FROM public.feed_poll_state)
        OR EXISTS (SELECT FROM public.feed_poll_event) THEN
        RAISE EXCEPTION 'Feed deletion left poll rows';
    END IF;
END
$$;
ROLLBACK;
\echo Feed poll event checks passed.
