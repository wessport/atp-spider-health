# ATP Spider Health

A small dbt + DuckDB project that asks: **which AllThePlaces spiders are healthy enough to trust?**

[AllThePlaces](https://www.alltheplaces.xyz/) runs thousands of web scrapers ("spiders") roughly once a week. Each one collects store and office locations for a single brand. This project currently loads and stages the public run history and per-spider stats, with tests for source integrity and spider-run uniqueness. Tracking output changes and assigning spider health statuses are planned in the roadmap below.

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

poetry --no-plugins run python scripts/load_raw.py   # download history + stats for 4 pinned runs into DuckDB
poetry --no-plugins run dbt build --profiles-dir .    # models and tests
poetry --no-plugins run dbt docs generate --profiles-dir . && poetry --no-plugins run dbt docs serve --profiles-dir .
```

Run these commands from the repo root, where `profiles.yml` lives. Poetry uses
the project-local `.venv/`; `--no-plugins` disables optional Poetry plugins for
these commands. The generated `poetry.toml` contains the local environment
preference and does not need to be committed. The warehouse is the local file
`atp_spider_health.duckdb`.

dbt packages are declared in `packages.yml` and pinned in `package-lock.yml`.
The dbt-utils package supplies the composite-key test. Commit both lockfiles;
the installed `.venv/` and `dbt_packages/` directories are ignored.

The loader picks the 4 most recent runs that have stats, up to and including `2026-10-17-13-32-31`, so the sample doesn't change as new runs are published. Use `--runs` and `--through-run` to load a different window, and `--refresh-history` to re-download `history.json`. Downloads are cached in `data/raw/`.

## Model layout

```
sources (raw schema, written by scripts/load_raw.py)
  atp.runs                 one row per run in history.json
  atp.spider_run_stats     one row per spider per sampled run
staging (views)
  stg_runs                 one row per run                       key: run_id
  stg_spider_run_stats     one row per spider per run            key: (run_id, spider)
```

Five source tests cover `unique` and `not_null` on `runs.run_id`, `not_null` on
the spider stats' `run_id` and `spider`, and a `relationships` test from spider
stats to runs. A sixth test uses dbt-utils `unique_combination_of_columns` to
check `(run_id, spider)` in `stg_spider_run_stats`. Source freshness checks are
not currently configured.

## Roadmap

- Completed: `stg_runs` and `stg_spider_run_stats` staging views, source integrity tests, and a composite-key test on `(run_id, spider)`.
- `int_spider_run_deltas`: change in features since each spider's prior run, plus zero-feature and error flags.
- `fct_spider_runs`: an incremental fact with a per-run health status.
- `mart_spider_health`: the latest status per spider.
- A snapshot of spider status over time.
- Tests for non-negative counts, accepted status values, and a reconciliation test comparing `history.json` totals with summed stats. They don't match today: for run `2026-10-17-13-32-31`, `history.json` reports 5,704 spiders and 43,357,385 lines, but the stats sum to 5,675 spiders and 43,121,659 features.
- Optional: attribute completeness per spider from each run's Parquet output (`parquet_url`, ~3 GB per run).

## License

This repository's code is released under the [MIT License](LICENSE). The AllThePlaces data it reads is CC0, as described above.
