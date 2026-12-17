-- migrate:up

CREATE TABLE public.item_change_watermarks (
    user_id INTEGER PRIMARY KEY,
    pruned_through_id BIGINT NOT NULL
);

GRANT SELECT ON public.item_change_watermarks TO gkfeed_api, gkfeed_backup;

-- migrate:down
