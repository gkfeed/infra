# Parser contract

Parser revision: `0ff1d15ab0317574635dc7062b231a524b4f4cd5`.

| Table | Columns | Parser access | Owner | Keys |
| --- | --- | --- | --- | --- |
| `feed` | `id INTEGER`, `title TEXT`, `url TEXT`, `type TEXT` | Read | API | PK `id` |
| `item` | `id INTEGER`, `feed_id INTEGER`, `title TEXT`, `text TEXT`, `date TIMESTAMPTZ`, `link TEXT` | Read and insert | Shared: Parser creates, API deletes | PK `id`; FK `feed_id -> feed.id ON DELETE CASCADE` |
| `feed_parser` | `feed_id INTEGER`, `valid_for TIMESTAMPTZ` | Read and upsert | Parser | PK/FK `feed_id -> feed.id ON DELETE CASCADE` |
| `item_hash` | `id INTEGER`, `hash TEXT`, nullable `feed_id INTEGER` | Read, insert, and assign hashes to a feed | Parser | PK `id`; FK `feed_id -> feed.id ON DELETE CASCADE`; unique `(feed_id, hash)` |
| `feed_poll_state` | `feed_id INTEGER`, `consecutive_failures INTEGER`, nullable `last_success_at TIMESTAMPTZ` | Read, insert, and update counters | Parser | PK/FK `feed_id -> feed.id ON DELETE CASCADE` |
| `feed_poll_event` | `id INTEGER`, `feed_id INTEGER`, `kind TEXT`, `feed_title TEXT`, `occurred_at TIMESTAMPTZ`, nullable `reason TEXT`, nullable `last_success_at TIMESTAMPTZ` | Read and insert | Parser creates, API reads | PK `id`; FK `feed_id -> feed.id ON DELETE CASCADE`; index `feed_id` |

All columns are non-null except those marked nullable. New hashes include a feed
ID. The parser only reads `feed`; test helpers account for its feed writes.

The parser never deletes items. The API owns item deletion, and deleting a feed
cascades to its items in the database schema. A parser insert for a feed that
has already been deleted must fail its foreign-key check without recreating the
feed or deleting any data.

Migration `20261224083921` adds subscription poll tables for
[parser PR #140](https://github.com/gkfeed/parser/pull/140). The parser needs it
only when `FEED_POLL_NOTIFICATIONS` is enabled. `consecutive_failures` counts
failed polls since the last success. The parser inserts one `failed` event on
the third failure in a row and one `recovered` event on the next success. It
changes the counter and inserts the event in one transaction. `reason` is a
fixed user-safe text, never the raw error.
