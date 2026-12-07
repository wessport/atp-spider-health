-- Spider run metadata with standardized column names.
-- Grain: One row per run per spider, identified by run id, spider
SELECT
    run_id,
    spider,
    filename,
    features as feature_count,
    errors as error_count,
    elapsed_time as elapsed_seconds
FROM {{ source('atp', 'spider_run_stats') }}
