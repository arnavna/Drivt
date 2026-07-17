-- `notifications` had no DELETE policy — the Notification Center is adding
-- swipe-to-delete (with an undo window) and day-scoped "Clear" batch
-- deletion, both of which need to actually reach the table. RLS enabled +
-- no policy = reject every delete, so without this every delete call
-- would silently match zero rows.

ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can delete their own notifications" ON notifications;
CREATE POLICY "Users can delete their own notifications" ON notifications
    FOR DELETE USING (auth.uid() = user_id);
