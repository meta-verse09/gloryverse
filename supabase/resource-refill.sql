-- ============================================================================
-- Glory Verse — Periodic Lazy Resource Refill Migration (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
--
-- ATURAN TERKUNCI:
--   1. Jadwal refill tetap (UTC, bukan waktu lokal player):
--        - Tanggal 1 jam 00:00 UTC setiap bulan
--        - Tanggal 15 jam 12:00 UTC setiap bulan
--   2. Sisa stok lama TIDAK ditambah. Saat refill, stock_remaining langsung
--      di-reset ke max_stock (capital > region biasa, mis. 50 vs 15).
--      Angka max_stock yang sudah ada TIDAK diubah.
--   3. Hanya berlaku untuk 13 resource Gathering & Extraction:
--        Gathering (7):  cereal, coffee, cotton, herbs, vegetables, grapes, wood
--        Extraction (6): coal, iron, oil, sand, stone, uranium
--   4. Mekanisme LAZY (tanpa cron):
--        - Saat stok dibaca (RPC publik refill_region_resources)
--        - Saat pemain mulai shift (di dalam transaksi atomik public.work_shift)
--   5. IDEMPOTENT:
--        Kolom region_resources.last_refill_at menyimpan TIMESTAMP JADWAL
--        (bukan now()). Satu jadwal hanya diterapkan 1x per region per resource.
--        Jika player offline melewati 2 jadwal sekaligus, stok tetap di-reset
--        ke penuh 1x saja (bukan dobel).
--
-- Aman dijalankan ulang (idempotent).
-- ============================================================================

-- 1. TAMBAHKAN KOLOM last_refill_at PADA public.region_resources
-- ============================================================================

ALTER TABLE public.region_resources
  ADD COLUMN IF NOT EXISTS last_refill_at timestamptz;

-- 2. FUNGSI HELPER JADWAL REFILL (100% UTC, IMMUTABLE)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_latest_resource_refill_slot(
  p_now timestamptz DEFAULT now()
)
RETURNS timestamptz
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public, pg_temp
AS $$
DECLARE
  v_utc   timestamp without time zone;
  v_slot1 timestamp without time zone;
  v_slot2 timestamp without time zone;
BEGIN
  v_utc   := COALESCE(p_now, now()) AT TIME ZONE 'UTC';
  v_slot1 := date_trunc('month', v_utc);
  v_slot2 := v_slot1 + interval '14 days 12 hours'; -- Tanggal 15 jam 12:00 UTC

  IF v_utc >= v_slot2 THEN
    RETURN v_slot2 AT TIME ZONE 'UTC';
  ELSE
    RETURN v_slot1 AT TIME ZONE 'UTC';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_next_resource_refill_slot(
  p_now timestamptz DEFAULT now()
)
RETURNS timestamptz
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public, pg_temp
AS $$
DECLARE
  v_utc        timestamp without time zone;
  v_slot1      timestamp without time zone;
  v_slot2      timestamp without time zone;
  v_next_month timestamp without time zone;
BEGIN
  v_utc        := COALESCE(p_now, now()) AT TIME ZONE 'UTC';
  v_slot1      := date_trunc('month', v_utc);
  v_slot2      := v_slot1 + interval '14 days 12 hours'; -- Tanggal 15 jam 12:00 UTC
  v_next_month := v_slot1 + interval '1 month';           -- Tanggal 1 bulan depan 00:00 UTC

  IF v_utc < v_slot2 THEN
    RETURN v_slot2 AT TIME ZONE 'UTC';
  ELSE
    RETURN v_next_month AT TIME ZONE 'UTC';
  END IF;
END;
$$;

-- Backfill baris lama yang belum punya last_refill_at ke jadwal siklus aktif
-- saat migrasi dijalankan, agar tidak mendadak me-reset stok tengah siklus.
UPDATE public.region_resources
SET last_refill_at = public.get_latest_resource_refill_slot(now())
WHERE last_refill_at IS NULL
  AND lower(resource_type) IN (
    'cereal', 'coffee', 'cotton', 'herbs', 'vegetables', 'grapes', 'wood',
    'coal', 'iron', 'oil', 'sand', 'stone', 'uranium'
  );

-- 3. RPC LAZY REFILL (DIPANGGIL SAAT STOK DIBACA — AMAN & IDEMPOTENT)
--    Tidak menerima parameter waktu atau angka stok dari client:
--    selalu memakai waktu UTC server (now()) dan nilai max_stock di database.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.refill_region_resources(
  p_resource_type text DEFAULT NULL,
  p_region_id     text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_req_resource text;
  v_req_region   text;
  v_due_slot     timestamptz;
  v_next_slot    timestamptz;
  v_count        integer := 0;
  v_rows         jsonb   := '[]'::jsonb;
BEGIN
  IF p_resource_type IS NOT NULL AND btrim(p_resource_type) <> '' THEN
    v_req_resource := lower(btrim(p_resource_type));
    IF v_req_resource !~ '^[a-z0-9_]{1,40}$' THEN
      RAISE EXCEPTION 'Parameter resource_type tidak valid.';
    END IF;
  END IF;

  IF p_region_id IS NOT NULL AND btrim(p_region_id) <> '' THEN
    v_req_region := lower(btrim(p_region_id));
    IF v_req_region !~ '^[a-z0-9_-]{1,64}$' THEN
      RAISE EXCEPTION 'Parameter region_id tidak valid.';
    END IF;
  END IF;

  v_due_slot  := public.get_latest_resource_refill_slot(now());
  v_next_slot := public.get_next_resource_refill_slot(now());

  WITH updated AS (
    UPDATE public.region_resources rr
    SET stock_remaining = rr.max_stock,
        last_refill_at  = v_due_slot,
        updated_at      = now()
    WHERE lower(rr.resource_type) IN (
        'cereal', 'coffee', 'cotton', 'herbs', 'vegetables', 'grapes', 'wood',
        'coal', 'iron', 'oil', 'sand', 'stone', 'uranium'
      )
      AND (v_req_resource IS NULL OR lower(rr.resource_type) = v_req_resource)
      AND (v_req_region   IS NULL OR lower(rr.region_id)     = v_req_region)
      AND (rr.last_refill_at IS NULL OR rr.last_refill_at < v_due_slot)
    RETURNING
      rr.region_id,
      rr.resource_type,
      rr.max_stock,
      rr.stock_remaining,
      rr.last_refill_at
  )
  SELECT
    COUNT(*)::integer,
    COALESCE(jsonb_agg(jsonb_build_object(
      'region_id', region_id,
      'resource_type', resource_type,
      'max_stock', max_stock,
      'stock_remaining', stock_remaining,
      'last_refill_at', to_char(last_refill_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
    )), '[]'::jsonb)
  INTO v_count, v_rows
  FROM updated;

  RETURN jsonb_build_object(
    'ok', true,
    'refilled_count', v_count,
    'due_slot_utc', to_char(v_due_slot AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'next_refill_utc', to_char(v_next_slot AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'refilled', v_rows
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.get_latest_resource_refill_slot(timestamptz) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.get_next_resource_refill_slot(timestamptz)   FROM PUBLIC;
GRANT  EXECUTE ON FUNCTION public.get_latest_resource_refill_slot(timestamptz) TO anon, authenticated, service_role;
GRANT  EXECUTE ON FUNCTION public.get_next_resource_refill_slot(timestamptz)   TO anon, authenticated, service_role;

REVOKE EXECUTE ON FUNCTION public.refill_region_resources(text, text) FROM PUBLIC;
GRANT  EXECUTE ON FUNCTION public.refill_region_resources(text, text) TO anon, authenticated, service_role;

-- 4. PERBARUI public.work_shift AGAR MENJALANKAN LAZY REFILL ATOMIK
--    SEBELUM MENGHITUNG HASIL & MEMOTONG STOK SHIFT.
--    Seluruh rumus, biaya energi, upah, kuota lisensi, dan batas 2x/hari UTC
--    dipertahankan 100% sama persis dengan versi produksi sebelumnya.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.work_shift(
  p_firebase_uid  text,
  p_workplace_id  text,
  p_resource_type text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_now             timestamptz;
  v_utc_date        date;
  v_due_refill      timestamptz;
  v_next_refill     timestamptz;
  v_refill_applied  boolean := false;

  v_shift_count     integer;
  v_slot            smallint;
  v_shift_id        text;
  v_req_resource    text;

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

  IF p_resource_type IS NOT NULL AND btrim(p_resource_type) <> '' THEN
    v_req_resource := lower(btrim(p_resource_type));
    IF v_req_resource !~ '^[a-z0-9_]{1,40}$' THEN
      RAISE EXCEPTION 'Parameter resource_type tidak valid.';
    END IF;
  ELSE
    v_req_resource := NULL;
  END IF;

  -- Ambil waktu UTC dari server database (BUKAN dari browser)
  v_now         := now();
  v_utc_date    := (v_now AT TIME ZONE 'UTC')::date;
  v_due_refill  := public.get_latest_resource_refill_slot(v_now);
  v_next_refill := public.get_next_resource_refill_slot(v_now);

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

  -- Validasi resource_type jika pemanggil menyertakannya
  IF v_req_resource IS NOT NULL AND lower(v_wp.resource_type) <> v_req_resource THEN
    RAISE EXCEPTION 'Resource workplace (%) tidak cocok dengan permintaan (%).', v_wp.resource_type, v_req_resource;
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
    RAISE EXCEPTION 'Stok resource region (%) untuk % tidak ditemukan.', v_wp.region_id, v_wp.resource_type;
  END IF;

  -- 4b) LAZY REFILL (idempotent, reset ke max_stock 1x per jadwal UTC)
  IF lower(v_rr.resource_type) IN (
       'cereal', 'coffee', 'cotton', 'herbs', 'vegetables', 'grapes', 'wood',
       'coal', 'iron', 'oil', 'sand', 'stone', 'uranium'
     )
     AND (v_rr.last_refill_at IS NULL OR v_rr.last_refill_at < v_due_refill)
  THEN
    UPDATE public.region_resources
    SET stock_remaining = v_rr.max_stock,
        last_refill_at  = v_due_refill,
        updated_at      = v_now
    WHERE region_id = v_rr.region_id
      AND resource_type = v_rr.resource_type
    RETURNING * INTO v_rr;

    v_refill_applied := true;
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
    RAISE EXCEPTION 'Licence produksi aktif (%) untuk perusahaan tidak ditemukan.', v_wp.resource_type;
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
    RAISE EXCEPTION 'Stok resource region (%) habis (0).', v_wp.resource_type;
  END IF;

  IF v_lic.quota_remaining <= 0 THEN
    RAISE EXCEPTION 'Kuota licence produksi (%) company habis (0).', v_wp.resource_type;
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
      updated_at = v_now
  WHERE region_id = v_wp.region_id
    AND resource_type = v_wp.resource_type;

  UPDATE public.production_licenses
  SET quota_remaining = v_quota_after,
      updated_at = v_now
  WHERE id = v_lic.id;

  UPDATE public.companies
  SET balance_gold = v_comp_bal_after,
      updated_at = v_now
  WHERE id = v_comp.id;

  UPDATE public.company_inventory
  SET amount = v_inv_after,
      updated_at = v_now
  WHERE company_id = v_wp.company_id
    AND resource_type = v_wp.resource_type;

  UPDATE public.player_economy
  SET energy = v_energy_after,
      gold = v_gold_after,
      economic_score = v_eco_after,
      gathering_skill = v_skill_after,
      updated_at = v_now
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
    'pohon_tumbang', FLOOR(v_actual_output),
    'refill_applied', v_refill_applied,
    'last_refill_at', to_char(v_rr.last_refill_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'next_refill_at', to_char(v_next_refill AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  );
END;
$$;

-- Kunci eksekusi fungsi work_shift: HANYA service_role
REVOKE EXECUTE ON FUNCTION public.work_shift(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.work_shift(text, text, text) TO service_role;

-- ============================================================================
-- CATATAN UJI CEPAT DI SQL EDITOR (OPSIONAL, JANGAN JALANKAN DI PRODUKSI):
--   UPDATE public.region_resources
--     SET stock_remaining = 3, last_refill_at = '2026-12-01T00:00:00Z'
--     WHERE region_id = 'reg_id_capital' AND resource_type = 'wood';
--   SELECT public.refill_region_resources('wood', 'reg_id_capital');
--   -- Cek ulang (idempotent -> refilled_count harus 0):
--   SELECT public.refill_region_resources('wood', 'reg_id_capital');
-- ============================================================================
