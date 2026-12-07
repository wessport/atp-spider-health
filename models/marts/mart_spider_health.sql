-- A spider’s latest observation
WITH run_ranks AS (
SELECT
    *,
    ROW_NUMBER() OVER(PARTITION BY spider ORDER BY run_started_at DESC, run_id DESC) AS run_rank
FROM {{ ref('fct_spider_runs') }}
)
SELECT * EXCLUDE(run_rank) -- use duckdb exclude to remove the rank
FROM run_ranks
WHERE run_rank = 1
