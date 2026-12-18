# Directory pagination and caching

Apply `supabase/migrations/202612180007_directory_pagination.sql` manually after the earlier migrations, then deploy the updated application. This migration adds functions only; it adds no tables. It has not been executed here.

The company table offers 10, 25, 50, or 100 rows per page. Supabase returns only that page, together with the total matching count. Search, category, country, application status, ownership, contacts, due follow-ups, and sorting apply across all company records before pagination. Search waits 300 milliseconds after typing to avoid a request for every keystroke. Application filters use your latest application for each company, as the directory did previously.

Each signed-in user's browser keeps up to 40 query results in memory. A page is identified by its page number, page size, search, filters, sorting, and date. Revisiting a cached page displays it immediately. Results younger than 60 seconds need no new request; older results refresh in the background when revisited. Identical pending requests share one call. Refresh, record changes, and live notifications invalidate cached results. Signing out discards the user's cache. Private records are not written to local storage.

Dashboard counts, countries, and follow-up summaries come from a separate database summary, so they reflect the full dataset rather than one table page. Applications and contacts load the signed-in user's tracked companies when those modules are opened. Full data is fetched only when needed for explicit exports, backups, imports, or restores. Exporting without a selection includes every matching company across all pages; selections can span pages.

No builds, tests, or migrations were run for this change.
