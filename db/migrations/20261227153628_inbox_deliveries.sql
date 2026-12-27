-- migrate:up
CREATE TABLE public.inbox_deliveries (
    id UUID PRIMARY KEY,
    sender_user_id INTEGER NOT NULL REFERENCES public.users (id),
    feed_id INTEGER NOT NULL REFERENCES public.feed (id),
    -- No foreign key: the row must outlive a deleted item to answer retries.
    item_id INTEGER NOT NULL UNIQUE,
    note TEXT,
    idempotency_key TEXT NOT NULL,
    request_hash TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL,
    UNIQUE (sender_user_id, idempotency_key)
);
CREATE INDEX inbox_deliveries_feed_id_idx ON public.inbox_deliveries (feed_id);

GRANT SELECT, INSERT ON public.inbox_deliveries TO gkfeed_api;
GRANT SELECT ON public.inbox_deliveries TO gkfeed_backup;
GRANT INSERT ON public.item TO gkfeed_api;
GRANT USAGE ON SEQUENCE public.item_id_seq TO gkfeed_api;
-- migrate:down
