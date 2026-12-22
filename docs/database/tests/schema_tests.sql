-- SkillTrack | Group 18 | Database tests
-- Run AFTER all migrations. Everything happens inside one transaction that is rolled back,
-- so your data is never changed.
--
--   psql -v ON_ERROR_STOP=1 -d skilltrack_dev -f docs/database/tests/schema_tests.sql
--
-- Every check prints "PASS: ...". The first failure stops the script with "FAIL: ...".

BEGIN;

-- Helper: the statement MUST fail with the given SQLSTATE.
--   23505 unique_violation | 23503 foreign_key_violation | 23514 check_violation
CREATE FUNCTION pg_temp.expect_fail(p_label text, p_sql text, p_sqlstate text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
    BEGIN
        EXECUTE p_sql;
    EXCEPTION WHEN OTHERS THEN
        IF SQLSTATE = p_sqlstate THEN
            RAISE NOTICE 'PASS: %', p_label;
            RETURN;
        END IF;
        RAISE EXCEPTION 'FAIL: % (expected %, got % - %)', p_label, p_sqlstate, SQLSTATE, SQLERRM;
    END;
    RAISE EXCEPTION 'FAIL: % (statement succeeded but should have failed)', p_label;
END;
$$;

-- Helper: two values must be equal.
CREATE FUNCTION pg_temp.expect_eq(p_label text, p_actual text, p_expected text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
    IF p_actual IS NOT DISTINCT FROM p_expected THEN
        RAISE NOTICE 'PASS: %', p_label;
    ELSE
        RAISE EXCEPTION 'FAIL: % (expected %, got %)', p_label, p_expected, p_actual;
    END IF;
END;
$$;

-- ---------------------------------------------------------------- test data
INSERT INTO users (full_name, email, password_hash, timezone)
VALUES ('Alice Test', 'alice@schema-test.invalid', 'x', 'UTC'),
       ('Bob Test',   'bob@schema-test.invalid',   'x', 'UTC');

-- ---------------------------------------------------------------- users
SELECT pg_temp.expect_fail('users: duplicate email (different case) rejected',
    $$INSERT INTO users (full_name, email, password_hash) VALUES ('Dup', 'ALICE@schema-test.invalid', 'x')$$, '23505');
SELECT pg_temp.expect_fail('users: malformed email rejected',
    $$INSERT INTO users (full_name, email, password_hash) VALUES ('Bad', 'not-an-email', 'x')$$, '23514');
SELECT pg_temp.expect_fail('users: unknown time zone rejected',
    $$INSERT INTO users (full_name, email, password_hash, timezone) VALUES ('Tz', 'tz@schema-test.invalid', 'x', 'Mars/Base')$$, '23514');
SELECT pg_temp.expect_fail('users: blank name rejected',
    $$INSERT INTO users (full_name, email, password_hash) VALUES ('   ', 'blank@schema-test.invalid', 'x')$$, '23514');

-- ---------------------------------------------------------------- goals
SELECT pg_temp.expect_fail('goals: invalid priority rejected',
    $$INSERT INTO goals (user_id, title, priority) VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'G', 'URGENT')$$, '23514');
SELECT pg_temp.expect_fail('goals: progress above 100 rejected',
    $$INSERT INTO goals (user_id, title, progress_percent) VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'G', 101)$$, '23514');

INSERT INTO goals (user_id, title, deadline)
VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'Learn SQL', current_date + 3);

UPDATE goals SET status = 'COMPLETED' WHERE title = 'Learn SQL';
SELECT pg_temp.expect_eq('goals: completing sets progress to 100',
    (SELECT progress_percent::text FROM goals WHERE title = 'Learn SQL'), '100');
SELECT pg_temp.expect_eq('goals: completing sets completed_at',
    (SELECT (completed_at IS NOT NULL)::text FROM goals WHERE title = 'Learn SQL'), 'true');

UPDATE goals SET status = 'IN_PROGRESS', progress_percent = 40 WHERE title = 'Learn SQL';
SELECT pg_temp.expect_eq('goals: reopening clears completed_at',
    (SELECT (completed_at IS NULL)::text FROM goals WHERE title = 'Learn SQL'), 'true');

-- ---------------------------------------------------------------- courses
SELECT pg_temp.expect_fail('courses: goal of another user rejected',
    $$INSERT INTO courses (user_id, goal_id, title)
      VALUES ((SELECT id FROM users WHERE email='bob@schema-test.invalid'),
              (SELECT id FROM goals WHERE title='Learn SQL'), 'Stolen link')$$, '23503');
