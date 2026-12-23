-- SkillTrack | Group 18 | Database
-- Shared helper: keeps updated_at current on every UPDATE.
-- Attached to each table with its own BEFORE UPDATE trigger.

CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;
