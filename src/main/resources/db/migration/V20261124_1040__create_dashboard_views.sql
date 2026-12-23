-- SkillTrack | Group 18 | Database
-- Views for the dashboard and the reminder scheduler.
-- Every view has a user_id column: ALWAYS filter by the logged-in user's id.

-- Open goals and projects that have a deadline.
-- days_remaining < 0 means overdue. Dates are evaluated in the user's time zone.
CREATE OR REPLACE VIEW v_upcoming_deadlines AS
SELECT
    'GOAL'::text AS item_type,
    g.id         AS item_id,
    g.user_id,
    g.title,
    g.deadline,
    g.priority::text AS priority,
    g.status::text   AS status,
    (g.deadline - (now() AT TIME ZONE u.timezone)::date) AS days_remaining
FROM goals g
JOIN users u ON u.id = g.user_id
WHERE g.deadline IS NOT NULL
  AND g.status IN ('NOT_STARTED', 'IN_PROGRESS')
UNION ALL
SELECT
    'PROJECT'::text,
    p.id,
    p.user_id,
    p.title,
    p.deadline,
    NULL::text,
    p.status::text,
    (p.deadline - (now() AT TIME ZONE u.timezone)::date)
FROM projects p
JOIN users u ON u.id = p.user_id
WHERE p.deadline IS NOT NULL
  AND p.status IN ('PLANNING', 'IN_PROGRESS', 'ON_HOLD');

-- One row per user with every number the dashboard cards need.
-- Archived courses are left out of the course counts.
CREATE OR REPLACE VIEW v_dashboard_summary AS
SELECT
    u.id AS user_id,
    u.daily_study_goal_minutes,
    g.goals_total,
    g.goals_active,
    g.goals_completed,
    g.goals_overdue,
    c.courses_total,
    c.courses_completed,
    c.courses_in_progress,
    p.projects_total,
    p.projects_completed,
    p.projects_in_progress,
    p.projects_overdue,
    s.study_seconds_today,
    s.study_seconds_last_7_days,
    s.study_seconds_total,
    n.unread_notifications,
    st.current_streak,
    st.longest_streak,
    st.last_study_date
FROM users u
CROSS JOIN LATERAL (SELECT (now() AT TIME ZONE u.timezone)::date AS today) d
CROSS JOIN LATERAL (
    SELECT COUNT(*)::int                                                              AS goals_total,
           (COUNT(*) FILTER (WHERE status IN ('NOT_STARTED', 'IN_PROGRESS')))::int   AS goals_active,
           (COUNT(*) FILTER (WHERE status = 'COMPLETED'))::int                        AS goals_completed,
           (COUNT(*) FILTER (WHERE status IN ('NOT_STARTED', 'IN_PROGRESS')
                               AND deadline < d.today))::int                          AS goals_overdue
      FROM goals WHERE user_id = u.id
) g
CROSS JOIN LATERAL (
    SELECT COUNT(*)::int                                  AS courses_total,
           (COUNT(*) FILTER (WHERE is_completed))::int     AS courses_completed,
           (COUNT(*) FILTER (WHERE NOT is_completed))::int AS courses_in_progress
      FROM v_course_progress WHERE user_id = u.id AND status <> 'ARCHIVED'
) c
CROSS JOIN LATERAL (
    SELECT COUNT(*)::int                                                              AS projects_total,
           (COUNT(*) FILTER (WHERE status = 'COMPLETED'))::int                        AS projects_completed,
           (COUNT(*) FILTER (WHERE status = 'IN_PROGRESS'))::int                      AS projects_in_progress,
           (COUNT(*) FILTER (WHERE status <> 'COMPLETED' AND deadline < d.today))::int AS projects_overdue
      FROM projects WHERE user_id = u.id
) p
CROSS JOIN LATERAL (
    SELECT COALESCE(SUM(duration_seconds) FILTER (
                        WHERE (started_at AT TIME ZONE u.timezone)::date = d.today), 0)::bigint AS study_seconds_today,
           COALESCE(SUM(duration_seconds) FILTER (
                        WHERE (started_at AT TIME ZONE u.timezone)::date >= d.today - 6), 0)::bigint AS study_seconds_last_7_days,
           COALESCE(SUM(duration_seconds), 0)::bigint                                       AS study_seconds_total
      FROM study_sessions WHERE user_id = u.id AND ended_at IS NOT NULL
) s
CROSS JOIN LATERAL (
    SELECT COUNT(*)::int AS unread_notifications
      FROM notifications WHERE user_id = u.id AND NOT is_read AND notify_at <= now()
) n
CROSS JOIN LATERAL get_learning_streak(u.id) st;