SELECT pg_temp.expect_fail('courses: end date before start date rejected',
    $$INSERT INTO courses (user_id, title, start_date, target_end_date)
      VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'C', '2026-12-10', '2026-12-01')$$, '23514');
SELECT pg_temp.expect_fail('courses: invalid status rejected',
    $$INSERT INTO courses (user_id, title, status) VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'C', 'DONE')$$, '23514');

INSERT INTO courses (user_id, goal_id, title)
VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'),
        (SELECT id FROM goals WHERE title='Learn SQL'), 'SQL Basics');

-- ---------------------------------------------------------------- lessons
INSERT INTO lessons (course_id, title, sort_order)
VALUES ((SELECT id FROM courses WHERE title='SQL Basics'), 'SELECT', NULL),
       ((SELECT id FROM courses WHERE title='SQL Basics'), 'JOIN',   NULL);
INSERT INTO lessons (course_id, title, sort_order)
VALUES ((SELECT id FROM courses WHERE title='SQL Basics'), 'GROUP BY', NULL);
INSERT INTO lessons (course_id, title, sort_order)
VALUES ((SELECT id FROM courses WHERE title='SQL Basics'), 'Indexes', NULL);

SELECT pg_temp.expect_eq('lessons: sort_order auto-assigned 1..4',
    (SELECT string_agg(sort_order::text, ',' ORDER BY sort_order) FROM lessons
      WHERE course_id = (SELECT id FROM courses WHERE title='SQL Basics')), '1,2,3,4');

-- Swapping two lessons in ONE statement must work (deferred unique constraint).
UPDATE lessons SET sort_order = CASE title WHEN 'SELECT' THEN 2 WHEN 'JOIN' THEN 1 END
 WHERE title IN ('SELECT', 'JOIN');
SELECT pg_temp.expect_eq('lessons: two lessons can swap positions',
    (SELECT string_agg(title, ',' ORDER BY sort_order) FROM lessons
      WHERE course_id = (SELECT id FROM courses WHERE title='SQL Basics')), 'JOIN,SELECT,GROUP BY,Indexes');

SET CONSTRAINTS uq_lessons_course_sort_order IMMEDIATE;
SELECT pg_temp.expect_fail('lessons: duplicate sort_order in one course rejected',
    $$INSERT INTO lessons (course_id, title, sort_order) VALUES ((SELECT id FROM courses WHERE title='SQL Basics'), 'Dup', 1)$$, '23505');
SET CONSTRAINTS uq_lessons_course_sort_order DEFERRED;

UPDATE lessons SET completed = TRUE WHERE title IN ('SELECT', 'JOIN');
SELECT pg_temp.expect_eq('lessons: completed_at set automatically',
    (SELECT (completed_at IS NOT NULL)::text FROM lessons WHERE title='SELECT'), 'true');
SELECT pg_temp.expect_eq('view v_course_progress: 2 of 4 lessons = 50.00%',
    (SELECT completion_percent::text FROM v_course_progress WHERE title='SQL Basics'), '50.00');
SELECT pg_temp.expect_eq('view v_course_progress: not completed yet',
    (SELECT is_completed::text FROM v_course_progress WHERE title='SQL Basics'), 'false');

UPDATE lessons SET completed = TRUE WHERE course_id = (SELECT id FROM courses WHERE title='SQL Basics');
SELECT pg_temp.expect_eq('view v_course_progress: all lessons done = 100.00%',
    (SELECT completion_percent::text FROM v_course_progress WHERE title='SQL Basics'), '100.00');
SELECT pg_temp.expect_eq('view v_course_progress: is_completed true',
    (SELECT is_completed::text FROM v_course_progress WHERE title='SQL Basics'), 'true');

-- ---------------------------------------------------------------- projects
SELECT pg_temp.expect_fail('projects: non-GitHub url rejected',
    $$INSERT INTO projects (user_id, title, github_url) VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'P', 'https://gitlab.com/a/b')$$, '23514');
SELECT pg_temp.expect_fail('projects: invalid status rejected',
    $$INSERT INTO projects (user_id, title, status) VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'P', 'FINISHED')$$, '23514');

INSERT INTO projects (user_id, title, github_url, deadline)
VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'Portfolio', 'https://github.com/alice/portfolio', current_date + 5);
SELECT pg_temp.expect_eq('projects: valid GitHub url accepted',
    (SELECT github_url FROM projects WHERE title='Portfolio'), 'https://github.com/alice/portfolio');

-- ---------------------------------------------------------------- study sessions
INSERT INTO study_sessions (user_id, course_id, started_at, ended_at)
VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'),
        (SELECT id FROM courses WHERE title='SQL Basics'),
        now() - interval '3 hours', now() - interval '2 hours');
