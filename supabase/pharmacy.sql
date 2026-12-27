-- ============================================================================
-- Glory Verse — Pharmacy (Guest Service) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- Referensi documentation.html (semua rasio <= 2, tidak dikecilkan; maks 2 bahan/RPC):
--   - Bandage:            herbal_extract 0.2, vegetable_extract 0.2 (Cotton/Elec/Water ref)
--   - First Aid Kit:      herbal_extract 0.1, cotton 0.1 (Plastic/Elec/Water ref)
--   - Viral Vaccine:      vaccine_serum 0.5, cotton 0.5 (Plastic/Elec ref)
--   - Bacterial Vaccine:  vaccine_serum 1.0, cotton 0.5 (Plastic/VegExt/Elec ref)
--   - Infectious Vaccine: vaccine_serum 1.5, cotton 1.0 (Plastic/HerbExt/VegExt/Elec ref)
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah.
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_pharmacy_bandage',            'pharmacy_bandage',            'herbal_extract', 0.2, 'vegetable_extract', 0.2, 'bandage',            1, NULL, NULL),
  ('rec_pharmacy_first_aid_kit',      'pharmacy_first_aid_kit',      'herbal_extract', 0.1, 'cotton',            0.1, 'first_aid_kit',      1, NULL, NULL),
  ('rec_pharmacy_viral_vaccine',      'pharmacy_viral_vaccine',      'vaccine_serum',  0.5, 'cotton',            0.5, 'viral_vaccine',      1, NULL, NULL),
  ('rec_pharmacy_bacterial_vaccine',  'pharmacy_bacterial_vaccine',  'vaccine_serum',  1.0, 'cotton',            0.5, 'bacterial_vaccine',  1, NULL, NULL),
  ('rec_pharmacy_infectious_vaccine', 'pharmacy_infectious_vaccine', 'vaccine_serum',  1.5, 'cotton',            1.0, 'infectious_vaccine', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_ph_test', 'Nusantara Pharmacy Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_ph_test_bandage',            'comp_ph_test', 'bandage',            500, 500, true),
  ('lic_comp_ph_test_first_aid_kit',      'comp_ph_test', 'first_aid_kit',      500, 500, true),
  ('lic_comp_ph_test_viral_vaccine',      'comp_ph_test', 'viral_vaccine',      500, 500, true),
  ('lic_comp_ph_test_bacterial_vaccine',  'comp_ph_test', 'bacterial_vaccine',  500, 500, true),
  ('lic_comp_ph_test_infectious_vaccine', 'comp_ph_test', 'infectious_vaccine', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_ph_test', 'herbal_extract',     100),
  ('comp_ph_test', 'vegetable_extract',  100),
  ('comp_ph_test', 'vaccine_serum',      100),
  ('comp_ph_test', 'cotton',             100),
  ('comp_ph_test', 'plastic',            100),
  ('comp_ph_test', 'bandage',            0),
  ('comp_ph_test', 'first_aid_kit',      0),
  ('comp_ph_test', 'viral_vaccine',      0),
  ('comp_ph_test', 'bacterial_vaccine',  0),
  ('comp_ph_test', 'infectious_vaccine', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_ph_test_reg_id_capital_bandage_1',            'comp_ph_test', 'reg_id_capital', 'bandage',            1.5, 10, 4, true),
  ('comp_ph_test_reg_id_bandung_bandage_1',            'comp_ph_test', 'reg_id_bandung', 'bandage',            1.5, 10, 4, true),
  ('comp_ph_test_reg_id_capital_first_aid_kit_1',      'comp_ph_test', 'reg_id_capital', 'first_aid_kit',      1.5, 10, 4, true),
  ('comp_ph_test_reg_id_bandung_first_aid_kit_1',      'comp_ph_test', 'reg_id_bandung', 'first_aid_kit',      1.5, 10, 4, true),
  ('comp_ph_test_reg_id_capital_viral_vaccine_1',      'comp_ph_test', 'reg_id_capital', 'viral_vaccine',      1.5, 10, 4, true),
  ('comp_ph_test_reg_id_bandung_viral_vaccine_1',      'comp_ph_test', 'reg_id_bandung', 'viral_vaccine',      1.5, 10, 4, true),
  ('comp_ph_test_reg_id_capital_bacterial_vaccine_1',  'comp_ph_test', 'reg_id_capital', 'bacterial_vaccine',  1.5, 10, 4, true),
  ('comp_ph_test_reg_id_bandung_bacterial_vaccine_1',  'comp_ph_test', 'reg_id_bandung', 'bacterial_vaccine',  1.5, 10, 4, true),
  ('comp_ph_test_reg_id_capital_infectious_vaccine_1', 'comp_ph_test', 'reg_id_capital', 'infectious_vaccine', 1.5, 10, 4, true),
  ('comp_ph_test_reg_id_bandung_infectious_vaccine_1', 'comp_ph_test', 'reg_id_bandung', 'infectious_vaccine', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
