-- ============================================================================
-- Glory Verse — Laboratory (Engineering) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- Referensi documentation.html:
--   Laboratory (Engineering):
--   - Uses Herbs (Storage 200), Vegetables (Storage 200), Chemical Compounds (Storage 25).
--   - Herbal Extract (Storage 100) (Herbs 0.5, Chemical Compounds 0.1) (Elec 0.6, Water 0.9) (0.5j, lic 250)
--   - Vegetable Extract (Storage 100) (Vegetables 0.5, Chemical Compounds 0.1) (Elec 0.6, Water 0.9) (0.5j, lic 250)
--   -> Semua rasio <= 2 (tidak dikecilkan); Electricity & Water hanya referensi.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah.
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_laboratory_herbal_extract',    'laboratory_herbal_extract',    'herbs',      0.5, 'chemical_compounds', 0.1, 'herbal_extract',    1, NULL, NULL),
  ('rec_laboratory_vegetable_extract', 'laboratory_vegetable_extract', 'vegetables', 0.5, 'chemical_compounds', 0.1, 'vegetable_extract', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_lab_test', 'Nusantara Laboratory Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_lab_test_herbal_extract',    'comp_lab_test', 'herbal_extract',    500, 500, true),
  ('lic_comp_lab_test_vegetable_extract', 'comp_lab_test', 'vegetable_extract', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_lab_test', 'herbs',              100),
  ('comp_lab_test', 'vegetables',         100),
  ('comp_lab_test', 'chemical_compounds', 100),
  ('comp_lab_test', 'herbal_extract',     0),
  ('comp_lab_test', 'vegetable_extract',  0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_lab_test_reg_id_capital_herbal_extract_1',    'comp_lab_test', 'reg_id_capital', 'herbal_extract',    1.5, 10, 4, true),
  ('comp_lab_test_reg_id_bandung_herbal_extract_1',    'comp_lab_test', 'reg_id_bandung', 'herbal_extract',    1.5, 10, 4, true),
  ('comp_lab_test_reg_id_capital_vegetable_extract_1', 'comp_lab_test', 'reg_id_capital', 'vegetable_extract', 1.5, 10, 4, true),
  ('comp_lab_test_reg_id_bandung_vegetable_extract_1', 'comp_lab_test', 'reg_id_bandung', 'vegetable_extract', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
