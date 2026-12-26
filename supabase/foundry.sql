-- ============================================================================
-- Glory Verse — Foundry (Hand Working) + Multi-Input RPC Upgrade (Supabase)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Aman dijalankan ulang (idempotent): tidak mereset stok, kuota, saldo,
-- inventaris, maupun data Gathering, Mill, Bakery, Cow Farm, dan Milk Factory.
-- Hanya resep Pig Farm yang di-UPDATE agar sesuai documentation.html (corn_flour 0.2 + vegetables 0.8 -> bacon 1).
-- Signature RPC public.production_shift tetap sama -> Edge Function smooth-service TIDAK perlu deploy ulang.
-- ============================================================================

-- 1. UPGRADE SKEMA public.production_recipes (kolom input2 & output2 opsional/nullable)
-- ============================================================================
ALTER TABLE public.production_recipes
  ADD COLUMN IF NOT EXISTS input2_resource  text,
  ADD COLUMN IF NOT EXISTS input2_ratio     numeric,
  ADD COLUMN IF NOT EXISTS output2_resource text,
  ADD COLUMN IF NOT EXISTS output2_ratio    numeric;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'production_recipes_input2_ratio_check'
      AND conrelid = 'public.production_recipes'::regclass
  ) THEN
    ALTER TABLE public.production_recipes
      ADD CONSTRAINT production_recipes_input2_ratio_check
      CHECK (input2_ratio IS NULL OR input2_ratio > 0);
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'production_recipes_output2_ratio_check'
      AND conrelid = 'public.production_recipes'::regclass
  ) THEN
    ALTER TABLE public.production_recipes
      ADD CONSTRAINT production_recipes_output2_ratio_check
      CHECK (output2_ratio IS NULL OR output2_ratio > 0);
  END IF;
END $$;

-- 2. PERBAIKI RESEP PIG FARM (AMAN DIJALANKAN ULANG)
-- Acuan documentation.html: Corn Flour 0.2 + Vegetables 0.8 -> Bacon 1
-- ============================================================================
UPDATE public.production_recipes
SET input_resource   = 'corn_flour',
    input_ratio      = 0.2,
    input2_resource  = 'vegetables',
    input2_ratio     = 0.8,
    output_resource  = 'bacon',
    output_ratio     = 1,
    output2_resource = NULL,
    output2_ratio    = NULL,
    updated_at       = now()
WHERE id = 'rec_pig_farm_bacon'
   OR (workplace_type = 'pig_farm' AND output_resource = 'bacon');

