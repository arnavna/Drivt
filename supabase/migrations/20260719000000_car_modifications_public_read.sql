-- ============================================================
--  CAR MODIFICATIONS — PUBLIC READ POLICY
--
--  The original schema restricted SELECT on car_modifications to the
--  owning user (owner_id = auth.uid()). This meant visiting another
--  user's garage returned zero modifications, so mod badges never
--  appeared on their car cards even though the data existed.
--
--  Modification types (wheels, exhaust, tune, etc.) are non-sensitive
--  display metadata — the same information rendered as badges on public
--  car cards. If a viewer can see the car, they should see its mods.
--  Opening SELECT to all authenticated users matches the car_definitions
--  pattern and the intended UX.
--
--  Write policies (INSERT / DELETE) are unchanged: only the car owner
--  may add or remove their own modification records.
-- ============================================================

-- Drop whatever SELECT policy the original schema created (name unknown
-- since that migration predates the tracked migrations here). The DO
-- block reads pg_policies so this is safe regardless of the exact name.
DO $$
DECLARE
    pol_name text;
BEGIN
    FOR pol_name IN
        SELECT policyname
        FROM   pg_policies
        WHERE  tablename = 'car_modifications'
          AND  cmd       = 'SELECT'
    LOOP
        EXECUTE format('DROP POLICY IF EXISTS %I ON car_modifications', pol_name);
    END LOOP;
END $$;

-- Any authenticated user may read any car's modifications.
CREATE POLICY "car_modifications: authenticated read"
    ON car_modifications
    FOR SELECT
    TO authenticated
    USING (true);
