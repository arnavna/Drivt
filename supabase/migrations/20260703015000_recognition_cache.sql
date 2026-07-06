-- ============================================================
--  RECOGNITION CACHE — AVOID RE-PAYING FOR IDENTICAL IMAGES
--
--  Keyed only on a hash of the exact (compressed) image bytes sent to the
--  vision API — global/cross-user on purpose: a photo's hash isn't
--  owner-specific, and sharing hits across users only increases the hit
--  rate for retries, refreshes, and accidental duplicate uploads. Stores
--  no image bytes and no user identifier — just the hash, the parsed
--  result, and lightweight cost-visibility metadata.
-- ============================================================

create table recognition_cache (
  id                    uuid primary key default gen_random_uuid(),
  image_hash            text not null unique,
  recognition_json      jsonb not null,
  model_used            text,
  detail_level          text,
  compressed_image_size integer,
  token_usage           integer,
  estimated_cost        numeric(10, 6),
  created_at            timestamptz not null default now()
);

alter table recognition_cache enable row level security;

create policy "recognition_cache: read for authenticated"
  on recognition_cache for select to authenticated using (true);

create policy "recognition_cache: insert for authenticated"
  on recognition_cache for insert to authenticated with check (true);
