# SkillTrack Database (Group 18)

PostgreSQL schema for SkillTrack, delivered as Flyway migrations.
Owner: Database team (Richmond, Caleb). Requires **PostgreSQL 15 or newer** (uses `ON DELETE SET NULL (column)`).

## 1. Files

| Path | Purpose |
|---|---|
| `src/main/resources/db/migration/V20261124_*.sql` | 12 Flyway migrations, run automatically by Spring Boot |
| `src/main/resources/db/dev/seed_dev_data.sql` | Demo data. **Run by hand, never by Flyway, never in production** |
| `docs/database/tests/schema_tests.sql` | 50 automated checks (rolled back, safe to run any time) |
| `docs/database/apply_local.sh` | Rebuilds a local database, applies migrations, runs tests |
| `docs/database/README.md` | This file |
| `docs/database/BACKEND_WIRING.md` | Steps to add Flyway to `pom.xml`, `.gitignore` and config (one small PR) |
| `src/main/resources/application-dev.yml.example` | Config template. Copy to `application-dev.yml` and add your password |

## 2. Run it locally

1. Start PostgreSQL 15+ (or: `docker run --name skilltrack-db -e POSTGRES_PASSWORD=postgres -p 5432:5432 -d postgres:16`).
2. Set your connection: `export PGHOST=localhost PGUSER=postgres PGPASSWORD=postgres`
3. From the repo root: `bash docs/database/apply_local.sh --seed`
4. Expect a list of `PASS` lines and no `FAIL`. Demo login (for the seed data): `demo@skilltrack.dev` / `Password123!`.

The script **drops and recreates** the database `skilltrack_dev`. Use `DB_NAME=other bash ...` to change the name.
Note: the tests consume identity numbers, so the first real user id will not be 1. That is normal.

## 3. Entity relationship diagram

```mermaid
erDiagram
    users ||--o{ goals : owns
    users ||--o{ courses : owns
    users ||--o{ projects : owns
    users ||--o{ study_sessions : records
    users ||--o{ planned_activities : plans
    users ||--o{ notifications : receives
    goals |o--o{ courses : "optional link"
    goals |o--o{ projects : "optional link"
    courses ||--o{ lessons : contains
    courses |o--o{ study_sessions : "optional link"
    courses |o--o{ planned_activities : "optional link"
```

## 4. Tables

All ids are `BIGINT` identity columns. All timestamps are `TIMESTAMPTZ` (use `Instant`). Enum-like columns are `VARCHAR` with a CHECK (use `@Enumerated(EnumType.STRING)`).

| Table | Key columns | Allowed values / rules |
|---|---|---|
| `users` | full_name, email, password_hash, bio, avatar_url, timezone, daily_study_goal_minutes, role, enabled, last_login_at | role: USER, ADMIN. Email unique ignoring case. timezone must be a valid IANA name (default `UTC`). Goal 5-1440 min |
| `goals` | user_id, title, description, priority, status, progress_percent, deadline, completed_at | priority: LOW, MEDIUM, HIGH. status: NOT_STARTED, IN_PROGRESS, COMPLETED, CANCELLED. progress 0-100 |
| `courses` | user_id, goal_id?, title, description, provider, course_url, status, start_date, target_end_date | status: ACTIVE, PAUSED, ARCHIVED. Completion is **derived** from lessons |
| `lessons` | course_id, title, notes, sort_order, estimated_minutes, completed, completed_at | `(course_id, sort_order)` unique. Deleting a course deletes its lessons |
| `projects` | user_id, goal_id?, title, description, status, deadline, github_url, completed_at | status: PLANNING, IN_PROGRESS, ON_HOLD, COMPLETED. github_url must look like `https://github.com/owner/repo` |
| `study_sessions` | user_id, course_id?, subject?, notes, started_at, ended_at?, duration_seconds | Running while `ended_at IS NULL`. Needs a course or a subject |
| `planned_activities` | user_id, course_id?, title, notes, planned_start, planned_minutes, status | status: PLANNED, DONE, SKIPPED. Source for "planned activity" reminders |
| `notifications` | user_id, type, title, message, related_type?, related_id?, dedupe_key?, notify_at, is_read, read_at | type: DEADLINE_REMINDER, PENDING_GOAL, PLANNED_ACTIVITY, MILESTONE, SYSTEM |

