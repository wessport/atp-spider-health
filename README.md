# ATP Spider Health

A small dbt + DuckDB project that asks: **which AllThePlaces spiders are healthy enough to trust?**

[AllThePlaces](https://www.alltheplaces.xyz/) runs thousands of web scrapers ("spiders") roughly once a week. Each one collects store and office locations for a single brand. This project loads public run history and per-spider stats, calculates output changes, assigns per-run health statuses, and snapshots observed status transitions. 

These statuses help monitor the overall health of the project.

## Run it

Requires Python 3.11–3.14 and Poetry 2.x. Run from the repository root:

```sh
poetry --no-plugins config virtualenvs.in-project true --local
poetry --no-plugins install
poetry --no-plugins run dbt deps --profiles-dir .

poetry --no-plugins run python scripts/load_raw.py \
  --runs 6 --through-run 2026-10-31-13-32-34
poetry --no-plugins run dbt build --profiles-dir .    # models, tests, and snapshot
poetry --no-plugins run dbt docs generate --profiles-dir . && poetry --no-plugins run dbt docs serve --profiles-dir .
```

The warehouse is `atp_spider_health.duckdb`; connection settings are in `profiles.yml`.

The loader caches downloads in `data/raw/` and **replaces** the raw tables. Keep earlier runs in the sample when extending the window so prior-observation calculations remain available.

## Model layout

| Model | Purpose |
| --- | --- |
| `stg_runs` | Standardized run history from `raw.runs` |
| `stg_spider_run_stats` | Standardized observations from `raw.spider_run_stats` |
| `int_spider_run_deltas` | Previous available feature count, delta, and flags per spider |
| `fct_spider_runs` | Incremental table of per-run health statuses |
| `mart_spider_health` | View of each spider's latest available observation |
| `spider_health_snapshot` | Observed status versions in `main_snapshots` |

### Model lineage

Arrows show data dependencies; boxes list selected columns and inherited fields.

```text
          raw.runs                           raw.spider_run_stats
                │                                      │
                ▼                                      ▼
┌──────────────────────────────┐       ┌──────────────────────────────┐
│ stg_runs                     │       │ stg_spider_run_stats         │
├──────────────────────────────┤       ├──────────────────────────────┤
│ run_id                       │       │ run_id, spider               │
│ run_started_at               │       │ feature_count                │
│ reported_spider_count        │       │ error_count                  │
│ reported_feature_count       │       │ elapsed_seconds              │
└───────────────┬──────────────┘       └───────────────┬──────────────┘
                └──────────────────┬───────────────────┘
                                   ▼
                   ┌──────────────────────────────┐
                   │ int_spider_run_deltas        │
                   ├──────────────────────────────┤
                   │ All staging stats columns    │
                   │ + run_started_at             │
                   │ + previous_feature_count     │
                   │ + feature_delta              │
                   │ + has_zero_features          │
                   │ + has_errors                 │
                   └───────────────┬──────────────┘
                                   ▼
                   ┌──────────────────────────────┐
                   │ fct_spider_runs              │
                   ├──────────────────────────────┤
                   │ All intermediate columns     │
                   │ + health_status              │
                   └───────────────┬──────────────┘
                                   ▼
                   ┌──────────────────────────────┐
                   │ mart_spider_health           │
                   ├──────────────────────────────┤
                   │ All fact columns             │
                   │ Latest row per spider        │
                   └───────────────┬──────────────┘
                                   ▼
                   ┌──────────────────────────────┐
                   │ spider_health_snapshot       │
                   ├──────────────────────────────┤
                   │ Captured mart columns        │
                   │ + dbt_scd_id                 │
                   │ + dbt_updated_at             │
                   │ + dbt_valid_from             │
                   │ + dbt_valid_to               │
                   └──────────────────────────────┘
```

### Health-status policy

`fct_spider_runs` assigns the first matching status in this order:

1. `zero_features`: feature count is zero.
2. `errors`: error count is greater than zero.
3. `large_drop`: the previous feature count is positive and the current count is less than half of it (a drop strictly greater than 50%).
4. `no_baseline`: no previous feature count is available.
5. `healthy`: none of the preceding conditions matched.

Baselines use each spider's previous available observation. The mart retains its latest observation even when the spider is absent from the newest run.

### Incremental builds and snapshots

Normal builds reprocess the latest stored run timestamp and load newer observations. For older corrections or backfills, rebuild from the currently loaded data:

```sh
poetry --no-plugins run dbt build --full-refresh --profiles-dir .
```

Snapshots capture changes in `health_status` per spider. Each version retains the values captured at that time; validity timestamps record when dbt observed the change, not the ATP run date.

## Validation

Eleven tests cover source keys and relationships, spider-run uniqueness, nonnegative counts, non-null/accepted statuses, and summary-to-stats reconciliation.

Reconciliation uses warning severity because [published history totals](https://data.alltheplaces.xyz/runs/history.json) differ from detailed spider stats in the sample. Other test failures block the build.

## Data source and license

Public inputs: [run history](https://data.alltheplaces.xyz/runs/history.json) and each run's `stats_url` (`.../runs/<run_id>/stats/_results.json`). AllThePlaces data is [CC0](https://creativecommons.org/publicdomain/zero/1.0/); its [spider software](https://github.com/alltheplaces/alltheplaces) is MIT licensed. Credit goes to the AllThePlaces contributors. This project is not affiliated with AllThePlaces.

## License

This repository's code is released under the [MIT License](LICENSE). The AllThePlaces data it reads is CC0, as described above.