SELECT pg_temp.expect_eq('sessions: duration_seconds calculated (3600)',
    (SELECT duration_seconds::text FROM study_sessions WHERE course_id = (SELECT id FROM courses WHERE title='SQL Basics')), '3600');

SELECT pg_temp.expect_fail('sessions: end before start rejected',
    $$INSERT INTO study_sessions (user_id, subject, started_at, ended_at)
      VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'X', now(), now() - interval '1 hour')$$, '23514');
SELECT pg_temp.expect_fail('sessions: course or subject required',
    $$INSERT INTO study_sessions (user_id) VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'))$$, '23514');
SELECT pg_temp.expect_fail('sessions: course of another user rejected',
    $$INSERT INTO study_sessions (user_id, course_id)
      VALUES ((SELECT id FROM users WHERE email='bob@schema-test.invalid'), (SELECT id FROM courses WHERE title='SQL Basics'))$$, '23503');

INSERT INTO study_sessions (user_id, subject)
VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'Reading');   -- running session
SELECT pg_temp.expect_fail('sessions: second running session blocked',
    $$INSERT INTO study_sessions (user_id, subject) VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'Another')$$, '23505');
UPDATE study_sessions SET ended_at = now() WHERE subject = 'Reading';
SELECT pg_temp.expect_eq('sessions: stopping a session fills duration_seconds',
    (SELECT (duration_seconds IS NOT NULL)::text FROM study_sessions WHERE subject = 'Reading'), 'true');
INSERT INTO study_sessions (user_id, subject)
VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'Next one');  -- allowed after stop
SELECT pg_temp.expect_eq('sessions: new session allowed after the previous one stopped',
    (SELECT COUNT(*)::text FROM study_sessions WHERE subject = 'Next one'), '1');
UPDATE study_sessions SET ended_at = now() WHERE subject = 'Next one';

-- ---------------------------------------------------------------- notifications
INSERT INTO notifications (user_id, type, title, message, related_type, related_id, dedupe_key)
VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'DEADLINE_REMINDER', 'Due soon', 'Learn SQL is due in 3 days',
        'GOAL', (SELECT id FROM goals WHERE title='Learn SQL'), 'GOAL_DEADLINE:test:1');
SELECT pg_temp.expect_fail('notifications: same dedupe_key twice rejected',
    $$INSERT INTO notifications (user_id, type, title, message, dedupe_key)
      VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'SYSTEM', 'T', 'M', 'GOAL_DEADLINE:test:1')$$, '23505');
SELECT pg_temp.expect_fail('notifications: related_type without related_id rejected',
    $$INSERT INTO notifications (user_id, type, title, message, related_type)
      VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'SYSTEM', 'T', 'M', 'GOAL')$$, '23514');
SELECT pg_temp.expect_fail('notifications: invalid type rejected',
    $$INSERT INTO notifications (user_id, type, title, message)
      VALUES ((SELECT id FROM users WHERE email='alice@schema-test.invalid'), 'EMAIL', 'T', 'M')$$, '23514');
SELECT pg_temp.expect_eq('view v_dashboard_summary: 1 unread notification',
    (SELECT unread_notifications::text FROM v_dashboard_summary WHERE user_id = (SELECT id FROM users WHERE email='alice@schema-test.invalid')), '1');
UPDATE notifications SET is_read = TRUE WHERE dedupe_key = 'GOAL_DEADLINE:test:1';
SELECT pg_temp.expect_eq('notifications: read_at set automatically',
    (SELECT (read_at IS NOT NULL)::text FROM notifications WHERE dedupe_key = 'GOAL_DEADLINE:test:1'), 'true');

-- ---------------------------------------------------------------- views
SELECT pg_temp.expect_eq('view v_upcoming_deadlines: open goal + project listed',
    (SELECT COUNT(*)::text FROM v_upcoming_deadlines WHERE user_id = (SELECT id FROM users WHERE email='alice@schema-test.invalid')), '2');
SELECT pg_temp.expect_eq('view v_upcoming_deadlines: days_remaining for goal = 3',
    (SELECT days_remaining::text FROM v_upcoming_deadlines WHERE item_type='GOAL' AND title='Learn SQL'), '3');
SELECT pg_temp.expect_eq('view v_dashboard_summary: courses_completed = 1',
    (SELECT courses_completed::text FROM v_dashboard_summary WHERE user_id = (SELECT id FROM users WHERE email='alice@schema-test.invalid')), '1');
