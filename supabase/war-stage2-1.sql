-- Glory Verse — Organisasi Tahap 2 (Bagian 1/2: Skema Perang, Arena, Medali, War Fund & Transaksi)
-- Jalankan di Supabase SQL Editor SETELAH supabase/organizations-1.sql & organizations-2.sql.
-- Idempotent & aman dijalankan ulang. Tidak mengubah tabel lama/Region Master/War Safe.

-- 1) Tambah kolom perang pada public.organization_wars
ALTER TABLE public.organization_wars
  ADD COLUMN IF NOT EXISTS opener_org_name       text,
  ADD COLUMN IF NOT EXISTS attacker_country_code text,
  ADD COLUMN IF NOT EXISTS attacker_country_name text,
  ADD COLUMN IF NOT EXISTS defender_country_code text,
  ADD COLUMN IF NOT EXISTS defender_country_name text,
  ADD COLUMN IF NOT EXISTS started_by_uid        text,
  ADD COLUMN IF NOT EXISTS started_by_name       text,
  ADD COLUMN IF NOT EXISTS cost_gold             numeric NOT NULL DEFAULT 7,
  ADD COLUMN IF NOT EXISTS fake_war_count        integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS ends_at               timestamptz,
  ADD COLUMN IF NOT EXISTS attacker_damage       numeric NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS defender_damage       numeric NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS winner_side           text,
  ADD COLUMN IF NOT EXISTS winner_country_code   text,
  ADD COLUMN IF NOT EXISTS winner_country_name   text,
  ADD COLUMN IF NOT EXISTS region_master_uid     text,
  ADD COLUMN IF NOT EXISTS region_master_name    text,
  ADD COLUMN IF NOT EXISTS is_fake_war           boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS settled_at            timestamptz;

-- Perluas CHECK status agar mendukung hasil seri ('draw')
ALTER TABLE public.organization_wars DROP CONSTRAINT IF EXISTS organization_wars_status_check;
ALTER TABLE public.organization_wars
  ADD CONSTRAINT organization_wars_status_check
  CHECK (status IN ('scheduled', 'active', 'won', 'lost', 'draw', 'cancelled'));

ALTER TABLE public.organization_wars DROP CONSTRAINT IF EXISTS organization_wars_winner_side_check;
ALTER TABLE public.organization_wars
  ADD CONSTRAINT organization_wars_winner_side_check
  CHECK (winner_side IS NULL OR winner_side IN ('attacker', 'defender', 'draw'));

-- Aturan 11: maksimal 1 perang aktif per region dan 1 perang aktif per organisasi penyerang
CREATE UNIQUE INDEX IF NOT EXISTS idx_org_wars_one_active_region
  ON public.organization_wars (target_region_id)
  WHERE status = 'active' AND target_region_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS idx_org_wars_one_active_org
  ON public.organization_wars (org_id)
  WHERE status = 'active';

CREATE INDEX IF NOT EXISTS idx_org_wars_status_ends
  ON public.organization_wars (status, ends_at);

-- Perluas CHECK event_type pada organization_alerts untuk kejadian perang
ALTER TABLE public.organization_alerts DROP CONSTRAINT IF EXISTS organization_alerts_event_type_check;
ALTER TABLE public.organization_alerts
  ADD CONSTRAINT organization_alerts_event_type_check
  CHECK (event_type IN (
    'created', 'member_joined', 'member_rejected', 'member_kicked',
    'member_left', 'role_changed', 'leader_transferred', 'settings_updated',
    'war_started', 'war_finished'
  ));

