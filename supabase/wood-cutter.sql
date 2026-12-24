-- ============================================================================
-- Glory Verse — Wood Cutter Economy Engine (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor.
-- Aman dijalankan ulang (idempotent): tidak menggandakan dan tidak mereset
-- stok, kuota, saldo, atau inventaris yang sudah berubah karena pemain bekerja.
-- ============================================================================

-- 1. TABEL SKEMA (semua angka desimal memakai numeric, bukan float)
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.region_resources (
  region_id       text NOT NULL,
  resource_type   text NOT NULL,
  max_stock       numeric NOT NULL DEFAULT 50 CHECK (max_stock > 0),
  stock_remaining numeric NOT NULL CHECK (stock_remaining >= 0 AND stock_remaining <= max_stock),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (region_id, resource_type)
);

CREATE TABLE IF NOT EXISTS public.companies (
  id           text PRIMARY KEY,
  name         text NOT NULL,
  balance_gold numeric NOT NULL DEFAULT 0 CHECK (balance_gold >= 0),
  active       boolean NOT NULL DEFAULT true,
  updated_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.production_licenses (
  id              text PRIMARY KEY,
  company_id      text NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
  resource_type   text NOT NULL,
  quota_total     numeric NOT NULL DEFAULT 500 CHECK (quota_total > 0),
  quota_remaining numeric NOT NULL CHECK (quota_remaining >= 0 AND quota_remaining <= quota_total),
  active          boolean NOT NULL DEFAULT true,
  updated_at      timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.company_inventory (
  company_id    text NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
  resource_type text NOT NULL,
  amount        numeric NOT NULL DEFAULT 0 CHECK (amount >= 0),
  updated_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (company_id, resource_type)
);

CREATE TABLE IF NOT EXISTS public.workplaces (
  id            text PRIMARY KEY,
  company_id    text NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
  region_id     text NOT NULL,
  resource_type text NOT NULL,
  wage_per_hour numeric NOT NULL DEFAULT 0 CHECK (wage_per_hour >= 0 AND wage_per_hour <= 10000),
  base_output   numeric NOT NULL DEFAULT 10 CHECK (base_output > 0),
  shift_hours   numeric NOT NULL DEFAULT 4 CHECK (shift_hours > 0),
  active        boolean NOT NULL DEFAULT true,
  updated_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.player_economy (
  firebase_uid    text PRIMARY KEY CHECK (firebase_uid ~ '^[a-zA-Z0-9_-]{1,128}$'),
  energy          numeric NOT NULL DEFAULT 100 CHECK (energy >= 0 AND energy <= 100),
  gold            numeric NOT NULL DEFAULT 10 CHECK (gold >= 0),
  economic_score  numeric NOT NULL DEFAULT 0 CHECK (economic_score >= 0),
  gathering_skill numeric NOT NULL DEFAULT 0 CHECK (gathering_skill >= 0 AND gathering_skill <= 100),
  country_bonus   numeric NOT NULL DEFAULT 0,
  org_bonus       numeric NOT NULL DEFAULT 0 CHECK (org_bonus >= 0 AND org_bonus <= 500),
  updated_at      timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.work_shifts (
  id                    text PRIMARY KEY,
  firebase_uid          text NOT NULL REFERENCES public.player_economy(firebase_uid) ON DELETE CASCADE,
  workplace_id          text NOT NULL REFERENCES public.workplaces(id) ON DELETE RESTRICT,
  utc_date              date NOT NULL,
  slot                  smallint NOT NULL CHECK (slot IN (1, 2)),
  prod_pct              numeric NOT NULL CHECK (prod_pct >= 0),
  formula_output        numeric NOT NULL CHECK (formula_output >= 0),
  actual_output         numeric NOT NULL CHECK (actual_output >= 0),
  wage_paid_gold        numeric NOT NULL CHECK (wage_paid_gold >= 0),
  stock_before          numeric NOT NULL CHECK (stock_before >= 0),
  stock_after           numeric NOT NULL CHECK (stock_after >= 0),
  quota_before          numeric NOT NULL CHECK (quota_before >= 0),
  quota_after           numeric NOT NULL CHECK (quota_after >= 0),
  inventory_after       numeric NOT NULL CHECK (inventory_after >= 0),
  company_balance_after numeric NOT NULL CHECK (company_balance_after >= 0),
  energy_before         numeric NOT NULL CHECK (energy_before >= 0),
  energy_after          numeric NOT NULL CHECK (energy_after >= 0),
  gold_before           numeric NOT NULL CHECK (gold_before >= 0),
  gold_after            numeric NOT NULL CHECK (gold_after >= 0),
  created_at            timestamptz NOT NULL DEFAULT now(),
  UNIQUE (firebase_uid, utc_date, slot)
);

CREATE INDEX IF NOT EXISTS idx_work_shifts_uid_date
  ON public.work_shifts (firebase_uid, utc_date);

-- 2. SEED DATA UJI (IDEMPOTENT — ON CONFLICT DO NOTHING)
-- Aman dijalankan ulang: tidak mereset stok, kuota, saldo, atau inventaris.
-- ============================================================================

INSERT INTO public.region_resources (region_id, resource_type, max_stock, stock_remaining)
VALUES
  ('reg_id_capital', 'wood', 50, 50),
  ('reg_id_bandung', 'wood', 15, 15)
ON CONFLICT (region_id, resource_type) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_wc_test', 'Nusantara Timber Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_wc_test_wood', 'comp_wc_test', 'wood', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_wc_test', 'wood', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_wc_test_reg_id_capital_wood_1', 'comp_wc_test', 'reg_id_capital', 'wood', 1.5, 10, 4, true),
  ('comp_wc_test_reg_id_bandung_wood_1', 'comp_wc_test', 'reg_id_bandung', 'wood', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;

-- 3. FUNGSI TRANSAKSI ATOMIK work_shift (HANYA UNTUK service_role)
-- Rumus terkunci:
--   PROD        = (Energy * 0.45) + (EconomicScore * 0.30) + (SkillGathering * 0.25) + BonusNegara + BonusOrg
--   HasilRumus  = 10 * (PROD / 100) * (StokRegion / 100)
--   HasilAktual = min(HasilRumus, StokRegion, KuotaLicence)
--   Upah        = wage_per_hour * shift_hours * (PROD / 100)
--                 (sama persis dengan frontend saat ini: Energy 65, PROD 29.25%,
--                  stok 50, upah 1.5/jam -> Hasil 1.46 Wood, Upah 1.76 Gold)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.work_shift(
  p_firebase_uid text,
  p_workplace_id text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_utc_date        date;
  v_shift_count     integer;
  v_slot            smallint;
  v_shift_id        text;

  v_wp              public.workplaces%ROWTYPE;
  v_comp            public.companies%ROWTYPE;
  v_rr              public.region_resources%ROWTYPE;
  v_lic             public.production_licenses%ROWTYPE;
  v_inv             public.company_inventory%ROWTYPE;
  v_player          public.player_economy%ROWTYPE;

  v_prod_raw        numeric;
  v_prod_pct        numeric;
  v_formula_output  numeric;
  v_actual_output   numeric;
  v_wage_paid       numeric;

  v_stock_after     numeric;
  v_quota_after     numeric;
  v_comp_bal_after  numeric;
  v_inv_after       numeric;
  v_energy_after    numeric;
  v_gold_after      numeric;
  v_eco_after       numeric;
  v_skill_after     numeric;
BEGIN
  -- Validasi input dasar
  IF p_firebase_uid IS NULL OR btrim(p_firebase_uid) = '' OR p_firebase_uid !~ '^[a-zA-Z0-9_-]{1,128}$' THEN
    RAISE EXCEPTION 'UID pemain tidak valid.';
  END IF;

  IF p_workplace_id IS NULL OR btrim(p_workplace_id) = '' THEN
    RAISE EXCEPTION 'ID workplace tidak valid.';
  END IF;

  -- Ambil tanggal UTC dari server database (BUKAN dari browser)
  v_utc_date := (now() AT TIME ZONE 'UTC')::date;

  -- 1) Kunci baris workplace
  SELECT * INTO v_wp
  FROM public.workplaces
  WHERE id = p_workplace_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Workplace % tidak ditemukan.', p_workplace_id;
  END IF;

  IF v_wp.active IS NOT TRUE THEN
    RAISE EXCEPTION 'Workplace sedang tidak aktif.';
  END IF;

  -- 2) Kunci baris player_economy (cegah klik ganda / race condition per pemain)
  SELECT * INTO v_player
  FROM public.player_economy
  WHERE firebase_uid = p_firebase_uid
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Data ekonomi pemain belum diinisialisasi.';
  END IF;

  -- 3) Kunci baris perusahaan
  SELECT * INTO v_comp
  FROM public.companies
  WHERE id = v_wp.company_id
  FOR UPDATE;

  IF NOT FOUND OR v_comp.active IS NOT TRUE THEN
    RAISE EXCEPTION 'Perusahaan sedang tidak aktif atau tidak ditemukan.';
  END IF;

  -- 4) Kunci baris stok resource region
  SELECT * INTO v_rr
  FROM public.region_resources
  WHERE region_id = v_wp.region_id
    AND resource_type = v_wp.resource_type
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Stok resource region (%) tidak ditemukan.', v_wp.region_id;
  END IF;

  -- 5) Kunci baris licence produksi aktif milik perusahaan untuk resource ini
  SELECT * INTO v_lic
  FROM public.production_licenses
  WHERE company_id = v_wp.company_id
    AND resource_type = v_wp.resource_type
    AND active = true
  ORDER BY quota_remaining DESC, id ASC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Licence produksi aktif untuk perusahaan tidak ditemukan.';
  END IF;

  -- 6) Pastikan baris inventaris company ada, lalu kunci barisnya
  INSERT INTO public.company_inventory (company_id, resource_type, amount)
  VALUES (v_wp.company_id, v_wp.resource_type, 0)
  ON CONFLICT (company_id, resource_type) DO NOTHING;

  SELECT * INTO v_inv
  FROM public.company_inventory
  WHERE company_id = v_wp.company_id
    AND resource_type = v_wp.resource_type
  FOR UPDATE;

  -- 7) Cek batas shift per hari UTC di server (maksimal 2 shift)
  SELECT COUNT(*)::integer INTO v_shift_count
  FROM public.work_shifts
  WHERE firebase_uid = p_firebase_uid
    AND utc_date = v_utc_date;

  IF v_shift_count >= 2 THEN
    RAISE EXCEPTION 'Batas shift hari ini sudah tercapai (maksimal 2 shift per hari UTC).';
  END IF;

  v_slot := (v_shift_count + 1)::smallint;
  v_shift_id := 'shift_' || p_firebase_uid || '_' || to_char(v_utc_date, 'YYYY-MM-DD') || '_' || v_slot::text;

  IF EXISTS (SELECT 1 FROM public.work_shifts WHERE id = v_shift_id) THEN
    RAISE EXCEPTION 'Shift ini sudah diproses (%).', v_shift_id;
  END IF;

  -- 8) Cek syarat Energy, Stok, dan Kuota
  IF v_player.energy < 40 THEN
    RAISE EXCEPTION 'Energy Anda di bawah 40%% (% tersedia). Pulihkan Energy terlebih dahulu.', ROUND(v_player.energy, 2);
  END IF;

  IF v_rr.stock_remaining <= 0 THEN
    RAISE EXCEPTION 'Stok resource region habis (0).';
  END IF;

  IF v_lic.quota_remaining <= 0 THEN
    RAISE EXCEPTION 'Kuota licence produksi company habis (0).';
  END IF;

  -- 9) Hitung produksi & upah memakai rumus terkunci (tipe numeric)
  v_prod_raw := (v_player.energy * 0.45)
              + (v_player.economic_score * 0.30)
              + (v_player.gathering_skill * 0.25)
              + v_player.country_bonus
              + v_player.org_bonus;
  v_prod_pct := ROUND(GREATEST(0::numeric, v_prod_raw), 2);

  v_formula_output := ROUND(
    GREATEST(0::numeric, v_wp.base_output * (v_prod_pct / 100::numeric) * (v_rr.stock_remaining / 100::numeric)),
    2
  );

  v_actual_output := ROUND(
    GREATEST(0::numeric, LEAST(v_formula_output, v_rr.stock_remaining, v_lic.quota_remaining)),
    2
  );

  v_wage_paid := ROUND(
    GREATEST(0::numeric, v_wp.wage_per_hour * v_wp.shift_hours * (v_prod_pct / 100::numeric)),
    2
  );

  -- Jika hasil terpotong stok/kuota lebih kecil dari rumus, upah disesuaikan proporsional
  IF v_formula_output > 0 AND v_actual_output < v_formula_output THEN
    v_wage_paid := ROUND(GREATEST(0::numeric, v_wage_paid * (v_actual_output / v_formula_output)), 2);
  END IF;

  IF v_comp.balance_gold < v_wage_paid THEN
    RAISE EXCEPTION 'Saldo company tidak cukup untuk membayar upah (% Gold dibutuhkan, saldo % Gold).',
      ROUND(v_wage_paid, 2), ROUND(v_comp.balance_gold, 2);
  END IF;

  -- 10) Nilai sesudah shift (semua numeric desimal dipertahankan)
  v_stock_after    := ROUND(GREATEST(0::numeric, v_rr.stock_remaining - v_actual_output), 2);
  v_quota_after    := ROUND(GREATEST(0::numeric, v_lic.quota_remaining - v_actual_output), 2);
  v_comp_bal_after := ROUND(GREATEST(0::numeric, v_comp.balance_gold - v_wage_paid), 2);
  v_inv_after      := ROUND(v_inv.amount + v_actual_output, 2);
  v_energy_after   := ROUND(GREATEST(0::numeric, v_player.energy - 20), 2);
  v_gold_after     := ROUND(v_player.gold + v_wage_paid, 2);
  v_eco_after      := v_player.economic_score + 1;
  v_skill_after    := LEAST(100::numeric, v_player.gathering_skill + 1);

  -- 11) Update semua tabel secara atomik dalam satu transaksi Postgres
  UPDATE public.region_resources
  SET stock_remaining = v_stock_after,
      updated_at = now()
  WHERE region_id = v_wp.region_id
    AND resource_type = v_wp.resource_type;

  UPDATE public.production_licenses
  SET quota_remaining = v_quota_after,
      updated_at = now()
  WHERE id = v_lic.id;

  UPDATE public.companies
  SET balance_gold = v_comp_bal_after,
      updated_at = now()
  WHERE id = v_comp.id;

  UPDATE public.company_inventory
  SET amount = v_inv_after,
      updated_at = now()
  WHERE company_id = v_wp.company_id
    AND resource_type = v_wp.resource_type;

  UPDATE public.player_economy
  SET energy = v_energy_after,
      gold = v_gold_after,
      economic_score = v_eco_after,
      gathering_skill = v_skill_after,
      updated_at = now()
  WHERE firebase_uid = p_firebase_uid;

  INSERT INTO public.work_shifts (
    id, firebase_uid, workplace_id, utc_date, slot,
    prod_pct, formula_output, actual_output, wage_paid_gold,
    stock_before, stock_after, quota_before, quota_after,
    inventory_after, company_balance_after,
    energy_before, energy_after, gold_before, gold_after
  ) VALUES (
    v_shift_id, p_firebase_uid, v_wp.id, v_utc_date, v_slot,
    v_prod_pct, v_formula_output, v_actual_output, v_wage_paid,
    v_rr.stock_remaining, v_stock_after, v_lic.quota_remaining, v_quota_after,
    v_inv_after, v_comp_bal_after,
    v_player.energy, v_energy_after, v_player.gold, v_gold_after
  );

  RETURN jsonb_build_object(
    'shift_id', v_shift_id,
    'workplace_id', v_wp.id,
    'region_id', v_wp.region_id,
    'resource_type', v_wp.resource_type,
    'utc_date', to_char(v_utc_date, 'YYYY-MM-DD'),
    'slot', v_slot,
    'prod', v_prod_pct,
    'formula_output', v_formula_output,
    'hasil', v_actual_output,
    'upah', v_wage_paid,
    'stok_sebelum', v_rr.stock_remaining,
    'stok_sesudah', v_stock_after,
    'kuota_sebelum', v_lic.quota_remaining,
    'kuota_sesudah', v_quota_after,
    'saldo_company_sesudah', v_comp_bal_after,
    'inventaris_sesudah', v_inv_after,
    'gold_sesudah', v_gold_after,
    'energy_sesudah', v_energy_after,
    'economic_score_sesudah', v_eco_after,
    'gathering_skill_sesudah', v_skill_after,
    'pohon_tumbang', FLOOR(v_actual_output)
  );
