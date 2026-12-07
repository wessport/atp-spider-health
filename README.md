# ATP Spider Health

A small dbt + DuckDB project that asks: **which AllThePlaces spiders are healthy enough to trust?**

[AllThePlaces](https://www.alltheplaces.xyz/) runs thousands of web scrapers ("spiders") roughly once a week. Each one collects store and office locations for a single brand. This project loads public run history and per-spider stats, calculates output changes, assigns per-run health statuses, and snapshots observed status transitions. These statuses are simple monitoring heuristics, not a guarantee of location-data accuracy.

## Data source and license

All data comes from the public AllThePlaces project:

- Run history: <https://data.alltheplaces.xyz/runs/history.json>
- Per-run spider stats: each run's `stats_url` (`.../runs/<run_id>/stats/_results.json`)

The AllThePlaces data downloads are released under the [CC0 1.0 public domain waiver](https://creativecommons.org/publicdomain/zero/1.0/). The spider software that produces them is [MIT licensed](https://github.com/alltheplaces/alltheplaces). CC0 doesn't require attribution, but credit goes to the [AllThePlaces contributors](https://github.com/alltheplaces/alltheplaces). This project only reads their published outputs and isn't affiliated with AllThePlaces.

## Run it

Requires Python 3.11–3.14 and Poetry 2.x. Dependencies are declared in
`pyproject.toml` and pinned in `poetry.lock`.

```sh
poetry --no-plugins config virtualenvs.in-project true --local
poetry --no-plugins install
poetry --no-plugins run dbt deps --profiles-dir .

poetry --no-plugins run python scripts/load_raw.py \
  --runs 6 --through-run 2026-10-31-13-32-34
poetry --no-plugins run dbt build --profiles-dir .    # models, tests, and snapshot
poetry --no-plugins run dbt docs generate --profiles-dir . && poetry --no-plugins run dbt docs serve --profiles-dir .
```

Run these commands from the repo root, where `profiles.yml` lives. Poetry uses
the project-local `.venv/`; `--no-plugins` disables optional Poetry plugins for
these commands. The generated `poetry.toml` contains the local environment
preference and does not need to be committed. The warehouse is the local file
`atp_spider_health.duckdb`.

dbt packages are declared in `packages.yml` and pinned in `package-lock.yml`.
The dbt-utils package supplies the composite-key and accepted-range tests. Commit both lockfiles;
the installed `.venv/` and `dbt_packages/` directories are ignored.

The command above selects six stats-enabled runs, ordered by `(start_time, run_id)`, from September 26 through October 31, 2026. Without arguments, the loader defaults to four runs through `2026-10-17-13-32-31`. Use `--runs` and `--through-run` to select a different window, and `--refresh-history` to re-download `history.json`. Downloads are cached in `data/raw/`; the full history can grow when refreshed, even though the stats window is pinned.

The loader replaces both raw tables; it does not append to them. Retain the earlier runs in the selected window when extending the sample so prior-observation calculations remain available.

## Model layout

```
sources (raw schema, written by scripts/load_raw.py)
  atp.runs                 one row per run in history.json
  atp.spider_run_stats     one row per spider per sampled run
staging (views)
  stg_runs                 one row per run                       key: run_id
  stg_spider_run_stats     one row per spider per run            key: (run_id, spider)
intermediate (view)
  int_spider_run_deltas    prior feature count, delta, and flags key: (run_id, spider)
marts
  fct_spider_runs          incremental table with health status  key: (run_id, spider)
  mart_spider_health      view of each spider's latest observation; key: spider
snapshots (main_snapshots schema)
  spider_health_snapshot  observed status versions per spider
```

`int_spider_run_deltas` uses `lag()` partitioned by spider and ordered by `(run_started_at, run_id)`. The baseline is the spider's previous available observation, not necessarily the immediately preceding ATP run. Its first observation has a null baseline and delta.

### Health-status policy

`fct_spider_runs` assigns the first matching status in this order:

1. `zero_features`: feature count is zero.
2. `errors`: error count is greater than zero.
3. `large_drop`: the previous feature count is positive and the current count is less than half of it (a drop strictly greater than 50%).
4. `no_baseline`: no previous feature count is available.
5. `healthy`: none of the preceding conditions matched.

`mart_spider_health` selects each spider's latest available observation, ordered by `(run_started_at, run_id)` descending. A spider missing from the newest ATP run can therefore retain an older observation; absence alone is not classified as unhealthy.

### Incremental builds and snapshots

The fact table uses `delete+insert` with `(run_id, spider)` as its key. A normal build reprocesses observations from the latest stored run timestamp and loads newer ones. Window calculations happen before that filter so the prior baseline remains available. Older corrections or backfills require rebuilding the fact from all currently loaded observations:

```sh
poetry --no-plugins run dbt build --full-refresh --profiles-dir .
```

The snapshot uses the `check` strategy, keyed by `spider`, watching only `health_status`. A changed status closes the previous version and opens a new one; unchanged statuses do not create versions. Other columns retain their values from when that version was captured, so the snapshot is not a continuously updated copy of the mart.

`dbt_valid_from` and `dbt_valid_to` record when dbt observed transitions, not historical ATP run times. The initial snapshot does not reconstruct past transitions from the fact table. A full refresh rebuilds models, not the snapshot's observation history.

## Validation

There are 11 data tests:

- Five source tests: unique/non-null run IDs in run history, non-null run IDs and spider names in stats, and a relationship from stats to run history.
- One composite-key test on staging `(run_id, spider)`.
- Two nonnegative-range tests on staging feature and error counts. These allow nulls; they do not assert count completeness.
- Two fact tests requiring a non-null status from the five allowed values. These check the status vocabulary, not the classification logic itself.
- One warning-level singular test, `tests/spider_stats_reconcile.sql`, comparing run-summary totals with counts and summed features from loaded spider stats. It returns one row per mismatched run; history-only runs are outside this comparison.

The other ten tests use error severity. Source freshness checks are not configured.

All six sampled runs currently produce reconciliation rows. For example, for run [`2026-10-17-13-32-31`](https://alltheplaces-data.openaddresses.io/runs/2026-10-17-13-32-31/stats/_results.json), [run history](https://data.alltheplaces.xyz/runs/history.json) reports 5,704 spiders and 43,357,385 lines, while its stats contain 5,675 spider rows and 43,121,659 features. The cause of the differences has not been established; the warning exposes a discrepancy between published outputs rather than proving a transformation bug.

### Verified sample

With loader arguments `--runs 6 --through-run 2026-10-31-13-32-34`, the local verification used these row counts:

| Relation | Rows |
| --- | ---: |
| `raw.runs` / `stg_runs` | 429 each |
| `raw.spider_run_stats` / `stg_spider_run_stats` | 33,656 each |
| `int_spider_run_deltas` / `fct_spider_runs` | 33,656 each |
| `mart_spider_health` | 5,792 |
| `main_snapshots.spider_health_snapshot` | 6,116 |

The verified build completed all five models and the snapshot, with ten passing tests and one reconciliation warning containing six rows. Snapshot row counts depend on observation history: this local snapshot was first captured through October 24, then updated through October 31. It has 5,792 current versions and 324 closed versions; a fresh snapshot of the six-run sample would initially have only 5,792 rows.

## Roadmap

- Completed: staging, intermediate deltas, incremental health fact, latest-health mart, status snapshot, and the validation tests described above.
- Optional: attribute completeness per spider from each run's Parquet output (`parquet_url`, ~3 GB per run).

## License

This repository's code is released under the [MIT License](LICENSE). The AllThePlaces data it reads is CC0, as described above.
