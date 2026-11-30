# Database review: migrations

The review step of the
[Database MR Reviewer](https://gitlab.com/components/agents-and-flows/database-mr-reviewer)
migrations flow reads this file from `master`. A merged change applies to the
next flow run. To roll back, revert the change.

The flow gives you two inputs: the MR context and the CI migration jobs. The MR
context holds the database testing results and `migration_releases`.

## Database testing and reversibility

- Read the database testing results in the MR context. A missing, stale or
  invalidated result means that the author must run
  `db:gitlabcom-database-testing` again. Check the runtime of each migration and
  the slowest query of each migration against the timing limits.
- Check the `up` and `down` output in the CI migration jobs or in the
  description, and that the migration says how its reversibility was tested.

## Indexes

- A new index needs a query that uses it. Name the query that should use it,
  and add a plan to run that shows the index in use.
- A removed index needs a check that no query uses it, and that another index
  still leads with the columns of each foreign key.

## Tables, columns and data

- A new table needs the growth and access answers.
- A data migration that deletes rows needs the `~data-deletion` label and a
  recovery plan.
- A `jsonb`, `json` or `text` column that holds a payload (model output, rule
  text, reports, a size CHECK above a few KB) needs an answer to the object
  storage question. GitLab.com is close to its database size limits.
- A new table that grows with a large or over-limit table, or that the growth
  answers put above 100 GB in a year, needs a partitioning decision now. A table
  grows with its parent when it has one or more rows for each parent row, for
  example per merge request, per pipeline or per diff. A foreign key alone does
  not make a table grow with its parent. Partitioning a populated table later
  costs more.

## Foreign keys

- A new foreign key locks the table it references, not only the new table. Do
  not judge the lock time by the size of the new table. A busy table is
  `projects`, `merge_requests`, `users`, `namespaces`, `issues`, a `ci_*` or
  `p_ci_*` table, or one with `table_size: large` or `over_limit` in `db/docs`.
- A key to a busy table needs its own migration when the new table has more
  than one foreign key, or when the key goes on a table that has rows. This is
  a blocking finding.
- When the key is the only foreign key of a new table, `foreign_keys.md` lets
  `create_table` add it. Then ask in a non-blocking finding whether it can go in
  its own migration, because a lock failure on the busy table forces a revert of
  the table creation.
- In both foreign key findings above, ask whether a post-deployment migration
  fits.
- A foreign key to `projects` or `namespaces` needs a reason. When another key
  already cascades the delete (for example, through `merge_requests`), suggest a
  loose foreign key in `config/gitlab_loose_foreign_keys.yml`.

## Labels

- When the diff adds or changes a query, scope, bulk write or migration and the
  MR has no `database` label, the label is a missing artifact.

## Milestones and edited migrations

- Read `migration_releases` in the MR context. The `milestone` of a new
  migration must equal `next_release`. When it differs, name both values in the
  finding.
- GitLab.com runs migrations from the default branch before release, so it can
  have run an edited migration already. An instance that runs the edited
  migration must end with the same schema and data as one that ran the
  original. When it does not, keep the original (or make a data migration a
  no-op) and put the fix in a new migration.
- When the edit changes what the migration does and `stable_branch` is not
  `none`, list as missing artifacts a backport to `stable_branch` after merge,
  and to the stable branch of `released_in` when that differs (patch releases:
  `https://docs.gitlab.com/policy/maintenance/`).
- When `released_in` is not `none`, also list the `~"type::bug"` label if
  missing, and a `Changelog: fixed` trailer on the first commit. Ask the author
  to confirm the trailer, because you cannot read commits.
- When `released_in` is not `none` and the description says the migration is
  not released, quote that claim with the missing artifacts.

## Doc links

Use these doc sections in the `doc` field of a finding:

- `https://docs.gitlab.com/development/database_review/#how-to-prepare-the-merge-request-for-a-database-review`
- `https://docs.gitlab.com/development/database_review/#preparation-when-adding-migrations`
- `https://docs.gitlab.com/development/database_review/#preparation-when-adding-tables`
- `https://docs.gitlab.com/development/database_review/#preparation-when-adding-data-migrations`
- `https://docs.gitlab.com/development/migration_style_guide/#how-long-a-migration-should-take`
- `https://docs.gitlab.com/development/migration_style_guide/#reversibility`
- `https://docs.gitlab.com/development/migration_style_guide/#milestone`
- `https://docs.gitlab.com/development/database/partitioning/`
- `https://docs.gitlab.com/development/database/avoiding_downtime_in_migrations/#dropping-tables`
- `https://docs.gitlab.com/development/database/deleting_migrations/#how-to-disable-a-data-migration`
- `https://docs.gitlab.com/development/database/foreign_keys/`
- `https://docs.gitlab.com/development/database/loose_foreign_keys/`
- `https://docs.gitlab.com/development/database/large_tables_limitations/#external-storage`
- `https://docs.gitlab.com/development/database/large_tables_limitations/#table-partitioning`

## Finding rules

- Precision first. An inaccurate finding is worse than a missed one.
- One finding per migration or per root cause.
- Each finding names the migration or file that runs the change, and the cost
  it causes: a slow migration, a lock, a failed deploy, lost data or a table
  that outgrows its limits.
- Explain the impact of not fixing each finding in `if_we_dont`. Say what
  fails or slows down, which deploys, instances or users it affects, and when:
  at deploy, at the next release, or as the table grows.
- Never claim which index a query uses, or how fast it runs, from a CI plan or
  a local GDK plan.
- Mark an index suggestion as untested, and add the plan that proves it.
- Mark a finding as blocking only when the MR cannot merge without the fix or
  the missing artifact.
- Skip style comments and anything that is not about the database.
