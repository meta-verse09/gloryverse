-- ============================================================================
-- Glory Verse — Daily Region Weather System for Gathering (Supabase Postgres)
-- Jalankan file ini di Supabase Dashboard -> SQL Editor (SETELAH resource-refill.sql).
--
-- ATURAN TERKUNCI:
--   1. Cuaca ditentukan per region per hari berdasarkan tanggal UTC server.
--      Region berbeda boleh memiliki cuaca berbeda pada hari yang sama.
--   2. Hanya mempengaruhi hasil panen Gathering (7 resource):
--        cereal, coffee, cotton, herbs, vegetables, grapes, wood
--      Extraction (6) & kategori lain TIDAK terpengaruh (pengali selalu 100%).
--   3. Energi shift TIDAK berubah (-20%/shift tetap sama persis).
--   4. Pengali cuaca terkunci:
--        cerah       -> 110% (1.10)
--        berawan     -> 100% (1.00)
--        hujan       ->  85% (0.85)
--        hujan_lebat ->  70% (0.70)
--        kemarau     ->  60% (0.60)
--   5. Hasil aktual = MIN(hasil_normal * pengali_cuaca, stok_region, kuota_lisensi).
--      Stok region berkurang sebesar HASIL AKTUAL yang diterima player.
--   6. Prakiraan besok: ~70% tepat, ~30% meleset 1 tingkat ke cuaca terdekat.
--      Saat shift berjalan, sistem SELALU memakai cuaca AKTUAL hari ini,
--      BUKAN prakiraan.
--   7. Stabil & tidak bisa diacak dengan refresh:
--      - Penentuan di server memakai hash deterministik md5(region_id || utc_date).
--      - Hasil disimpan sekali ke public.region_weather (PK: region_id, utc_date)
--        dengan ON CONFLICT DO NOTHING sehingga identik untuk semua player.
--      - RPC publik get_region_weather TIDAK membocorkan cuaca aktual besok,
--        hanya mengembalikan cuaca aktual hari ini + prakiraan besok.
--   8. Seluruh mekanisme Lazy Refill dari supabase/resource-refill.sql
--      dipertahankan 100% utuh di dalam public.work_shift.
--
-- Aman dijalankan ulang (idempotent).
-- ============================================================================

-- 1. TABEL public.region_weather
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.region_weather (
  region_id       text NOT NULL CHECK (region_id ~ '^[a-z0-9_-]{1,64}$'),
  utc_date        date NOT NULL,
  weather_code    text NOT NULL CHECK (weather_code IN ('cerah', 'berawan', 'hujan', 'hujan_lebat', 'kemarau')),
  multiplier_pct  numeric NOT NULL CHECK (multiplier_pct IN (110, 100, 85, 70, 60)),
  forecast_code   text NOT NULL CHECK (forecast_code IN ('cerah', 'berawan', 'hujan', 'hujan_lebat', 'kemarau')),
  created_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (region_id, utc_date)
);

CREATE INDEX IF NOT EXISTS idx_region_weather_date
  ON public.region_weather (utc_date);

-- 2. HELPER DETERMINISTIK CUACA & PRAKIRAAN (SERVER-SIDE, UTC)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.weather_code_by_index(p_idx integer)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = public, pg_temp
AS $$
  SELECT CASE GREATEST(0, LEAST(4, p_idx))
    WHEN 0 THEN 'cerah'
    WHEN 1 THEN 'berawan'
    WHEN 2 THEN 'hujan'
    WHEN 3 THEN 'hujan_lebat'
    ELSE 'kemarau'
  END;
$$;

