-- migrate:up
CREATE TABLE public.mcp_keys (
    id uuid PRIMARY KEY,
    user_id integer NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 80),
    digest text UNIQUE NOT NULL,
    can_read boolean NOT NULL,
    can_write boolean NOT NULL,
    can_delete boolean NOT NULL,
    expires_at timestamptz,
    last_used_at timestamptz,
    CHECK (can_read OR can_write OR can_delete)
);
CREATE INDEX mcp_keys_owner ON public.mcp_keys(user_id);
GRANT SELECT, INSERT, DELETE, UPDATE (can_read, can_write, can_delete, last_used_at)
    ON public.mcp_keys TO gkfeed_api;
-- migrate:down
