{{ config(severity='warn') }}

WITH spider_feature_counts AS (
    SELECT
        run_id,
        COUNT(*) AS actual_spider_count,
        SUM(feature_count) AS actual_feature_count
    FROM {{ ref('stg_spider_run_stats') }}
    GROUP BY run_id
)
SELECT
    spfc.run_id,
    spfc.actual_spider_count,
    sr.reported_spider_count,
    spfc.actual_feature_count,
    sr.reported_feature_count
FROM spider_feature_counts spfc
    JOIN {{ ref('stg_runs') }} sr ON spfc.run_id = sr.run_id
WHERE
    spfc.actual_spider_count IS DISTINCT FROM sr.reported_spider_count OR
    spfc.actual_feature_count IS DISTINCT FROM sr.reported_feature_count