-- 3. SEED RESEP & DATA FOUNDRY (IDEMPOTENT — ON CONFLICT DO NOTHING)
-- Acuan documentation.html: Coal 0.4 + Iron 0.4 -> Steel 1
--   (referensi lain di docs: Electricity 0.45, Water 0.1, 0.7 work hours, license 450 uses)
-- ============================================================================
INSERT INTO public.production_recipes (
  id, workplace_type,
  input_resource, input_ratio,
  input2_resource, input2_ratio,
  output_resource, output_ratio,
  output2_resource, output2_ratio
)
VALUES (
  'rec_foundry_steel', 'foundry',
  'coal', 0.4,
  'iron', 0.4,
  'steel', 1,
  NULL, NULL
)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_fd_test', 'Nusantara Foundry Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_fd_test_steel', 'comp_fd_test', 'steel', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_fd_test', 'coal', 100),
  ('comp_fd_test', 'iron', 100),
  ('comp_fd_test', 'steel', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_fd_test_reg_id_capital_foundry_1', 'comp_fd_test', 'reg_id_capital', 'steel', 1.5, 10, 4, true),
  ('comp_fd_test_reg_id_bandung_foundry_1', 'comp_fd_test', 'reg_id_bandung', 'steel', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;

-- 4. UPDATE RPC UMUM public.production_shift (MULTI-INPUT + OPSIONAL OUTPUT2)
-- Signature TETAP: (p_firebase_uid text, p_workplace_id text, p_workplace_type text DEFAULT NULL)
-- Kompatibilitas penuh:
--   - Mill, Bakery, Milk Factory (1 input, 1 output)     -> identik seperti sebelumnya
--   - Cow Farm (1 input, 2 output: raw_milk + leather)   -> tetap identik
--   - Pig Farm (2 input: corn_flour + vegetables, 1 out) -> potong kedua bahan atomik
--   - Foundry  (2 input: coal + iron, 1 out: steel)      -> potong kedua bahan atomik
--   - Jika salah satu bahan kurang -> RAISE EXCEPTION (rollback penuh, 0 perubahan), sebut nama bahan yang kurang
-- ============================================================================
CREATE OR REPLACE FUNCTION public.production_shift(
  p_firebase_uid   text,
  p_workplace_id   text,
  p_workplace_type text DEFAULT NULL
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
  v_req_type        text;

  v_wp              public.workplaces%ROWTYPE;
  v_rec             public.production_recipes%ROWTYPE;
  v_comp            public.companies%ROWTYPE;
  v_lic             public.production_licenses%ROWTYPE;
  v_inv_in          public.company_inventory%ROWTYPE;
  v_inv_in2         public.company_inventory%ROWTYPE;
  v_inv_out         public.company_inventory%ROWTYPE;
  v_inv_out2        public.company_inventory%ROWTYPE;
  v_player          public.player_economy%ROWTYPE;

  v_has_input2      boolean := false;
  v_input2_res      text := NULL;
  v_input2_used     numeric := 0;
  v_in2_after       numeric := NULL;

  v_has_output2     boolean := false;
  v_output2_res     text := NULL;
  v_output2_amount  numeric := 0;
  v_out2_after      numeric := NULL;

  v_lock_resources  text[];
  v_short_msgs      text[] := ARRAY[]::text[];

  v_prod_raw        numeric;
  v_prod_pct        numeric;
  v_formula_output  numeric;
  v_actual_output   numeric;
  v_input_used      numeric;
  v_wage_paid       numeric;

  v_in_after        numeric;
  v_out_after       numeric;
  v_quota_after     numeric;
  v_comp_bal_after  numeric;
  v_energy_after    numeric;
  v_gold_after      numeric;
  v_eco_after       numeric;
  v_skill_after     numeric;
BEGIN
  -- Validasi input dasar
  IF p_firebase_uid IS NULL OR btrim(p_firebase_uid) = '' OR p_firebase_uid !~ '^[a-zA-Z0-9_-]{1,128}$' THEN
    RAISE EXCEPTION 'UID pemain tidak valid.';
  END IF;

  IF p_workplace_id IS NULL OR btrim(p_workplace_id) = '' OR p_workplace_id !~ '^[a-zA-Z0-9_-]{1,128}$' THEN
    RAISE EXCEPTION 'ID workplace tidak valid.';
  END IF;

  IF p_workplace_type IS NOT NULL AND btrim(p_workplace_type) <> '' THEN
    v_req_type := lower(btrim(p_workplace_type));
    IF v_req_type !~ '^[a-z0-9_]{1,40}$' THEN
      RAISE EXCEPTION 'Parameter workplace_type tidak valid.';
    END IF;
  ELSE
    v_req_type := NULL;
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

  -- 2) Baca resep produksi umum dari public.production_recipes
  IF v_req_type IS NOT NULL THEN
    SELECT * INTO v_rec
    FROM public.production_recipes
    WHERE workplace_type = v_req_type
      AND output_resource = v_wp.resource_type
    ORDER BY id ASC
    LIMIT 1;
  ELSE
    SELECT * INTO v_rec
    FROM public.production_recipes
    WHERE output_resource = v_wp.resource_type
    ORDER BY id ASC
    LIMIT 1;
  END IF;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Resep produksi untuk output % belum tersedia di production_recipes.', v_wp.resource_type;
  END IF;

  IF v_rec.input2_resource IS NOT NULL
     AND btrim(v_rec.input2_resource) <> ''
     AND COALESCE(v_rec.input2_ratio, 0) > 0 THEN
    v_has_input2 := true;
    v_input2_res := btrim(v_rec.input2_resource);
  END IF;

  IF v_rec.output2_resource IS NOT NULL
     AND btrim(v_rec.output2_resource) <> ''
     AND COALESCE(v_rec.output2_ratio, 0) > 0 THEN
    v_has_output2 := true;
    v_output2_res := btrim(v_rec.output2_resource);
  END IF;

  -- 3) Kunci baris player_economy (cegah klik ganda / race condition per pemain)
  SELECT * INTO v_player
  FROM public.player_economy
  WHERE firebase_uid = p_firebase_uid
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Data ekonomi pemain belum diinisialisasi.';
  END IF;

  -- 4) Kunci baris perusahaan
  SELECT * INTO v_comp
  FROM public.companies
  WHERE id = v_wp.company_id
  FOR UPDATE;

  IF NOT FOUND OR v_comp.active IS NOT TRUE THEN
    RAISE EXCEPTION 'Perusahaan sedang tidak aktif atau tidak ditemukan.';
  END IF;

  -- 5) Kunci baris licence produksi aktif untuk output_resource utama
  SELECT * INTO v_lic
  FROM public.production_licenses
  WHERE company_id = v_wp.company_id
    AND resource_type = v_rec.output_resource
    AND active = true
  ORDER BY quota_remaining DESC, id ASC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Licence produksi aktif (%) untuk perusahaan tidak ditemukan.', v_rec.output_resource;
  END IF;

  -- 6) Pastikan semua baris inventaris company yang dibutuhkan ada, lalu kunci berurutan (anti-deadlock)
  v_lock_resources := ARRAY[v_rec.input_resource, v_rec.output_resource];
  IF v_has_input2 THEN
    v_lock_resources := array_append(v_lock_resources, v_input2_res);
  END IF;
  IF v_has_output2 THEN
    v_lock_resources := array_append(v_lock_resources, v_output2_res);
  END IF;

  INSERT INTO public.company_inventory (company_id, resource_type, amount)
  SELECT v_wp.company_id, r, 0
  FROM unnest(v_lock_resources) AS r
  ON CONFLICT (company_id, resource_type) DO NOTHING;

  PERFORM 1
  FROM public.company_inventory
  WHERE company_id = v_wp.company_id
    AND resource_type = ANY(v_lock_resources)
  ORDER BY resource_type ASC
  FOR UPDATE;

  SELECT * INTO v_inv_in
  FROM public.company_inventory
  WHERE company_id = v_wp.company_id
    AND resource_type = v_rec.input_resource;

  IF v_has_input2 THEN
    SELECT * INTO v_inv_in2
    FROM public.company_inventory
    WHERE company_id = v_wp.company_id
      AND resource_type = v_input2_res;
  END IF;

  SELECT * INTO v_inv_out
  FROM public.company_inventory
  WHERE company_id = v_wp.company_id
    AND resource_type = v_rec.output_resource;

  IF v_has_output2 THEN
    SELECT * INTO v_inv_out2
    FROM public.company_inventory
    WHERE company_id = v_wp.company_id
      AND resource_type = v_output2_res;
  END IF;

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

  -- 8) Cek syarat Energy & Kuota Licence
  IF v_player.energy < 40 THEN
    RAISE EXCEPTION 'Energy Anda di bawah 40%% (% tersedia). Pulihkan Energy terlebih dahulu.', ROUND(v_player.energy, 2);
  END IF;

  IF v_lic.quota_remaining <= 0 THEN
    RAISE EXCEPTION 'Kuota licence produksi (%) company habis (0).', v_rec.output_resource;
  END IF;

  -- 9) Hitung PROD & hasil produksi (hasil = PROD * output_ratio; untuk ratio 1 -> hasil = PROD)
  v_prod_raw := (v_player.energy * 0.45)
              + (v_player.economic_score * 0.30)
              + (COALESCE(v_player.hand_working_skill, 0) * 0.25)
              + v_player.country_bonus
              + v_player.org_bonus;
  v_prod_pct := ROUND(GREATEST(0::numeric, v_prod_raw), 2);

  v_formula_output := ROUND(GREATEST(0::numeric, v_prod_pct * v_rec.output_ratio), 2);
  v_actual_output  := ROUND(GREATEST(0::numeric, LEAST(v_formula_output, v_lic.quota_remaining)), 2);

  IF v_actual_output <= 0 THEN
    RAISE EXCEPTION 'Hasil produksi tidak valid (0 unit).';
  END IF;

  v_input_used := ROUND(GREATEST(0::numeric, v_actual_output * (v_rec.input_ratio / v_rec.output_ratio)), 2);

  IF v_has_input2 THEN
    v_input2_used := ROUND(GREATEST(0::numeric, v_actual_output * (v_rec.input2_ratio / v_rec.output_ratio)), 2);
  END IF;

  -- Validasi semua bahan baku: jika salah satu atau keduanya kurang, tolak seluruh transaksi (0 perubahan)
  IF v_inv_in.amount < v_input_used THEN
    v_short_msgs := array_append(
      v_short_msgs,
      format('%s (%s dibutuhkan, tersedia %s)', v_rec.input_resource, ROUND(v_input_used, 2), ROUND(v_inv_in.amount, 2))
    );
  END IF;

  IF v_has_input2 AND v_inv_in2.amount < v_input2_used THEN
    v_short_msgs := array_append(
      v_short_msgs,
      format('%s (%s dibutuhkan, tersedia %s)', v_input2_res, ROUND(v_input2_used, 2), ROUND(v_inv_in2.amount, 2))
    );
  END IF;

  IF array_length(v_short_msgs, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'Stok bahan company tidak cukup: %.', array_to_string(v_short_msgs, '; ');
  END IF;

  v_wage_paid := ROUND(
    GREATEST(0::numeric, v_wp.wage_per_hour * v_wp.shift_hours * (v_prod_pct / 100::numeric)),
    2
  );

  -- Jika hasil terpotong kuota licence, upah disesuaikan proporsional
  IF v_formula_output > 0 AND v_actual_output < v_formula_output THEN
    v_wage_paid := ROUND(GREATEST(0::numeric, v_wage_paid * (v_actual_output / v_formula_output)), 2);
  END IF;

  IF v_comp.balance_gold < v_wage_paid THEN
    RAISE EXCEPTION 'Saldo company tidak cukup untuk membayar upah (% Gold dibutuhkan, saldo % Gold).',
      ROUND(v_wage_paid, 2), ROUND(v_comp.balance_gold, 2);
  END IF;

  -- 10) Nilai sesudah shift (semua numeric desimal dipertahankan)
  v_in_after       := ROUND(GREATEST(0::numeric, v_inv_in.amount - v_input_used), 2);
  IF v_has_input2 THEN
    v_in2_after    := ROUND(GREATEST(0::numeric, v_inv_in2.amount - v_input2_used), 2);
  END IF;
  v_out_after      := ROUND(v_inv_out.amount + v_actual_output, 2);
  IF v_has_output2 THEN
    v_output2_amount := ROUND(GREATEST(0::numeric, v_actual_output * v_rec.output2_ratio), 2);
    v_out2_after     := ROUND(v_inv_out2.amount + v_output2_amount, 2);
  END IF;
  v_quota_after    := ROUND(GREATEST(0::numeric, v_lic.quota_remaining - v_actual_output), 2);
  v_comp_bal_after := ROUND(GREATEST(0::numeric, v_comp.balance_gold - v_wage_paid), 2);
  v_energy_after   := ROUND(GREATEST(0::numeric, v_player.energy - 20), 2);
  v_gold_after     := ROUND(v_player.gold + v_wage_paid, 2);
  v_eco_after      := v_player.economic_score + 1;
  v_skill_after    := LEAST(100::numeric, COALESCE(v_player.hand_working_skill, 0) + 1);

  -- 11) Update semua tabel secara atomik dalam satu transaksi Postgres
  UPDATE public.company_inventory
  SET amount = v_in_after,
      updated_at = now()
  WHERE company_id = v_wp.company_id
    AND resource_type = v_rec.input_resource;

  IF v_has_input2 THEN
    UPDATE public.company_inventory
    SET amount = v_in2_after,
        updated_at = now()
    WHERE company_id = v_wp.company_id
      AND resource_type = v_input2_res;
  END IF;

  UPDATE public.company_inventory
  SET amount = v_out_after,
      updated_at = now()
  WHERE company_id = v_wp.company_id
    AND resource_type = v_rec.output_resource;

  IF v_has_output2 THEN
    UPDATE public.company_inventory
    SET amount = v_out2_after,
        updated_at = now()
    WHERE company_id = v_wp.company_id
      AND resource_type = v_output2_res;
  END IF;

  UPDATE public.production_licenses
  SET quota_remaining = v_quota_after,
      updated_at = now()
  WHERE id = v_lic.id;

  UPDATE public.companies
  SET balance_gold = v_comp_bal_after,
      updated_at = now()
  WHERE id = v_comp.id;

  UPDATE public.player_economy
  SET energy = v_energy_after,
      gold = v_gold_after,
      economic_score = v_eco_after,
      hand_working_skill = v_skill_after,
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
    v_inv_in.amount, v_in_after, v_lic.quota_remaining, v_quota_after,
    v_out_after, v_comp_bal_after,
    v_player.energy, v_energy_after, v_player.gold, v_gold_after
  );

  RETURN jsonb_build_object(
    'shift_id', v_shift_id,
    'workplace_id', v_wp.id,
    'workplace_type', v_rec.workplace_type,
    'region_id', v_wp.region_id,
    'resource_type', v_rec.output_resource,
    'input_resource', v_rec.input_resource,
    'output_resource', v_rec.output_resource,
    'input_ratio', v_rec.input_ratio,
    'output_ratio', v_rec.output_ratio,
    'input2_resource', CASE WHEN v_has_input2 THEN v_input2_res ELSE NULL END,
    'input2_ratio', CASE WHEN v_has_input2 THEN v_rec.input2_ratio ELSE NULL END,
    'bahan2_terpakai', CASE WHEN v_has_input2 THEN v_input2_used ELSE 0 END,
    'sisa_bahan2', CASE WHEN v_has_input2 THEN v_in2_after ELSE NULL END,
    'output2_resource', CASE WHEN v_has_output2 THEN v_output2_res ELSE NULL END,
    'output2_ratio', CASE WHEN v_has_output2 THEN v_rec.output2_ratio ELSE NULL END,
    'hasil_output2', CASE WHEN v_has_output2 THEN v_output2_amount ELSE 0 END,
    'inventaris_output2_sesudah', CASE WHEN v_has_output2 THEN v_out2_after ELSE NULL END,
    'utc_date', to_char(v_utc_date, 'YYYY-MM-DD'),
    'slot', v_slot,
    'prod', v_prod_pct,
    'formula_output', v_formula_output,
    'hasil', v_actual_output,
    'bahan_terpakai', v_input_used,
    'sisa_bahan', v_in_after,
    'upah', v_wage_paid,
    'stok_sebelum', v_inv_in.amount,
    'stok_sesudah', v_in_after,
    'kuota_sebelum', v_lic.quota_remaining,
    'kuota_sesudah', v_quota_after,
    'saldo_company_sesudah', v_comp_bal_after,
    'inventaris_sesudah', v_out_after,
    'gold_sesudah', v_gold_after,
    'energy_sesudah', v_energy_after,
    'economic_score_sesudah', v_eco_after,
    'hand_working_skill_sesudah', v_skill_after
  );
END;
$$;

-- Kunci eksekusi fungsi production_shift: HANYA service_role
REVOKE EXECUTE ON FUNCTION public.production_shift(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.production_shift(text, text, text) TO service_role;
