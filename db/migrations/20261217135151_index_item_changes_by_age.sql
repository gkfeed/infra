-- migrate:up transaction:false

CREATE INDEX CONCURRENTLY item_changes_changed_at_id_idx
    ON public.item_changes (changed_at, id);

-- migrate:down