END;
$$;

-- 4. KEAMANAN: RLS & HAK AKSES
-- Publishable/anon HANYA boleh SELECT 5 tabel tampilan.
-- Anon TIDAK boleh insert/update/delete tabel apa pun.
-- work_shift HANYA boleh dipanggil oleh service_role.
-- ============================================================================

ALTER TABLE public.region_resources    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.companies           ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.production_licenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.company_inventory   ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workplaces          ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.player_economy      ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_shifts         ENABLE ROW LEVEL SECURITY;

-- Reset izin dasar
REVOKE ALL ON TABLE public.region_resources    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.companies           FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.production_licenses FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.company_inventory   FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.workplaces          FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.player_economy      FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.work_shifts         FROM PUBLIC, anon, authenticated;

-- Izinkan SELECT hanya untuk 5 tabel tampilan publik
GRANT SELECT ON TABLE public.region_resources    TO anon, authenticated;
GRANT SELECT ON TABLE public.companies           TO anon, authenticated;
GRANT SELECT ON TABLE public.production_licenses TO anon, authenticated;
GRANT SELECT ON TABLE public.company_inventory   TO anon, authenticated;
GRANT SELECT ON TABLE public.workplaces          TO anon, authenticated;

-- Beri izin penuh hanya ke service_role (Edge Function)
GRANT ALL ON TABLE public.region_resources    TO service_role;
GRANT ALL ON TABLE public.companies           TO service_role;
GRANT ALL ON TABLE public.production_licenses TO service_role;
GRANT ALL ON TABLE public.company_inventory   TO service_role;
GRANT ALL ON TABLE public.workplaces          TO service_role;
GRANT ALL ON TABLE public.player_economy      TO service_role;
GRANT ALL ON TABLE public.work_shifts         TO service_role;

