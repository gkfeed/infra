-- migrate:up
GRANT UPDATE (url, title) ON public.feed TO gkfeed_api;

-- migrate:down
