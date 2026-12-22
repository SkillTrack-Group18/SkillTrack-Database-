-- SkillTrack | Group 18 | Database
-- DEVELOPMENT SEED DATA. Run it by hand. It is NOT a Flyway migration and must never run in production.
--
--   psql -v ON_ERROR_STOP=1 -d skilltrack_dev -f src/main/resources/db/dev/seed_dev_data.sql
--
-- Creates two demo accounts (password for both: Password123!) with goals, courses, lessons, projects,
-- 10 days of study sessions (4-day current streak, 5-day best streak), reminders and a planned activity.
-- Safe to run twice: it does nothing if demo@skilltrack.dev already exists.

CREATE EXTENSION IF NOT EXISTS pgcrypto;   -- only used here, to create BCrypt hashes Spring Security accepts

DO $$
DECLARE
    v_today   DATE := (now() AT TIME ZONE 'Africa/Accra')::date;
    v_demo    BIGINT;
    v_second  BIGINT;
    v_goal_a  BIGINT;
    v_goal_b  BIGINT;
    v_goal_c  BIGINT;
    v_course_java BIGINT;
    v_course_sql  BIGINT;
    v_course_react BIGINT;
BEGIN
    IF EXISTS (SELECT 1 FROM users WHERE lower(email) = 'demo@skilltrack.dev') THEN
        RAISE NOTICE 'Seed data already present - nothing to do.';
        RETURN;
    END IF;

    -- Users -------------------------------------------------------------
    INSERT INTO users (full_name, email, password_hash, bio, timezone, daily_study_goal_minutes)
    VALUES ('Demo Learner', 'demo@skilltrack.dev', crypt('Password123!', gen_salt('bf', 10)),
            'Aspiring full-stack developer building a portfolio.', 'Africa/Accra', 90)
    RETURNING id INTO v_demo;

    INSERT INTO users (full_name, email, password_hash, timezone)
    VALUES ('Second Learner', 'second@skilltrack.dev', crypt('Password123!', gen_salt('bf', 10)), 'Africa/Accra')
    RETURNING id INTO v_second;

    -- Goals -------------------------------------------------------------
    INSERT INTO goals (user_id, title, description, priority, status, progress_percent, deadline)
    VALUES (v_demo, 'Master Java and Spring Boot', 'Finish the course and build a REST API.', 'HIGH', 'IN_PROGRESS', 40, v_today + 30)
    RETURNING id INTO v_goal_a;

    INSERT INTO goals (user_id, title, description, priority, status, progress_percent, deadline)
    VALUES (v_demo, 'Learn PostgreSQL', 'Schema design, joins and indexing.', 'MEDIUM', 'IN_PROGRESS', 60, v_today + 2)
    RETURNING id INTO v_goal_b;

    INSERT INTO goals (user_id, title, description, priority, status, deadline)
    VALUES (v_demo, 'Get AWS Cloud Practitioner certified', 'Book the exam and finish the study guide.', 'LOW', 'NOT_STARTED', v_today - 3)
    RETURNING id INTO v_goal_c;      -- overdue on purpose, to exercise the overdue counters

    INSERT INTO goals (user_id, title, priority, status)
    VALUES (v_demo, 'Learn Git and GitHub workflow', 'HIGH', 'COMPLETED');

    -- Courses and lessons -----------------------------------------------
    INSERT INTO courses (user_id, goal_id, title, provider, course_url, start_date, target_end_date)
    VALUES (v_demo, v_goal_a, 'Spring Boot Fundamentals', 'Udemy', 'https://www.udemy.com/', v_today - 20, v_today + 25)
    RETURNING id INTO v_course_java;

    INSERT INTO courses (user_id, goal_id, title, provider)
    VALUES (v_demo, v_goal_b, 'SQL for Beginners', 'Coursera')
    RETURNING id INTO v_course_sql;

    INSERT INTO courses (user_id, title, provider)
    VALUES (v_demo, 'React with TypeScript', 'Frontend Masters')
    RETURNING id INTO v_course_react;

    INSERT INTO lessons (course_id, title, estimated_minutes, completed) VALUES
        (v_course_java, 'Project setup with Spring Initializr', 20, TRUE),
        (v_course_java, 'Controllers and REST basics',          40, TRUE),
        (v_course_java, 'Spring Data JPA',                      50, FALSE),
        (v_course_java, 'Validation and error handling',        35, FALSE),
        (v_course_java, 'Spring Security and JWT',              60, FALSE);

    INSERT INTO lessons (course_id, title, estimated_minutes, completed) VALUES
        (v_course_sql, 'SELECT and WHERE',        25, TRUE),
        (v_course_sql, 'JOINs',                   30, TRUE),
        (v_course_sql, 'GROUP BY and aggregates', 30, TRUE),
        (v_course_sql, 'Indexes',                 25, FALSE);

    INSERT INTO lessons (course_id, title, estimated_minutes) VALUES
        (v_course_react, 'Components and props', 30),
        (v_course_react, 'Hooks',                45);

    -- Projects ----------------------------------------------------------
    INSERT INTO projects (user_id, goal_id, title, description, status, deadline, github_url) VALUES
        (v_demo, v_goal_a, 'SkillTrack API', 'Group 18 capstone backend.', 'IN_PROGRESS', v_today + 14, 'https://github.com/demo-learner/skilltrack-backend'),
        (v_demo, NULL,     'Personal Portfolio', 'Showcase site for my projects.', 'PLANNING', v_today + 45, NULL),
        (v_demo, NULL,     'Weather CLI', 'Small command line tool.', 'COMPLETED', NULL, 'https://github.com/demo-learner/weather-cli');

    -- Study sessions: 9 of the last 10 days (day 4 skipped) ---------------
    INSERT INTO study_sessions (user_id, course_id, subject, notes, started_at, ended_at)
    SELECT v_demo,
           CASE WHEN n % 2 = 0 THEN v_course_java ELSE v_course_sql END,
           NULL,
           'Seed session',
           ((v_today - n) + time '05:30') AT TIME ZONE 'Africa/Accra',
           ((v_today - n) + time '06:45') AT TIME ZONE 'Africa/Accra'
    FROM generate_series(0, 9) AS n
    WHERE n <> 4;

    INSERT INTO study_sessions (user_id, subject, notes, started_at, ended_at)
    VALUES (v_demo, 'Algorithms practice', 'Seed session',
            ((v_today - 1) + time '20:00') AT TIME ZONE 'Africa/Accra',
            ((v_today - 1) + time '20:40') AT TIME ZONE 'Africa/Accra');

    -- Planned activity and notifications ----------------------------------
    INSERT INTO planned_activities (user_id, course_id, title, planned_start, planned_minutes)
    VALUES (v_demo, v_course_java, 'Finish Spring Data JPA lesson',
            ((v_today + 1) + time '18:00') AT TIME ZONE 'Africa/Accra', 60);

    INSERT INTO notifications (user_id, type, title, message, related_type, related_id, dedupe_key) VALUES
        (v_demo, 'DEADLINE_REMINDER', 'Goal due in 2 days', 'Learn PostgreSQL is due soon.', 'GOAL', v_goal_b, 'SEED:GOAL_DEADLINE:' || v_goal_b),
        (v_demo, 'PENDING_GOAL',      'Goal is overdue',    'Get AWS Cloud Practitioner certified is past its deadline.', 'GOAL', v_goal_c, 'SEED:GOAL_OVERDUE:' || v_goal_c),
        (v_demo, 'MILESTONE',         '5-day streak!',      'You studied 4 days in a row. Keep going!', NULL, NULL, 'SEED:STREAK:4');

    RAISE NOTICE 'Seed data created. Log in with demo@skilltrack.dev / Password123! (user ids: %, %)', v_demo, v_second;
END;
$$;