`planned_activities` is an addition beyond the feature list: the spec asks for reminders about "planned learning activities" and this gives them a source. The backend may ignore it.

## 5. What the database enforces for you

- **Users only link to their own data.** Courses, projects, sessions and planned activities reference goals/courses with a composite key `(id, user_id)`, so linking to another user's row is rejected (error 23503). You still must filter every query by the logged-in user's id.
- **One running study session per user.** A second start fails with a unique violation on `uq_study_sessions_one_active_per_user` (23505). Return HTTP 409.
- **Automatic fields (triggers):**
  - `updated_at` on every table that has it.
  - Goal `status = COMPLETED` sets `progress_percent = 100` and `completed_at`; any other status clears `completed_at`.
  - Lesson `completed` and project `COMPLETED` fill or clear `completed_at`. Notification `is_read` fills or clears `read_at`.
  - Lesson `sort_order` left `NULL` on insert becomes last + 1.
  - `study_sessions.duration_seconds` is calculated by PostgreSQL once `ended_at` is set.
- **Deleting things:**
  - Delete a user: everything of theirs is deleted.
  - Delete a goal: courses and projects stay, their `goal_id` becomes NULL.
  - Delete a course: lessons are deleted. Study sessions stay and keep the course title as `subject`.

## 6. Views and function (read-only)

Every view has a `user_id` column. **Always add `WHERE user_id = :loggedInUserId`.**

| Name | Returns | Used for |
|---|---|---|
| `v_course_progress` | course_id, user_id, title, status, total_lessons, completed_lessons, completion_percent, is_completed, study_seconds | Course list and completion % |
| `v_study_time_daily` | user_id, study_date, total_seconds, session_count | Daily study chart |
| `v_study_time_weekly` | user_id, week_start (Monday), total_seconds, session_count | Weekly study chart |
| `v_upcoming_deadlines` | item_type (GOAL/PROJECT), item_id, user_id, title, deadline, priority, status, days_remaining | Deadline widget and reminder scheduler. Negative = overdue |
| `v_dashboard_summary` | one row per user: goal, course, project counts, study seconds (today / last 7 days / total), unread_notifications, current_streak, longest_streak, last_study_date | Dashboard cards |
| `get_learning_streak(user_id)` | current_streak, longest_streak, last_study_date | Streak badge |

Days are calculated in the **user's own time zone** (`users.timezone`). A session counts on the day it started. A streak stays alive until midnight if the user has not studied yet today.

## 7. Ready-to-use queries

```sql
-- Dashboard
SELECT * FROM v_dashboard_summary WHERE user_id = :userId;

-- Courses with progress
SELECT * FROM v_course_progress WHERE user_id = :userId ORDER BY course_id;

-- Start a session (409 if it fails with 23505), then stop it
INSERT INTO study_sessions (user_id, course_id) VALUES (:userId, :courseId);
UPDATE study_sessions SET ended_at = now() WHERE id = :id AND user_id = :userId AND ended_at IS NULL;

-- Last 8 weeks / last 30 days of study time
SELECT * FROM v_study_time_weekly WHERE user_id = :userId ORDER BY week_start DESC LIMIT 8;
SELECT * FROM v_study_time_daily  WHERE user_id = :userId ORDER BY study_date  DESC LIMIT 30;

-- Reminder scheduler: due within 3 days or overdue, without duplicates when the job runs twice
SELECT * FROM v_upcoming_deadlines WHERE days_remaining <= 3;
INSERT INTO notifications (user_id, type, title, message, related_type, related_id, dedupe_key)
VALUES (:userId, 'DEADLINE_REMINDER', :title, :message, 'GOAL', :goalId, 'GOAL_DEADLINE:' || :goalId || ':' || :deadline)
ON CONFLICT (user_id, dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING;

-- Unread inbox
SELECT * FROM notifications WHERE user_id = :userId AND notify_at <= now() ORDER BY notify_at DESC;
```

## 8. Notes for the backend team

Add to `application-dev.yml` (and the `.example` file). Never commit real passwords.

