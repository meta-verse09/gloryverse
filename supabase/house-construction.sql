-- JANGAN DIRUN! File lama ini dibatalkan. Gunakan supabase/house-construction-fix.sql.
-- ============================================================================
-- Glory Verse — House Construction (Hand Working, 3 Produk x 5 Bahan)
--             + Upgrade RPC production_shift (Multi-Input s/d 5 Bahan)
--             + Perbaikan Rasio Recycling Center (0.5 / 0.7 / 1.0)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Aman dijalankan ulang (idempotent): tidak mereset stok, kuota, saldo,
-- inventaris, maupun data Gathering & Hand Working lainnya yang sudah ada.
-- Signature RPC public.production_shift tetap sama -> Edge Function smooth-service
-- TIDAK perlu deploy ulang.
-- ============================================================================

-- 1. UPGRADE SKEMA public.production_recipes (input3, input4, input5 opsional/nullable)
-- ============================================================================
ALTER TABLE public.production_recipes
  ADD COLUMN IF NOT EXISTS input3_resource  text,
  ADD COLUMN IF NOT EXISTS input3_ratio     numeric,
  ADD COLUMN IF NOT EXISTS input4_resource  text,
  ADD COLUMN IF NOT EXISTS input4_ratio     numeric,
  ADD COLUMN IF NOT EXISTS input5_resource  text,
  ADD COLUMN IF NOT EXISTS input5_ratio     numeric;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'production_recipes_input3_ratio_check'
      AND conrelid = 'public.production_recipes'::regclass
  ) THEN
    ALTER TABLE public.production_recipes
      ADD CONSTRAINT production_recipes_input3_ratio_check
      CHECK (input3_ratio IS NULL OR input3_ratio > 0);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'production_recipes_input4_ratio_check'
      AND conrelid = 'public.production_recipes'::regclass
  ) THEN
    ALTER TABLE public.production_recipes
      ADD CONSTRAINT production_recipes_input4_ratio_check
      CHECK (input4_ratio IS NULL OR input4_ratio > 0);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'production_recipes_input5_ratio_check'
      AND conrelid = 'public.production_recipes'::regclass
  ) THEN
    ALTER TABLE public.production_recipes
      ADD CONSTRAINT production_recipes_input5_ratio_check
      CHECK (input5_ratio IS NULL OR input5_ratio > 0);
  END IF;
END $$;

-- 2. PERBAIKI RASIO RECYCLING CENTER (AMAN DIJALANKAN ULANG)
-- Steel: metal_scraps 0.5 | Fabrics: cloth_scraps 0.7 | Plastic: plastic_scraps 1.0
-- ============================================================================
UPDATE public.production_recipes
SET input_ratio = 0.5,
    updated_at  = now()
WHERE id = 'rec_recycling_center_steel'
   OR (workplace_type = 'recycling_center_steel' AND output_resource = 'steel');

UPDATE public.production_recipes
SET input_ratio = 0.7,
    updated_at  = now()
WHERE id = 'rec_recycling_center_fabrics'
   OR (workplace_type = 'recycling_center_fabrics' AND output_resource = 'fabrics');

UPDATE public.production_recipes
SET input_ratio = 1.0,
    updated_at  = now()
WHERE id = 'rec_recycling_center_plastic'
   OR (workplace_type = 'recycling_center_plastic' AND output_resource = 'plastic');

