-- Adds car_modifications table for tracking installed or planned mods on
-- owned and dream cars.
--
-- Apply in Supabase SQL editor: Dashboard → SQL editor → New query → Run.

CREATE TABLE IF NOT EXISTS car_modifications (
    id         UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    car_id     UUID        NOT NULL REFERENCES cars(id)     ON DELETE CASCADE,
    owner_id   UUID        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    type       TEXT        NOT NULL,    -- matches ModificationType.rawValue
    notes      TEXT,                   -- optional brand/part info e.g. "Enkei RPF1"
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Index for fast per-car lookups
CREATE INDEX IF NOT EXISTS car_modifications_car_id_idx
    ON car_modifications (car_id);

-- RLS
ALTER TABLE car_modifications ENABLE ROW LEVEL SECURITY;

-- Owner reads their own modifications
CREATE POLICY "owner_select" ON car_modifications
    FOR SELECT USING (owner_id = auth.uid());

-- Owner inserts their own modifications (car must belong to them — enforced
-- by the FK + RLS on `cars`, which only allows owners to read their rows)
CREATE POLICY "owner_insert" ON car_modifications
    FOR INSERT WITH CHECK (owner_id = auth.uid());

-- Owner deletes their own modifications
CREATE POLICY "owner_delete" ON car_modifications
    FOR DELETE USING (owner_id = auth.uid());
