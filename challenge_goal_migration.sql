-- challenge_goal_migration.sql
-- Run this in the Supabase SQL Editor once.
-- Adds the goal_count column to challenges so each challenge can define
-- its own target (e.g. "Spot 15 cars"). Defaults to 15 if unset.
-- The Swift model decodes this as optional and falls back to 15 if nil,
-- so existing rows and un-migrated environments still work.

alter table challenges
    add column if not exists goal_count int not null default 15;

-- Seed an example active challenge if none exists yet.
-- Remove or replace this with real data after the first real challenge is created.
insert into challenges (type, title, starts_at, ends_at, is_active, goal_count)
select
    'car_spotting',
    'Car Spotting',
    date_trunc('week', now()),
    date_trunc('week', now()) + interval '7 days',
    true,
    15
where not exists (select 1 from challenges where is_active = true);