-- Hapus policy lama jika file dijalankan ulang
DROP POLICY IF EXISTS "public_select_region_resources"    ON public.region_resources;
DROP POLICY IF EXISTS "public_select_companies"           ON public.companies;
DROP POLICY IF EXISTS "public_select_production_licenses" ON public.production_licenses;
DROP POLICY IF EXISTS "public_select_company_inventory"   ON public.company_inventory;
DROP POLICY IF EXISTS "public_select_workplaces"          ON public.workplaces;

-- Policy SELECT publik untuk 5 tabel tampilan
CREATE POLICY "public_select_region_resources"
  ON public.region_resources FOR SELECT TO anon, authenticated USING (true);

CREATE POLICY "public_select_companies"
  ON public.companies FOR SELECT TO anon, authenticated USING (true);

CREATE POLICY "public_select_production_licenses"
  ON public.production_licenses FOR SELECT TO anon, authenticated USING (true);

CREATE POLICY "public_select_company_inventory"
  ON public.company_inventory FOR SELECT TO anon, authenticated USING (true);

CREATE POLICY "public_select_workplaces"
  ON public.workplaces FOR SELECT TO anon, authenticated USING (true);

-- Kunci eksekusi fungsi work_shift: HANYA service_role
REVOKE EXECUTE ON FUNCTION public.work_shift(text, text) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.work_shift(text, text) TO service_role;
