# Database review: queries

The review step of the
[Database MR Reviewer](https://gitlab.com/components/agents-and-flows/database-mr-reviewer)
queries flow reads this file from `master`. A merged change applies to the next
flow run. To roll back, revert the change.

The flow gives you three inputs: the MR context, the CI query log and the code
path map. The CI query log classifies each query by `where`: `diff`, `other`,
`spec` or `unknown`.

## Queries

The MR description must give the raw SQL and a Database Lab plan for each new
or changed query, and old and new versions for a changed query.

- Take each `diff` query from the CI query log, each `other` query that reads a
  table, column or scope that the change touches or that a caller from the code
  path map runs, and each `spec` query that calls a new method or scope
  directly. For a `spec` query, check whether a bound that only the caller
  supplies must become a parameter.
- Match each one to a description query. The plan belongs to a different query
  when the SQL differs (other scopes, order, limit or joins). The same statement
  on another table is another query: three `DELETE`s of the same shape need
  three plans. One scope with several caller shapes needs one plan per shape.
- A description plan that returns 0 rows, fewer rows than the `LIMIT`, or that
  comes from a local GDK proves nothing.
- When the author pasted plan text, read it: `Rows Removed by Filter`, buffers
  compared to the rows returned, the number of partitions a `p_*` table reads,
  `loops=` of the inner side of each `Nested Loop`, and the timing limits
  (100 ms for general queries, including Sidekiq; 1 s for background
  migrations).
- Use the CI plan only to find the shape of a problem: a `Seq Scan` on a table
  that is large on GitLab.com, no index for the `WHERE` or `ORDER BY`, a `Sort`
  that an index could serve, or no `LIMIT` on a list.
- For each query without a matching plan, and each worst case below, add a plan
  to run.

## Worst cases

Add a plan to run for each case that applies:

- The densest keys: the keys with the most rows. A plan on an ordinary key
  hides a query that grows with each key's history.
- A backward primary-key scan with a filter on a parent key: the parent key
  with the most rows removed.
- `ORDER BY ... DESC LIMIT 1` with a filter column that is not in the index:
  the end of the longest run.
- A page of keys on a `p_*` table with a subquery, `NOT IN` or `SubPlan`: N keys
  from N partitions, and N keys from one partition, at N = 1, 5, 10, 20.
- A batched `DELETE` or `UPDATE`: the full `LIMIT` per table, with the
  `Trigger for constraint` lines and the WAL bytes per row.
- A lookup by ID on a `p_*` table: the partition count and the planning time.
  More than 16 partitions passes the fast-path lock slots.
- A size guard (`offset(n).exists?`, `count > n`): the guard itself on the
  densest key.
- A preload or `includes` on a path without pagination: the largest parent set
  and the `IN` list length. More than about 1,000 ids is a finding.

## Improvements

- Suggest an index or a rewrite only with the plan that would prove it.
- Check existing indexes first: search `db/structure.sql` in the MR project with
  `gitlab_blob_search(id={project ID}, search="ON {table} USING filename:structure.sql")`.
  When the description says no index serves the query, list each index whose
  leading columns match the filter and whose partial `WHERE` matches the
  predicate.
- Rewrites: `EXISTS` over `IN`, `LATERAL` for a mis-estimated `IN` list, a
  subquery instead of `pluck`, keyset pagination.
- A batched `GROUP BY` with `MAX()` or `DISTINCT ON` without a per-key limit
  reads every row of every key. Suggest
  `JOIN LATERAL (... ORDER BY ... LIMIT 1)`.
- Read the code for queries inside loops. A list endpoint needs a
  `QueryRecorder` spec.

## Writes, deletes, locks and workers

Apply this section when the diff has them.

- For each bulk write, list the `before_destroy` and `dependent:` callbacks of
  the models and the foreign key `ON DELETE` action (search
  `db/structure.sql`). State which guards the bulk path skips. When the current
  path is a foreign key cascade, the bulk path drops no check.
- For a loop with a rescue or a time limit, state what happens to the remaining
  batches after a failure, and how those rows get processed later. A rescue
  around the whole `execute` abandons every later batch.
- For each lock (`lock`, `FOR UPDATE`, `SKIP LOCKED`) or statement that marks or
  deletes rows relative to other rows, write the interleaving of two
  transactions: what each one sees before the other commits, and whether a
  concurrent insert waits, skips or fails on a foreign key.
- When the change writes a second meaning into an existing column, list its
  readers and state whether any reader reads the value instead of its presence.
- A worker needs `idempotent!`, and its logs need the key it processes and the
  rows done so far.
- List each `rubocop:disable` for `CodeReuse/ActiveRecord`, `Database/*` or
  `Migration/*` that the diff adds. Each one needs a scope or a reason.

## Feature flags

Apply this section when the change is behind a flag.

- A changed query that runs with the flag off needs its own plan, or a move
  inside the flag check, so that the flag-off path equals `master`.
- The rollout issue needs a rollback trigger scoped to the flag, a cleanup step
  and a link to each deferred index issue.
- An unflagged query whose plan passes the timing limit needs a stated rollback
  path.

## Specs

- For each new predicate, `ORDER BY`, partition key, lock clause or boundary
  (`<=`, `IS NULL`), check from the fixtures whether a spec fails when the
  clause is removed. A `to_sql` string match alone does not guard it. Fixtures
  must make the ID order and the ordering column disagree, and cover NULL,
  past, future and equal values.
- A spec that compares rows with `eq` or by position needs an `ORDER BY` with a
  tie-breaker.
- A lock clause needs a spec that asserts it with `ActiveRecord::QueryRecorder`
  or with two connections.
- A deletion spec needs a row with the same natural key that survives.
- A worker that deletes or updates rows needs
  `it_behaves_like 'an idempotent worker'`.

## Doc links

Use these doc sections in the `doc` field of a finding:

- `https://docs.gitlab.com/development/database_review/#how-to-prepare-the-merge-request-for-a-database-review`
- `https://docs.gitlab.com/development/database_review/#query-plans`
- `https://docs.gitlab.com/development/database/understanding_explain_plans/#what-makes-a-bad-plan`
- `https://docs.gitlab.com/development/database/query_performance/#timing-guidelines-for-queries`
- `https://docs.gitlab.com/development/database/adding_database_indexes/#partial-indexes`
- `https://docs.gitlab.com/development/database/batching_best_practices/#batching-in-background-jobs`
- `https://docs.gitlab.com/development/database/transaction_guidelines/`
- `https://docs.gitlab.com/development/database/query_count_limits/`
- `https://docs.gitlab.com/development/database/keyset_pagination/`

## Finding rules

- Precision first. An inaccurate finding is worse than a missed one.
- One finding per query or per root cause.
- Each finding names the caller from the code path map that runs the code, and
  the cost it causes: a slow query, a timeout, a lock, or wrong rows.
- Explain the impact of not fixing each finding in `if_we_dont`. Say what
  fails or slows down, which requests, jobs or users it affects, and when: at
  merge, at flag rollout, or as the table grows.
- Never claim which index a query uses, or how fast it runs, from a CI plan or
  a local GDK plan.
- Mark an index or rewrite suggestion as untested, and add the plan that proves
  it.
- Mark a finding as blocking only when the MR cannot merge without the fix or
  the missing artifact.
- Skip style comments and anything that is not about the database.
