-- SkillTrack | Group 18 | Database
-- get_learning_streak(user_id): consecutive study days, using the user's own time zone.
--
--   current_streak  = run of consecutive days ending today OR yesterday
--                     (a user who has not studied yet today keeps the streak alive until midnight)
--   longest_streak  = longest run of consecutive days ever
--   last_study_date = most recent day with a finished session (NULL if none)
--
-- Only finished sessions (ended_at IS NOT NULL) count. A session counts on the day it STARTED.
--
-- Usage:  SELECT * FROM get_learning_streak(42);

CREATE OR REPLACE FUNCTION get_learning_streak(p_user_id BIGINT)
RETURNS TABLE (current_streak INTEGER, longest_streak INTEGER, last_study_date DATE)
LANGUAGE sql
STABLE
AS $$
    WITH zone AS (
        SELECT timezone AS name FROM users WHERE id = p_user_id
    ),
    study_days AS (
        SELECT DISTINCT (s.started_at AT TIME ZONE zone.name)::date AS day
        FROM study_sessions s
        CROSS JOIN zone
        WHERE s.user_id = p_user_id
          AND s.ended_at IS NOT NULL
    ),
    -- Consecutive days share the same (day - row number) value.
    islands AS (
        SELECT day, day - (ROW_NUMBER() OVER (ORDER BY day))::int AS island
        FROM study_days
    ),
    runs AS (
        SELECT MAX(day) AS run_end, COUNT(*)::int AS run_length
        FROM islands
        GROUP BY island
    ),
    today AS (
        SELECT (now() AT TIME ZONE zone.name)::date AS day FROM zone
    )
    SELECT
        COALESCE((SELECT r.run_length
                    FROM runs r, today t
                   WHERE r.run_end >= t.day - 1
                   ORDER BY r.run_end DESC
                   LIMIT 1), 0)                    AS current_streak,
        COALESCE((SELECT MAX(run_length) FROM runs), 0) AS longest_streak,
        (SELECT MAX(day) FROM study_days)               AS last_study_date;
$$;