CREATE OR REPLACE FUNCTION public.weather_label_by_code(p_code text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = public, pg_temp
AS $$
  SELECT CASE lower(COALESCE(p_code, ''))
    WHEN 'cerah'       THEN 'Cerah'
    WHEN 'berawan'     THEN 'Berawan'
    WHEN 'hujan'       THEN 'Hujan'
    WHEN 'hujan_lebat' THEN 'Hujan Lebat'
    WHEN 'kemarau'     THEN 'Kemarau'
    ELSE 'Berawan'
  END;
$$;

CREATE OR REPLACE FUNCTION public.weather_multiplier_by_code(p_code text)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = public, pg_temp
AS $$
  SELECT CASE lower(COALESCE(p_code, ''))
    WHEN 'cerah'       THEN 110::numeric
    WHEN 'berawan'     THEN 100::numeric
    WHEN 'hujan'       THEN  85::numeric
    WHEN 'hujan_lebat' THEN  70::numeric
    WHEN 'kemarau'     THEN  60::numeric
    ELSE 100::numeric
  END;
$$;

-- Menghasilkan indeks cuaca 0..4 secara deterministik per (region_id, utc_date)
-- Distribusi alami: Cerah 25%, Berawan 25%, Hujan 22%, Hujan Lebat 16%, Kemarau 12%
CREATE OR REPLACE FUNCTION public.compute_region_weather_index(
  p_region_id text,
  p_utc_date  date
)
RETURNS integer
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public, pg_temp
AS $$
DECLARE
  v_hash text;
  v_num  bigint;
  v_b    integer;
BEGIN
  v_hash := md5('gv_weather_v1|' || lower(btrim(p_region_id)) || '|' || to_char(p_utc_date, 'YYYY-MM-DD'));
  v_num  := ('x' || substr(v_hash, 1, 8))::bit(32)::bigint;
  IF v_num < 0 THEN
    v_num := -v_num;
  END IF;
  v_b := (v_num % 100)::integer;

  IF v_b < 25 THEN
    RETURN 0; -- Cerah (110%)
  ELSIF v_b < 50 THEN
    RETURN 1; -- Berawan (100%)
  ELSIF v_b < 72 THEN
    RETURN 2; -- Hujan (85%)
  ELSIF v_b < 88 THEN
    RETURN 3; -- Hujan Lebat (70%)
  ELSE
    RETURN 4; -- Kemarau (60%)
  END IF;
END;
$$;

-- Menghasilkan kode prakiraan:
--   70% tepat sama dengan cuaca aktual
--   30% meleset tepat 1 tingkat ke cuaca terdekat (15% turun, 15% naik; tepi dipantulkan 1 tingkat)
CREATE OR REPLACE FUNCTION public.compute_region_forecast_code(
  p_region_id  text,
  p_utc_date   date,
  p_actual_idx integer
)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public, pg_temp
AS $$
DECLARE
  v_hash     text;
  v_num      bigint;
  v_b        integer;
  v_fore_idx integer;
BEGIN
  v_hash := md5('gv_forecast_v1|' || lower(btrim(p_region_id)) || '|' || to_char(p_utc_date, 'YYYY-MM-DD'));
  v_num  := ('x' || substr(v_hash, 1, 8))::bit(32)::bigint;
  IF v_num < 0 THEN
    v_num := -v_num;
  END IF;
  v_b := (v_num % 100)::integer;

  IF v_b < 70 THEN
    v_fore_idx := p_actual_idx;
  ELSIF v_b < 85 THEN
    v_fore_idx := CASE WHEN p_actual_idx <= 0 THEN 1 ELSE p_actual_idx - 1 END;
  ELSE
    v_fore_idx := CASE WHEN p_actual_idx >= 4 THEN 3 ELSE p_actual_idx + 1 END;
  END IF;

  RETURN public.weather_code_by_index(v_fore_idx);
END;
$$;

-- 3. FUNGSI ensure_region_weather (SIMPAN SEKALI, IDEMPOTENT, TIDAK PERNAH BERUBAH)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.ensure_region_weather(
  p_region_id text,
  p_utc_date  date
)
RETURNS public.region_weather
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_region   text;
  v_idx      integer;
  v_code     text;
  v_mult     numeric;
  v_forecast text;
  v_row      public.region_weather%ROWTYPE;
BEGIN
  v_region := lower(btrim(COALESCE(p_region_id, '')));
  IF v_region !~ '^[a-z0-9_-]{1,64}$' THEN
    RAISE EXCEPTION 'Parameter region_id tidak valid.';
  END IF;

  IF p_utc_date IS NULL THEN
    RAISE EXCEPTION 'Parameter utc_date tidak valid.';
  END IF;

  SELECT * INTO v_row
  FROM public.region_weather
  WHERE region_id = v_region
    AND utc_date = p_utc_date;

  IF FOUND THEN
    RETURN v_row;
  END IF;

  v_idx      := public.compute_region_weather_index(v_region, p_utc_date);
  v_code     := public.weather_code_by_index(v_idx);
  v_mult     := public.weather_multiplier_by_code(v_code);
  v_forecast := public.compute_region_forecast_code(v_region, p_utc_date, v_idx);

  INSERT INTO public.region_weather (region_id, utc_date, weather_code, multiplier_pct, forecast_code)
  VALUES (v_region, p_utc_date, v_code, v_mult, v_forecast)
  ON CONFLICT (region_id, utc_date) DO NOTHING;

  SELECT * INTO v_row
  FROM public.region_weather
  WHERE region_id = v_region
    AND utc_date = p_utc_date;

  RETURN v_row;
END;
$$;

-- 4. RPC PUBLIK get_region_weather (DIPANGGIL HALAMAN GATHERING)
--    Selalu memakai tanggal UTC server. Untuk BESOK hanya mengembalikan
--    prakiraan (forecast_code), TIDAK membocorkan cuaca aktual besok.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_region_weather(
  p_region_id text DEFAULT 'reg_id_capital'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_region   text;
  v_today    date;
  v_tomorrow date;
  v_row_tdy  public.region_weather%ROWTYPE;
  v_row_tmr  public.region_weather%ROWTYPE;
BEGIN
  v_region := lower(btrim(COALESCE(p_region_id, 'reg_id_capital')));
  IF v_region = '' THEN
    v_region := 'reg_id_capital';
  END IF;
  IF v_region !~ '^[a-z0-9_-]{1,64}$' THEN
    RAISE EXCEPTION 'Parameter region_id tidak valid.';
  END IF;

  v_today    := (now() AT TIME ZONE 'UTC')::date;
  v_tomorrow := v_today + 1;

  v_row_tdy := public.ensure_region_weather(v_region, v_today);
  v_row_tmr := public.ensure_region_weather(v_region, v_tomorrow);

  RETURN jsonb_build_object(
    'ok', true,
    'region_id', v_region,
    'utc_date', to_char(v_today, 'YYYY-MM-DD'),
    'today', jsonb_build_object(
      'utc_date', to_char(v_row_tdy.utc_date, 'YYYY-MM-DD'),
      'weather_code', v_row_tdy.weather_code,
      'label', public.weather_label_by_code(v_row_tdy.weather_code),
      'multiplier_pct', v_row_tdy.multiplier_pct,
      'multiplier', ROUND(v_row_tdy.multiplier_pct / 100::numeric, 2),
      'forecast_code', v_row_tdy.forecast_code,
      'forecast_label', public.weather_label_by_code(v_row_tdy.forecast_code)
    ),
    'tomorrow', jsonb_build_object(
      'utc_date', to_char(v_row_tmr.utc_date, 'YYYY-MM-DD'),
      'forecast_code', v_row_tmr.forecast_code,
      'forecast_label', public.weather_label_by_code(v_row_tmr.forecast_code)
    )
  );
END;
$$;

-- RLS & Hak Akses tabel & fungsi cuaca
ALTER TABLE public.region_weather ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.region_weather FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.region_weather TO anon, authenticated;
GRANT ALL    ON TABLE public.region_weather TO service_role;

DROP POLICY IF EXISTS "public_select_region_weather" ON public.region_weather;
CREATE POLICY "public_select_region_weather"
  ON public.region_weather FOR SELECT TO anon, authenticated USING (true);

REVOKE EXECUTE ON FUNCTION public.ensure_region_weather(text, date) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.ensure_region_weather(text, date) TO service_role;

REVOKE EXECUTE ON FUNCTION public.get_region_weather(text) FROM PUBLIC;
GRANT  EXECUTE ON FUNCTION public.get_region_weather(text) TO anon, authenticated, service_role;

-- 5. PERBARUI public.work_shift:
--    - Mempertahankan 100% Lazy Refill dari supabase/resource-refill.sql
--    - Menerapkan pengali cuaca AKTUAL HARI INI HANYA untuk 7 resource Gathering
--    - Extraction (6) tetap 100% (pengali 1.00)
--    - Energi tetap -20%/shift, stok berkurang sebesar hasil AKTUAL yang diterima player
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

  v_is_gathering    boolean := false;
  v_weather         public.region_weather%ROWTYPE;
  v_weather_code    text    := NULL;
  v_weather_label   text    := NULL;
  v_weather_mult    numeric := 100::numeric;
  v_forecast_code   text    := NULL;
  v_forecast_label  text    := NULL;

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
  v_normal_output   numeric;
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

  IF v_req_resource IS NOT NULL AND lower(v_wp.resource_type) <> v_req_resource THEN
    RAISE EXCEPTION 'Resource workplace (%) tidak cocok dengan permintaan (%).', v_wp.resource_type, v_req_resource;
  END IF;

  -- 2) Kunci baris player_economy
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

  -- 4c) CUACA HARIAN (HANYA untuk 7 resource Gathering; Extraction tetap 100%)
  v_is_gathering := lower(v_rr.resource_type) IN (
    'cereal', 'coffee', 'cotton', 'herbs', 'vegetables', 'grapes', 'wood'
  );

  IF v_is_gathering THEN
    v_weather        := public.ensure_region_weather(v_wp.region_id, v_utc_date);
    v_weather_code   := v_weather.weather_code;
    v_weather_label  := public.weather_label_by_code(v_weather.weather_code);
    v_weather_mult   := v_weather.multiplier_pct;
    v_forecast_code  := v_weather.forecast_code;
    v_forecast_label := public.weather_label_by_code(v_weather.forecast_code);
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

  -- 9) Hitung produksi & upah memakai rumus terkunci + pengali cuaca AKTUAL (Gathering saja)
  v_prod_raw := (v_player.energy * 0.45)
              + (v_player.economic_score * 0.30)
              + (v_player.gathering_skill * 0.25)
              + v_player.country_bonus
              + v_player.org_bonus;
  v_prod_pct := ROUND(GREATEST(0::numeric, v_prod_raw), 2);

  v_normal_output := ROUND(
    GREATEST(0::numeric, v_wp.base_output * (v_prod_pct / 100::numeric) * (v_rr.stock_remaining / 100::numeric)),
    2
  );

  -- Hasil setelah pengali cuaca aktual (untuk Extraction: v_weather_mult = 100)
  v_formula_output := ROUND(
    GREATEST(0::numeric, v_normal_output * (v_weather_mult / 100::numeric)),
    2
  );

  -- Hasil tidak boleh melebihi sisa stok region maupun kuota lisensi
  v_actual_output := ROUND(
    GREATEST(0::numeric, LEAST(v_formula_output, v_rr.stock_remaining, v_lic.quota_remaining)),
    2
  );

  v_wage_paid := ROUND(
    GREATEST(0::numeric, v_wp.wage_per_hour * v_wp.shift_hours * (v_prod_pct / 100::numeric)),
    2
  );

  IF v_formula_output > 0 AND v_actual_output < v_formula_output THEN
    v_wage_paid := ROUND(GREATEST(0::numeric, v_wage_paid * (v_actual_output / v_formula_output)), 2);
  END IF;

  IF v_comp.balance_gold < v_wage_paid THEN
    RAISE EXCEPTION 'Saldo company tidak cukup untuk membayar upah (% Gold dibutuhkan, saldo % Gold).',
      ROUND(v_wage_paid, 2), ROUND(v_comp.balance_gold, 2);
  END IF;

  -- 10) Nilai sesudah shift: stok berkurang sebesar HASIL AKTUAL (bukan hasil normal)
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
    'normal_output', v_normal_output,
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
    'next_refill_at', to_char(v_next_refill AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'weather_applied', v_is_gathering,
    'weather_code', v_weather_code,
    'weather_label', v_weather_label,
    'weather_multiplier_pct', v_weather_mult,
    'forecast_code', v_forecast_code,
    'forecast_label', v_forecast_label
  );
END;
$$;

-- Kunci eksekusi fungsi work_shift: HANYA service_role
REVOKE EXECUTE ON FUNCTION public.work_shift(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.work_shift(text, text, text) TO service_role;

-- ============================================================================
-- CATATAN UJI CEPAT DI SQL EDITOR (OPSIONAL):
--   SELECT public.get_region_weather('reg_id_capital');
--   SELECT public.get_region_weather('reg_id_bandung');
--   -- Panggil ulang: hasil today & tomorrow dijamin identik.
-- ============================================================================
