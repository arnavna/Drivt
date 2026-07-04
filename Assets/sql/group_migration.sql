-- Crew Groups migration
-- Apply in Supabase SQL editor. Fully idempotent (IF NOT EXISTS everywhere).

-- groups table (named subsets of friends)
CREATE TABLE IF NOT EXISTS groups (
    id         UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    name       TEXT        NOT NULL,
    owner_id   UUID        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- group_members table (membership with owner/member roles)
CREATE TABLE IF NOT EXISTS group_members (
    id        UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    group_id  UUID        NOT NULL REFERENCES groups(id)   ON DELETE CASCADE,
    user_id   UUID        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    role      TEXT        NOT NULL DEFAULT 'member',
    joined_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (group_id, user_id)
);

-- group_invites table (pending / accepted / declined invitations from group members)
CREATE TABLE IF NOT EXISTS group_invites (
    id         UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    group_id   UUID        NOT NULL REFERENCES groups(id)   ON DELETE CASCADE,
    inviter_id UUID        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    invitee_id UUID        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    status     TEXT        NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (group_id, invitee_id)
);

-- Optional group context on activities and challenges
ALTER TABLE activities ADD COLUMN IF NOT EXISTS group_id UUID REFERENCES groups(id) ON DELETE SET NULL;
ALTER TABLE challenges ADD COLUMN IF NOT EXISTS group_id UUID REFERENCES groups(id) ON DELETE SET NULL;

-- Indexes
CREATE INDEX IF NOT EXISTS group_members_group_idx  ON group_members (group_id);
CREATE INDEX IF NOT EXISTS group_members_user_idx   ON group_members (user_id);
CREATE INDEX IF NOT EXISTS group_invites_invitee_idx ON group_invites (invitee_id);

-- RLS
ALTER TABLE groups        ENABLE ROW LEVEL SECURITY;
ALTER TABLE group_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE group_invites ENABLE ROW LEVEL SECURITY;

-- SECURITY DEFINER helper avoids recursive RLS when checking group_members
-- from within a group_members policy.
CREATE OR REPLACE FUNCTION is_group_member(p_group_id UUID, p_user_id UUID)
RETURNS BOOLEAN LANGUAGE SQL SECURITY DEFINER STABLE AS $$
    SELECT EXISTS (
        SELECT 1 FROM group_members
        WHERE group_id = p_group_id AND user_id = p_user_id
    );
$$;

-- groups policies
DROP POLICY IF EXISTS "group_member_select" ON groups;
CREATE POLICY "group_member_select" ON groups
    FOR SELECT USING (is_group_member(id, auth.uid()));

DROP POLICY IF EXISTS "group_owner_insert" ON groups;
CREATE POLICY "group_owner_insert" ON groups
    FOR INSERT WITH CHECK (owner_id = auth.uid());

-- group_members policies
DROP POLICY IF EXISTS "gm_select" ON group_members;
CREATE POLICY "gm_select" ON group_members
    FOR SELECT USING (is_group_member(group_id, auth.uid()));

DROP POLICY IF EXISTS "gm_insert" ON group_members;
CREATE POLICY "gm_insert" ON group_members
    FOR INSERT WITH CHECK (
        user_id = auth.uid() AND (
            -- Owner adding themselves at group creation time
            EXISTS (SELECT 1 FROM groups WHERE id = group_members.group_id AND owner_id = auth.uid())
            OR
            -- Invitee joining after accepting an invite
            EXISTS (
                SELECT 1 FROM group_invites
                WHERE group_id  = group_members.group_id
                  AND invitee_id = auth.uid()
                  AND status     = 'accepted'
            )
        )
    );

DROP POLICY IF EXISTS "gm_delete" ON group_members;
CREATE POLICY "gm_delete" ON group_members
    FOR DELETE USING (
        user_id = auth.uid() OR
        EXISTS (SELECT 1 FROM groups WHERE id = group_members.group_id AND owner_id = auth.uid())
    );

-- group_invites policies
DROP POLICY IF EXISTS "gi_select" ON group_invites;
CREATE POLICY "gi_select" ON group_invites
    FOR SELECT USING (invitee_id = auth.uid() OR inviter_id = auth.uid());

DROP POLICY IF EXISTS "gi_insert" ON group_invites;
CREATE POLICY "gi_insert" ON group_invites
    FOR INSERT WITH CHECK (
        inviter_id = auth.uid() AND
        is_group_member(group_id, auth.uid())
    );

DROP POLICY IF EXISTS "gi_update" ON group_invites;
CREATE POLICY "gi_update" ON group_invites
    FOR UPDATE USING (invitee_id = auth.uid());