-- 2) Statistik per pemain per perang (leaderboard penyerang & bertahan)
CREATE TABLE IF NOT EXISTS public.war_player_stats (
  war_id              text NOT NULL REFERENCES public.organization_wars(id) ON DELETE CASCADE,
  firebase_uid        text NOT NULL REFERENCES public.player_economy(firebase_uid) ON DELETE CASCADE,
  side                text NOT NULL CHECK (side IN ('attacker', 'defender')),
  display_name        text NOT NULL,
  avatar_url          text,
  country_code        text NOT NULL,
  country_name        text NOT NULL,
  org_id              text REFERENCES public.organizations(id) ON DELETE SET NULL,
  org_name            text,
  hits                integer NOT NULL DEFAULT 0 CHECK (hits >= 0),
  total_damage        numeric NOT NULL DEFAULT 0 CHECK (total_damage >= 0),
  last_org_bonus      numeric NOT NULL DEFAULT 1,
  last_military_bonus numeric NOT NULL DEFAULT 1,
  last_hit_at         timestamptz,
  medal_highest       text,
  medals_earned       jsonb NOT NULL DEFAULT '[]'::jsonb,
  gold_reward         numeric NOT NULL DEFAULT 0 CHECK (gold_reward >= 0),
  gold_paid           numeric NOT NULL DEFAULT 0 CHECK (gold_paid >= 0),
  org_gold_reward     numeric NOT NULL DEFAULT 0 CHECK (org_gold_reward >= 0),
  settled             boolean NOT NULL DEFAULT false,
  PRIMARY KEY (war_id, firebase_uid)
);
CREATE INDEX IF NOT EXISTS idx_war_player_stats_rank
  ON public.war_player_stats (war_id, side, total_damage DESC, last_hit_at ASC);

-- 3) Rekap medali perang pemain (dipakai untuk bonus pangkat militer: +5% per rank s/d +40%)
CREATE TABLE IF NOT EXISTS public.player_war_medals (
  firebase_uid text NOT NULL REFERENCES public.player_economy(firebase_uid) ON DELETE CASCADE,
  medal_tier   text NOT NULL CHECK (medal_tier IN (
    'Private', 'Corporal', 'Sergeant', 'Lieutenant',
    'Captain', 'Major', 'Colonel', 'General'
  )),
  medal_count  integer NOT NULL DEFAULT 0 CHECK (medal_count >= 0),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (firebase_uid, medal_tier)
);

-- 4) Ledger transaksi gold organisasi (tab Financial)
CREATE TABLE IF NOT EXISTS public.organization_transactions (
  id          text PRIMARY KEY,
  org_id      text NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  tx_type     text NOT NULL CHECK (tx_type IN ('war_org_gold')),
  war_id      text REFERENCES public.organization_wars(id) ON DELETE SET NULL,
  player_uid  text,
  player_name text,
  medal_tier  text,
  amount_gold numeric NOT NULL CHECK (amount_gold >= 0),
  note        text NOT NULL DEFAULT '',
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_org_tx_org_created
  ON public.organization_transactions (org_id, created_at DESC);

-- 5) War Fund global (saldo awal = 0 Gold; tidak mengarang saldo awal palsu)
CREATE TABLE IF NOT EXISTS public.war_fund (
  id           text PRIMARY KEY DEFAULT 'global' CHECK (id = 'global'),
  balance_gold numeric NOT NULL DEFAULT 0 CHECK (balance_gold >= 0),
  updated_at   timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.war_fund (id, balance_gold, updated_at)
VALUES ('global', 0, now())
ON CONFLICT (id) DO NOTHING;

-- 6) RLS & Hak Akses: baca publik (SELECT), tulis HANYA lewat service_role RPC
ALTER TABLE public.war_player_stats          ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.player_war_medals         ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.organization_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.war_fund                  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.war_player_stats          FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.player_war_medals         FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.organization_transactions FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.war_fund                  FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE public.war_player_stats          TO anon, authenticated;
GRANT SELECT ON TABLE public.player_war_medals         TO anon, authenticated;
GRANT SELECT ON TABLE public.organization_transactions TO anon, authenticated;
GRANT SELECT ON TABLE public.war_fund                  TO anon, authenticated;

GRANT ALL ON TABLE public.war_player_stats          TO service_role;
GRANT ALL ON TABLE public.player_war_medals         TO service_role;
GRANT ALL ON TABLE public.organization_transactions TO service_role;
GRANT ALL ON TABLE public.war_fund                  TO service_role;

DROP POLICY IF EXISTS "public_select_war_player_stats"          ON public.war_player_stats;
DROP POLICY IF EXISTS "public_select_player_war_medals"         ON public.player_war_medals;
DROP POLICY IF EXISTS "public_select_organization_transactions" ON public.organization_transactions;
DROP POLICY IF EXISTS "public_select_war_fund"                  ON public.war_fund;

CREATE POLICY "public_select_war_player_stats"
  ON public.war_player_stats FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "public_select_player_war_medals"
  ON public.player_war_medals FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "public_select_organization_transactions"
  ON public.organization_transactions FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "public_select_war_fund"
  ON public.war_fund FOR SELECT TO anon, authenticated USING (true);
