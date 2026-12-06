-- Run metadata with standardized column names.
-- Grain: one row per AllThePlaces run, identified by run_id.
SELECT
  run_id,
  start_time as run_started_at,
  end_time as run_ended_at,
  spiders as reported_spider_count,
  total_lines as reported_feature_count,
  size_bytes,
  stats_url,
  parquet_url
FROM {{ source('atp', 'runs') }}
