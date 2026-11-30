-- migrate:up

CREATE TABLE public.steam_wishlist_state (
    feed_id INTEGER PRIMARY KEY REFERENCES public.feed (id) ON DELETE CASCADE,
    observed_at TIMESTAMPTZ,
    games JSONB NOT NULL
);

GRANT SELECT, INSERT, UPDATE ON public.steam_wishlist_state TO gkfeed_parser;
GRANT SELECT ON public.steam_wishlist_state TO gkfeed_backup;

-- migrate:down

