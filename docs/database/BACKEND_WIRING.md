# Backend wiring for Flyway (Database developer: one small PR)

Branch: `chore/add-flyway-dependency`  |  Commit: `chore: add Flyway dependency`
Merge this AFTER the database migration PRs, and BEFORE other developers start running the app.

## Step 1. `pom.xml` (edit your existing file)

Inside `<dependencies>`, add these three blocks. Skip any that already exist. Do not add versions: the Spring Boot parent manages them (Spring Boot 4.x, Java 25).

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

## Step 2. `src/main/resources/application-dev.yml.example` (new file, included in the zip)

Nothing to type. It is already in the zip. Each developer copies it to `application-dev.yml` and enters their own local password.

## Step 3. `.gitignore` (edit your existing file)

Add this line at the bottom so real passwords are never committed:

```
src/main/resources/application-dev.yml
```

If `application-dev.yml` was already committed by mistake, run `git rm --cached src/main/resources/application-dev.yml` and commit.

## Step 4. `application.yml` (edit only if it exists)

It must NOT contain `ddl-auto: update` or `create`. If it does, change it to `validate` or delete the line. Do not put a password in this file.

## Step 5. Test before you open the PR

1. Start PostgreSQL and create an EMPTY database: `docker exec -i skilltrack-db psql -U postgres -c "DROP DATABASE IF EXISTS skilltrack_dev" -c "CREATE DATABASE skilltrack_dev"`
2. Copy `application-dev.yml.example` to `application-dev.yml` and set your password.
3. Run the app with `SPRING_PROFILES_ACTIVE=dev`.
4. In the startup log, look for lines saying Flyway migrated the schema (12 migrations, "Successfully applied 12 migrations").
5. Check the tables exist: `docker exec -i skilltrack-db psql -U postgres -d skilltrack_dev -c "\dt"`

If the app stops with a Hibernate "schema-validation" error, an entity does not match a column. Read the error: it names the table and column. Fix the entity, not the migration.

## Step 5b. PR description (How to test)

1. Create an empty database `skilltrack_dev`.
2. Copy `application-dev.yml.example` to `application-dev.yml` and set the password.
3. Run with `SPRING_PROFILES_ACTIVE=dev` and confirm the log shows 12 migrations applied.

## Step 6. After merge

Tell the backend team: `git checkout develop && git pull origin develop`, then follow Step 5 on an empty database.

## If an entity needs a database change later

Never edit a merged migration. Add a new file in `db/migration/` named `V<yyyyMMdd_HHmm>__short_description.sql`, with a time later than every existing file.
