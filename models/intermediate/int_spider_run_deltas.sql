WITH joined AS (
-- Join our two tables
-- Grain: one row per spider per run
SELECT rs.*, r.run_started_at
FROM {{ ref('stg_spider_run_stats')}} rs
    JOIN {{ ref('stg_runs') }} r ON rs.run_id = r.run_id
), with_previous AS (
SELECT *,
    LAG(feature_count) OVER(PARTITION BY spider ORDER BY run_started_at, run_id) as previous_feature_count
FROM joined
)
SELECT
    wp.*,
    feature_count - previous_feature_count as feature_delta,
    feature_count = 0 as has_zero_features,
    error_count > 0 as has_errors
FROM with_previous wp