-- 3. SEED RESEP & DATA HOUSE CONSTRUCTION (IDEMPOTENT — ON CONFLICT DO NOTHING)
-- Acuan documentation.html (semua rasio bahan dikecilkan 1/10 karena > 2):
--   - Small House:    docs Steel 40, Wood 30, Stone 100, House Window 2, Sand 20
--                     (Elec 23, Water 23, 50j, lic 60, Storage 4)
--       -> aktif: steel 4, wood 3, stone 10, house_window 0.2, sand 2 -> 1 small_house
--   - Nice Apartment: docs Steel 60, Wood 50, Stone 130, House Window 4, Sand 30
--                     (Elec 36, Water 36, 100j, lic 9, Storage 3)
--       -> aktif: steel 6, wood 5, stone 13, house_window 0.4, sand 3 -> 1 nice_apartment
--   - Mansion:        docs Steel 80, Wood 70, Stone 160, House Window 6, Sand 40
--                     (Elec 50, Water 50, 150j, lic 5, Storage 2)
--       -> aktif: steel 8, wood 7, stone 16, house_window 0.6, sand 4 -> 1 mansion
--
-- CATATAN UJI COBA:
--   Dengan stok awal 100 per bahan dan rasio 1/10 (stone 10 / 13 / 16), 1 shift penuh
--   (PROD ~45-100) butuh 450-1600 Stone sehingga RPC akan menolak karena stok kurang
--   sampai stok bahan ditambah atau rasio disesuaikan lebih lanjut.
-- ============================================================================
INSERT INTO public.production_recipes (
  id, workplace_type,
  input_resource,  input_ratio,
  input2_resource, input2_ratio,
  input3_resource, input3_ratio,
  input4_resource, input4_ratio,
  input5_resource, input5_ratio,
  output_resource, output_ratio,
  output2_resource, output2_ratio
)
VALUES
  (
    'rec_house_construction_small_house', 'house_construction_small_house',
    'steel',        4,
    'wood',         3,
    'stone',        10,
    'house_window', 0.2,
    'sand',         2,
    'small_house',  1,
    NULL,           NULL
  ),
  (
    'rec_house_construction_nice_apartment', 'house_construction_nice_apartment',
    'steel',          6,
    'wood',           5,
    'stone',          13,
    'house_window',   0.4,
    'sand',           3,
    'nice_apartment', 1,
    NULL,             NULL
  ),
  (
    'rec_house_construction_mansion', 'house_construction_mansion',
    'steel',        8,
    'wood',         7,
    'stone',        16,
    'house_window', 0.6,
    'sand',         4,
    'mansion',      1,
    NULL,           NULL
  )
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_hc_test', 'Nusantara House Construction Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_hc_test_small_house',    'comp_hc_test', 'small_house',    500, 500, true),
  ('lic_comp_hc_test_nice_apartment', 'comp_hc_test', 'nice_apartment', 500, 500, true),
  ('lic_comp_hc_test_mansion',        'comp_hc_test', 'mansion',        500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_hc_test', 'steel',          100),
  ('comp_hc_test', 'wood',           100),
  ('comp_hc_test', 'stone',          100),
  ('comp_hc_test', 'house_window',   100),
  ('comp_hc_test', 'sand',           100),
  ('comp_hc_test', 'small_house',    0),
  ('comp_hc_test', 'nice_apartment', 0),
  ('comp_hc_test', 'mansion',        0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_hc_test_reg_id_capital_hc_small_1',   'comp_hc_test', 'reg_id_capital', 'small_house',    1.5, 10, 4, true),
  ('comp_hc_test_reg_id_bandung_hc_small_1',   'comp_hc_test', 'reg_id_bandung', 'small_house',    1.5, 10, 4, true),
  ('comp_hc_test_reg_id_capital_hc_apt_1',     'comp_hc_test', 'reg_id_capital', 'nice_apartment', 1.5, 10, 4, true),
  ('comp_hc_test_reg_id_bandung_hc_apt_1',     'comp_hc_test', 'reg_id_bandung', 'nice_apartment', 1.5, 10, 4, true),
  ('comp_hc_test_reg_id_capital_hc_mansion_1', 'comp_hc_test', 'reg_id_capital', 'mansion',        1.5, 10, 4, true),
  ('comp_hc_test_reg_id_bandung_hc_mansion_1', 'comp_hc_test', 'reg_id_bandung', 'mansion',        1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;

-- 4. UPGRADE RPC UMUM public.production_shift (MULTI-INPUT s/d 5 BAHAN + OPSIONAL OUTPUT2)
-- Signature TETAP: (p_firebase_uid text, p_workplace_id text, p_workplace_type text DEFAULT NULL)
-- Kompatibilitas penuh untuk semua resep lama (1 input, 2 input, dan output2 Cow Farm).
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
  v_inv_in3         public.company_inventory%ROWTYPE;
  v_inv_in4         public.company_inventory%ROWTYPE;
  v_inv_in5         public.company_inventory%ROWTYPE;
  v_inv_out         public.company_inventory%ROWTYPE;
  v_inv_out2        public.company_inventory%ROWTYPE;
  v_player          public.player_economy%ROWTYPE;

  v_has_input2      boolean := false;
  v_input2_res      text := NULL;
  v_input2_used     numeric := 0;
  v_in2_after       numeric := NULL;

  v_has_input3      boolean := false;
  v_input3_res      text := NULL;
  v_input3_used     numeric := 0;
  v_in3_after       numeric := NULL;

  v_has_input4      boolean := false;
  v_input4_res      text := NULL;
  v_input4_used     numeric := 0;
  v_in4_after       numeric := NULL;

  v_has_input5      boolean := false;
  v_input5_res      text := NULL;
  v_input5_used     numeric := 0;
  v_in5_after       numeric := NULL;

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

  v_utc_date := (now() AT TIME ZONE 'UTC')::date;

  -- 1) Kunci baris workplace
  SELECT * INTO v_wp FROM public.workplaces WHERE id = p_workplace_id FOR UPDATE;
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

  IF v_rec.input2_resource IS NOT NULL AND btrim(v_rec.input2_resource) <> '' AND COALESCE(v_rec.input2_ratio, 0) > 0 THEN
    v_has_input2 := true; v_input2_res := btrim(v_rec.input2_resource);
  END IF;
  IF v_rec.input3_resource IS NOT NULL AND btrim(v_rec.input3_resource) <> '' AND COALESCE(v_rec.input3_ratio, 0) > 0 THEN
    v_has_input3 := true; v_input3_res := btrim(v_rec.input3_resource);
  END IF;
  IF v_rec.input4_resource IS NOT NULL AND btrim(v_rec.input4_resource) <> '' AND COALESCE(v_rec.input4_ratio, 0) > 0 THEN
    v_has_input4 := true; v_input4_res := btrim(v_rec.input4_resource);
  END IF;
  IF v_rec.input5_resource IS NOT NULL AND btrim(v_rec.input5_resource) <> '' AND COALESCE(v_rec.input5_ratio, 0) > 0 THEN
    v_has_input5 := true; v_input5_res := btrim(v_rec.input5_resource);
  END IF;
  IF v_rec.output2_resource IS NOT NULL AND btrim(v_rec.output2_resource) <> '' AND COALESCE(v_rec.output2_ratio, 0) > 0 THEN
    v_has_output2 := true; v_output2_res := btrim(v_rec.output2_resource);
  END IF;

  -- 3) Kunci baris player_economy
  SELECT * INTO v_player FROM public.player_economy WHERE firebase_uid = p_firebase_uid FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Data ekonomi pemain belum diinisialisasi.';
  END IF;

  -- 4) Kunci baris perusahaan
  SELECT * INTO v_comp FROM public.companies WHERE id = v_wp.company_id FOR UPDATE;
  IF NOT FOUND OR v_comp.active IS NOT TRUE THEN
    RAISE EXCEPTION 'Perusahaan sedang tidak aktif atau tidak ditemukan.';
  END IF;

  -- 5) Kunci licence produksi aktif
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

  -- 6) Pastikan semua baris inventaris company ada & kunci berurutan (anti-deadlock)
  v_lock_resources := ARRAY[v_rec.input_resource, v_rec.output_resource];
  IF v_has_input2  THEN v_lock_resources := array_append(v_lock_resources, v_input2_res);  END IF;
  IF v_has_input3  THEN v_lock_resources := array_append(v_lock_resources, v_input3_res);  END IF;
  IF v_has_input4  THEN v_lock_resources := array_append(v_lock_resources, v_input4_res);  END IF;
  IF v_has_input5  THEN v_lock_resources := array_append(v_lock_resources, v_input5_res);  END IF;
  IF v_has_output2 THEN v_lock_resources := array_append(v_lock_resources, v_output2_res); END IF;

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

  SELECT * INTO v_inv_in  FROM public.company_inventory WHERE company_id = v_wp.company_id AND resource_type = v_rec.input_resource;
  IF v_has_input2  THEN SELECT * INTO v_inv_in2  FROM public.company_inventory WHERE company_id = v_wp.company_id AND resource_type = v_input2_res;  END IF;
  IF v_has_input3  THEN SELECT * INTO v_inv_in3  FROM public.company_inventory WHERE company_id = v_wp.company_id AND resource_type = v_input3_res;  END IF;
  IF v_has_input4  THEN SELECT * INTO v_inv_in4  FROM public.company_inventory WHERE company_id = v_wp.company_id AND resource_type = v_input4_res;  END IF;
  IF v_has_input5  THEN SELECT * INTO v_inv_in5  FROM public.company_inventory WHERE company_id = v_wp.company_id AND resource_type = v_input5_res;  END IF;
  SELECT * INTO v_inv_out FROM public.company_inventory WHERE company_id = v_wp.company_id AND resource_type = v_rec.output_resource;
  IF v_has_output2 THEN SELECT * INTO v_inv_out2 FROM public.company_inventory WHERE company_id = v_wp.company_id AND resource_type = v_output2_res; END IF;

  -- 7) Cek batas shift per hari UTC di server (maksimal 2 shift)
  SELECT COUNT(*)::integer INTO v_shift_count
  FROM public.work_shifts
  WHERE firebase_uid = p_firebase_uid AND utc_date = v_utc_date;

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

  -- 9) Hitung PROD & hasil produksi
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
  IF v_has_input2 THEN v_input2_used := ROUND(GREATEST(0::numeric, v_actual_output * (v_rec.input2_ratio / v_rec.output_ratio)), 2); END IF;
  IF v_has_input3 THEN v_input3_used := ROUND(GREATEST(0::numeric, v_actual_output * (v_rec.input3_ratio / v_rec.output_ratio)), 2); END IF;
  IF v_has_input4 THEN v_input4_used := ROUND(GREATEST(0::numeric, v_actual_output * (v_rec.input4_ratio / v_rec.output_ratio)), 2); END IF;
  IF v_has_input5 THEN v_input5_used := ROUND(GREATEST(0::numeric, v_actual_output * (v_rec.input5_ratio / v_rec.output_ratio)), 2); END IF;

  -- Validasi SEMUA bahan baku; jika satu saja kurang -> tolak seluruhnya (0 perubahan)
  IF v_inv_in.amount < v_input_used THEN
    v_short_msgs := array_append(v_short_msgs, format('%s (%s dibutuhkan, tersedia %s)', v_rec.input_resource, ROUND(v_input_used, 2), ROUND(v_inv_in.amount, 2)));
  END IF;
  IF v_has_input2 AND v_inv_in2.amount < v_input2_used THEN
    v_short_msgs := array_append(v_short_msgs, format('%s (%s dibutuhkan, tersedia %s)', v_input2_res, ROUND(v_input2_used, 2), ROUND(v_inv_in2.amount, 2)));
  END IF;
  IF v_has_input3 AND v_inv_in3.amount < v_input3_used THEN
    v_short_msgs := array_append(v_short_msgs, format('%s (%s dibutuhkan, tersedia %s)', v_input3_res, ROUND(v_input3_used, 2), ROUND(v_inv_in3.amount, 2)));
  END IF;
  IF v_has_input4 AND v_inv_in4.amount < v_input4_used THEN
    v_short_msgs := array_append(v_short_msgs, format('%s (%s dibutuhkan, tersedia %s)', v_input4_res, ROUND(v_input4_used, 2), ROUND(v_inv_in4.amount, 2)));
  END IF;
  IF v_has_input5 AND v_inv_in5.amount < v_input5_used THEN
    v_short_msgs := array_append(v_short_msgs, format('%s (%s dibutuhkan, tersedia %s)', v_input5_res, ROUND(v_input5_used, 2), ROUND(v_inv_in5.amount, 2)));
  END IF;

  IF array_length(v_short_msgs, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'Stok bahan company tidak cukup: %.', array_to_string(v_short_msgs, '; ');
  END IF;

  v_wage_paid := ROUND(GREATEST(0::numeric, v_wp.wage_per_hour * v_wp.shift_hours * (v_prod_pct / 100::numeric)), 2);
  IF v_formula_output > 0 AND v_actual_output < v_formula_output THEN
    v_wage_paid := ROUND(GREATEST(0::numeric, v_wage_paid * (v_actual_output / v_formula_output)), 2);
  END IF;

  IF v_comp.balance_gold < v_wage_paid THEN
    RAISE EXCEPTION 'Saldo company tidak cukup untuk membayar upah (% Gold dibutuhkan, saldo % Gold).',
      ROUND(v_wage_paid, 2), ROUND(v_comp.balance_gold, 2);
  END IF;

  -- 10) Nilai sesudah shift
  v_in_after := ROUND(GREATEST(0::numeric, v_inv_in.amount - v_input_used), 2);
  IF v_has_input2 THEN v_in2_after := ROUND(GREATEST(0::numeric, v_inv_in2.amount - v_input2_used), 2); END IF;
  IF v_has_input3 THEN v_in3_after := ROUND(GREATEST(0::numeric, v_inv_in3.amount - v_input3_used), 2); END IF;
  IF v_has_input4 THEN v_in4_after := ROUND(GREATEST(0::numeric, v_inv_in4.amount - v_input4_used), 2); END IF;
  IF v_has_input5 THEN v_in5_after := ROUND(GREATEST(0::numeric, v_inv_in5.amount - v_input5_used), 2); END IF;

  v_out_after := ROUND(v_inv_out.amount + v_actual_output, 2);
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

  -- 11) Update semua tabel secara atomik
  UPDATE public.company_inventory SET amount = v_in_after,  updated_at = now() WHERE company_id = v_wp.company_id AND resource_type = v_rec.input_resource;
  IF v_has_input2  THEN UPDATE public.company_inventory SET amount = v_in2_after,  updated_at = now() WHERE company_id = v_wp.company_id AND resource_type = v_input2_res;  END IF;
  IF v_has_input3  THEN UPDATE public.company_inventory SET amount = v_in3_after,  updated_at = now() WHERE company_id = v_wp.company_id AND resource_type = v_input3_res;  END IF;
  IF v_has_input4  THEN UPDATE public.company_inventory SET amount = v_in4_after,  updated_at = now() WHERE company_id = v_wp.company_id AND resource_type = v_input4_res;  END IF;
  IF v_has_input5  THEN UPDATE public.company_inventory SET amount = v_in5_after,  updated_at = now() WHERE company_id = v_wp.company_id AND resource_type = v_input5_res;  END IF;
  UPDATE public.company_inventory SET amount = v_out_after, updated_at = now() WHERE company_id = v_wp.company_id AND resource_type = v_rec.output_resource;
  IF v_has_output2 THEN UPDATE public.company_inventory SET amount = v_out2_after, updated_at = now() WHERE company_id = v_wp.company_id AND resource_type = v_output2_res; END IF;

  UPDATE public.production_licenses SET quota_remaining = v_quota_after, updated_at = now() WHERE id = v_lic.id;
  UPDATE public.companies SET balance_gold = v_comp_bal_after, updated_at = now() WHERE id = v_comp.id;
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
    'input2_ratio',    CASE WHEN v_has_input2 THEN v_rec.input2_ratio ELSE NULL END,
    'bahan2_terpakai', CASE WHEN v_has_input2 THEN v_input2_used ELSE 0 END,
    'sisa_bahan2',     CASE WHEN v_has_input2 THEN v_in2_after ELSE NULL END,
    'input3_resource', CASE WHEN v_has_input3 THEN v_input3_res ELSE NULL END,
    'input3_ratio',    CASE WHEN v_has_input3 THEN v_rec.input3_ratio ELSE NULL END,
    'bahan3_terpakai', CASE WHEN v_has_input3 THEN v_input3_used ELSE 0 END,
    'sisa_bahan3',     CASE WHEN v_has_input3 THEN v_in3_after ELSE NULL END,
    'input4_resource', CASE WHEN v_has_input4 THEN v_input4_res ELSE NULL END,
    'input4_ratio',    CASE WHEN v_has_input4 THEN v_rec.input4_ratio ELSE NULL END,
    'bahan4_terpakai', CASE WHEN v_has_input4 THEN v_input4_used ELSE 0 END,
    'sisa_bahan4',     CASE WHEN v_has_input4 THEN v_in4_after ELSE NULL END,
    'input5_resource', CASE WHEN v_has_input5 THEN v_input5_res ELSE NULL END,
    'input5_ratio',    CASE WHEN v_has_input5 THEN v_rec.input5_ratio ELSE NULL END,
    'bahan5_terpakai', CASE WHEN v_has_input5 THEN v_input5_used ELSE 0 END,
    'sisa_bahan5',     CASE WHEN v_has_input5 THEN v_in5_after ELSE NULL END,
    'output2_resource',           CASE WHEN v_has_output2 THEN v_output2_res ELSE NULL END,
    'output2_ratio',              CASE WHEN v_has_output2 THEN v_rec.output2_ratio ELSE NULL END,
    'hasil_output2',              CASE WHEN v_has_output2 THEN v_output2_amount ELSE 0 END,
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

REVOKE EXECUTE ON FUNCTION public.production_shift(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.production_shift(text, text, text) TO service_role;
