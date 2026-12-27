-- Glory Verse — House Construction (2 Bahan Terbesar) + Perbaikan Recycling Center
-- Idempotent, aman dijalankan ulang. TANPA perubahan fungsi production_shift.
-- Referensi docs: Small House (Stone 100, Steel 40, Wood 30, Sand 20, Window 2),
-- Nice Apartment (Stone 130, Steel 60, Wood 50, Sand 30, Window 4),
-- Mansion (Stone 160, Steel 80, Wood 70, Sand 40, Window 6).
-- Dipakai 2 bahan terbesar (rasio 1/10 karena > 2): Stone & Steel.

-- 1. Perbaiki rasio Recycling Center (0.5 / 0.7 / 1.0)
UPDATE public.production_recipes SET input_ratio = 0.5, updated_at = now()
WHERE id = 'rec_recycling_center_steel' OR (workplace_type = 'recycling_center_steel' AND output_resource = 'steel');
UPDATE public.production_recipes SET input_ratio = 0.7, updated_at = now()
WHERE id = 'rec_recycling_center_fabrics' OR (workplace_type = 'recycling_center_fabrics' AND output_resource = 'fabrics');
UPDATE public.production_recipes SET input_ratio = 1.0, updated_at = now()
WHERE id = 'rec_recycling_center_plastic' OR (workplace_type = 'recycling_center_plastic' AND output_resource = 'plastic');

-- 2. Seed resep House Construction (2 bahan: stone + steel)
INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_house_construction_small_house',    'house_construction_small_house',    'stone', 10, 'steel', 4, 'small_house',    1, NULL, NULL),
  ('rec_house_construction_nice_apartment', 'house_construction_nice_apartment', 'stone', 13, 'steel', 6, 'nice_apartment', 1, NULL, NULL),
  ('rec_house_construction_mansion',        'house_construction_mansion',        'stone', 16, 'steel', 8, 'mansion',        1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

-- 3. Company Nusantara House Construction Co.
INSERT INTO public.companies (id, name, balance_gold, active)
VALUES ('comp_hc_test', 'Nusantara House Construction Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

-- 4. Production licenses (kuota 500 per produk)
INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active) VALUES
  ('lic_comp_hc_test_small_house',    'comp_hc_test', 'small_house',    500, 500, true),
  ('lic_comp_hc_test_nice_apartment', 'comp_hc_test', 'nice_apartment', 500, 500, true),
  ('lic_comp_hc_test_mansion',        'comp_hc_test', 'mansion',        500, 500, true)
ON CONFLICT (id) DO NOTHING;

-- 5. Company inventory (bahan 100, produk 0)
INSERT INTO public.company_inventory (company_id, resource_type, amount) VALUES
  ('comp_hc_test', 'stone',          100),
  ('comp_hc_test', 'steel',          100),
  ('comp_hc_test', 'small_house',    0),
  ('comp_hc_test', 'nice_apartment', 0),
  ('comp_hc_test', 'mansion',        0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

-- 6. Workplaces Jakarta/Capital dan Bandung
INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active) VALUES
  ('comp_hc_test_reg_id_capital_hc_small_1',   'comp_hc_test', 'reg_id_capital', 'small_house',    1.5, 10, 4, true),
  ('comp_hc_test_reg_id_bandung_hc_small_1',   'comp_hc_test', 'reg_id_bandung', 'small_house',    1.5, 10, 4, true),
  ('comp_hc_test_reg_id_capital_hc_apt_1',     'comp_hc_test', 'reg_id_capital', 'nice_apartment', 1.5, 10, 4, true),
  ('comp_hc_test_reg_id_bandung_hc_apt_1',     'comp_hc_test', 'reg_id_bandung', 'nice_apartment', 1.5, 10, 4, true),
  ('comp_hc_test_reg_id_capital_hc_mansion_1', 'comp_hc_test', 'reg_id_capital', 'mansion',        1.5, 10, 4, true),
  ('comp_hc_test_reg_id_bandung_hc_mansion_1', 'comp_hc_test', 'reg_id_bandung', 'mansion',        1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