```yaml
spring:
  datasource:
    url: jdbc:postgresql://localhost:5432/skilltrack_dev
    username: postgres
    password: <your-local-password>
  jpa:
    hibernate:
      ddl-auto: validate      # Flyway owns the schema, Hibernate only checks it
  flyway:
    enabled: true
    locations: classpath:db/migration
```

`pom.xml` needs these dependencies (separate tiny PR, `chore: add Flyway dependency`). The project uses Spring Boot 4.x and Java 25. Boot 4 moved Flyway auto-configuration into its own starter, so `flyway-core` alone is not enough:

```xml
<dependency>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-flyway</artifactId>
</dependency>
<dependency>
    <groupId>org.flywaydb</groupId>
    <artifactId>flyway-database-postgresql</artifactId>
</dependency>
<dependency>
    <groupId>org.postgresql</groupId>
    <artifactId>postgresql</artifactId>
    <scope>runtime</scope>
</dependency>
```

Do not add versions: the Spring Boot parent manages them. The SQL itself does not depend on the Java or Spring version. If you cannot start the app, check the starter name against the Spring Boot 4 documentation first.

Start the app against an **empty** database. If tables were created by hand or by Hibernate earlier, drop and recreate the database, or Flyway will fail.

Entity mapping tips (Danyo: users; Priscilla: goals, projects, sessions; Vera: courses, lessons, notifications):

- `@GeneratedValue(strategy = GenerationType.IDENTITY)` on every id.
- `progress_percent` and `sort_order` are `INTEGER`: use `Integer` (not `Short`) so `ddl-auto: validate` passes.
- `duration_seconds`: `@Column(insertable = false, updatable = false)`, read-only.
- Do not mark `completed_at`, `read_at` or `lessons.sort_order` as `nullable = false` in the entity. The database fills them in.
- Triggers change values after the insert/update. Re-read the row if you need the final `completed_at` or `sort_order` in the response.
- Lower-case the email before saving and before login lookups.
- Re-ordering lessons: update all the changed `sort_order` values in ONE transaction. The constraint is deferred, so swaps work.
- Never edit a merged migration. Need a change? Open an issue, then add a new `V<yyyyMMdd_HHmm>__description.sql`.

## 9. Git steps for the Database team

Follows the Group 18 Git & GitHub Workflow. Work in `skilltrack-backend`, one small PR per row (each is under 400 lines). Replace `<org-name>` and use your own name/email in `git config`.

| PR | Branch | Files to include | Commit message |
|---|---|---|---|
| 1 | `feature/db-users-and-common` | `V..._0945`, `V..._0950` | `feat(database): add users table and shared functions` |
| 2 | `feature/db-goals-courses-lessons` | `V..._0955`, `V..._1000`, `V..._1005` | `feat(database): add goals, courses and lessons tables` |
| 3 | `feature/db-projects-sessions` | `V..._1010`, `V..._1015` | `feat(database): add projects and study sessions tables` |
| 4 | `feature/db-planned-notifications` | `V..._1020`, `V..._1025` | `feat(database): add planned activities and notifications` |
| 5 | `feature/db-views-streak` | `V..._1030`, `V..._1035`, `V..._1040` | `feat(database): add streak function and dashboard views` |
| 6 | `feature/db-seed-tests-docs` | `db/dev/seed_dev_data.sql`, `docs/database/*` | `docs(database): add seed data, schema tests and README` |

For each PR:

1. `git checkout develop && git pull origin develop`
2. `git checkout -b <branch from the table>`
3. Copy only that row's files into the same paths in your clone.
4. `git add <those files>` then `git commit -m "<message from the table>"`
5. `git fetch origin && git merge origin/develop`
6. `git push -u origin <branch>`
7. Open a PR into `develop`, fill in the template (How to test: `bash docs/database/apply_local.sh`), and ask a reviewer. You cannot approve your own PR.
8. After approval: Squash and merge, delete the branch, then start the next PR from a fresh `develop`.

Merge PR 1 to 5 in order (later migrations depend on earlier tables). If a teammate has already merged a migration dated after `V20261124_0945`, tell the group: Flyway needs new migrations to be newer than ones already applied on a shared database.