SELECT pg_temp.expect_eq('view v_dashboard_summary: goals_active = 1',
    (SELECT goals_active::text FROM v_dashboard_summary WHERE user_id = (SELECT id FROM users WHERE email='alice@schema-test.invalid')), '1');
SELECT pg_temp.expect_eq('view v_dashboard_summary: other user sees zero goals',
    (SELECT goals_total::text FROM v_dashboard_summary WHERE user_id = (SELECT id FROM users WHERE email='bob@schema-test.invalid')), '0');
SELECT pg_temp.expect_eq('view v_study_time_daily: has a row for today',
    (SELECT (COUNT(*) >= 1)::text FROM v_study_time_daily WHERE user_id = (SELECT id FROM users WHERE email='alice@schema-test.invalid')), 'true');

-- ---------------------------------------------------------------- streaks (Bob, UTC)
-- Studied: 12,11,10,9,8 days ago (run of 5)  then a gap  then yesterday and today (run of 2).
INSERT INTO study_sessions (user_id, subject, started_at, ended_at)
SELECT (SELECT id FROM users WHERE email='bob@schema-test.invalid'), 'Streak test',
       ((now() AT TIME ZONE 'UTC')::date - n + time '08:00') AT TIME ZONE 'UTC',
       ((now() AT TIME ZONE 'UTC')::date - n + time '08:30') AT TIME ZONE 'UTC'
FROM unnest(ARRAY[12, 11, 10, 9, 8, 1, 0]) AS n;

SELECT pg_temp.expect_eq('streak: current_streak = 2',
    (SELECT current_streak::text FROM get_learning_streak((SELECT id FROM users WHERE email='bob@schema-test.invalid'))), '2');
SELECT pg_temp.expect_eq('streak: longest_streak = 5',
    (SELECT longest_streak::text FROM get_learning_streak((SELECT id FROM users WHERE email='bob@schema-test.invalid'))), '5');
SELECT pg_temp.expect_eq('streak: user with no sessions has 0 / 0',
    (SELECT current_streak || '/' || longest_streak FROM get_learning_streak(-1)), '0/0');

-- Streak stays alive when the user has not studied YET today (last study = yesterday).
DELETE FROM study_sessions
 WHERE user_id = (SELECT id FROM users WHERE email='bob@schema-test.invalid')
   AND (started_at AT TIME ZONE 'UTC')::date = (now() AT TIME ZONE 'UTC')::date;
SELECT pg_temp.expect_eq('streak: still alive when last study day was yesterday',
    (SELECT current_streak::text FROM get_learning_streak((SELECT id FROM users WHERE email='bob@schema-test.invalid'))), '1');
-- Streak breaks when the last study day was 2 days ago.
DELETE FROM study_sessions
 WHERE user_id = (SELECT id FROM users WHERE email='bob@schema-test.invalid')
   AND (started_at AT TIME ZONE 'UTC')::date = (now() AT TIME ZONE 'UTC')::date - 1;
SELECT pg_temp.expect_eq('streak: broken after a missed day',
    (SELECT current_streak::text FROM get_learning_streak((SELECT id FROM users WHERE email='bob@schema-test.invalid'))), '0');

-- ---------------------------------------------------------------- deletes
-- Deleting a goal keeps its course.
DELETE FROM goals WHERE title = 'Learn SQL';
SELECT pg_temp.expect_eq('delete goal: course kept, goal_id becomes NULL',
    (SELECT (goal_id IS NULL)::text FROM courses WHERE title = 'SQL Basics'), 'true');

-- Deleting a course keeps its study sessions and keeps the course title as the subject.
DELETE FROM courses WHERE title = 'SQL Basics';
SELECT pg_temp.expect_eq('delete course: its session is kept with the course title as subject',
    (SELECT COUNT(*)::text FROM study_sessions WHERE subject = 'SQL Basics'), '1');
SELECT pg_temp.expect_eq('delete course: its lessons are removed',
    (SELECT COUNT(*)::text FROM lessons), '0');

-- Deleting a user removes everything that belongs to them.
DELETE FROM users WHERE email = 'alice@schema-test.invalid';
SELECT pg_temp.expect_eq('delete user: projects, sessions and notifications removed',
    (SELECT ((SELECT COUNT(*) FROM projects WHERE title='Portfolio')
           + (SELECT COUNT(*) FROM study_sessions WHERE subject IN ('Reading','Next one','SQL Basics'))
           + (SELECT COUNT(*) FROM notifications WHERE dedupe_key='GOAL_DEADLINE:test:1'))::text), '0');

ROLLBACK;
