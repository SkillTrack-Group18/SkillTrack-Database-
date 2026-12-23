-- SkillTrack | Group 18 | Database
-- Read-only views for course progress and study time.
-- Every view has a user_id column: ALWAYS filter by the logged-in user's id.

-- Course completion, derived from lessons.
-- A course with no lessons has 0% and is_completed = false.
CREATE OR REPLACE VIEW v_course_progress AS
SELECT
    c.id        AS course_id,
    c.user_id,
    c.title,
    c.status,
    COUNT(l.id)::int                                   AS total_lessons,
    (COUNT(l.id) FILTER (WHERE l.completed))::int      AS completed_lessons,
    CASE WHEN COUNT(l.id) = 0 THEN 0::numeric
         ELSE ROUND(100.0 * COUNT(l.id) FILTER (WHERE l.completed) / COUNT(l.id), 2)
    END                                                AS completion_percent,
    (COUNT(l.id) > 0 AND COUNT(l.id) = COUNT(l.id) FILTER (WHERE l.completed)) AS is_completed,
    COALESCE((SELECT SUM(s.duration_seconds)
                FROM study_sessions s
               WHERE s.course_id = c.id AND s.ended_at IS NOT NULL), 0)::bigint AS study_seconds
FROM courses c
LEFT JOIN lessons l ON l.course_id = c.id
GROUP BY c.id;

-- Study time per user per day. The day is the date in the USER's time zone when the session started.
CREATE OR REPLACE VIEW v_study_time_daily AS
SELECT
    s.user_id,
    (s.started_at AT TIME ZONE u.timezone)::date AS study_date,
    (SUM(s.duration_seconds))::bigint            AS total_seconds,
    COUNT(*)::int                                AS session_count
FROM study_sessions s
JOIN users u ON u.id = s.user_id
WHERE s.ended_at IS NOT NULL
GROUP BY s.user_id, (s.started_at AT TIME ZONE u.timezone)::date;

-- Study time per user per ISO week (weeks start on Monday).
CREATE OR REPLACE VIEW v_study_time_weekly AS
SELECT
    user_id,
    (date_trunc('week', study_date::timestamp))::date AS week_start,
    (SUM(total_seconds))::bigint                      AS total_seconds,
    (SUM(session_count))::int                         AS session_count
FROM v_study_time_daily
GROUP BY user_id, (date_trunc('week', study_date::timestamp))::date;
