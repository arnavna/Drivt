-- Adds sort_order to cars so users can reorder their garage.
-- Existing rows default to 0; the app normalises them to proper indices
-- on the first reorder-save after this migration runs.

ALTER TABLE cars
    ADD COLUMN IF NOT EXISTS sort_order INT NOT NULL DEFAULT 0;

CREATE INDEX IF NOT EXISTS idx_cars_owner_sort
    ON cars (owner_id, sort_order);
