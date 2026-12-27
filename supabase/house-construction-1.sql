-- ============================================================================
-- Glory Verse — House Construction BAGIAN 1 dari 2 (Skema + Fix Recycling + Seed)
-- Urutan eksekusi di Supabase SQL Editor (project gloryverse-id):
--   1) Jalankan file ini (supabase/house-construction-1.sql)
--   2) Setelah sukses, jalankan supabase/house-construction-2.sql (fungsi RPC)
-- Aman dijalankan ulang (idempotent). Tanpa fungsi production_shift.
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
