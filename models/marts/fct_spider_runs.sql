-- Grain: one row per spider run
{{
    config(
        materialized = 'incremental',
        incremental_strategy = 'delete+insert',
        unique_key = ['run_id', 'spider']
    )
}}

SELECT
    *,
    CASE WHEN has_zero_features = True THEN 'zero_features'
        WHEN has_errors = True THEN 'errors'
        WHEN previous_feature_count > 0 AND feature_count < (previous_feature_count / 2.0) THEN 'large_drop'
        WHEN previous_feature_count IS NULL THEN 'no_baseline' ELSE 'healthy' END AS health_status
FROM {{ ref('int_spider_run_deltas') }}

{% if is_incremental() %}

-- this destination-table filter will only be applied on an incremental run
  -- reprocess the latest stored run and load newer runs; an empty destination falls back to 1900
  where run_started_at >= (select coalesce(max(run_started_at), '1900-01-01') from {{ this }} )

{% endif %}
