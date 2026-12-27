-- ============================================================================
-- Glory Verse — Milk and Coffee Shop (Guest Service) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- Referensi documentation.html:
--   Milk and Coffee Shop (Guest Servicing):
--   - Coffee (Storage 750) (Coffee Beans 0.04) (Elec 0.07, Water 0.07) (0.4j, lic 2500)
--     -> rasio <= 2 tetap coffee_beans 0.04.
--   - Milk Jug (Storage 300) (Processed Milk 0.2) (Elec 0.07, Water 0.07) (0.3j, lic 1800)
--     -> rasio <= 2 tetap processed_milk 0.2.
--   - Mocaccino (Storage 250) (Coffee Beans 0.04, Processed Milk 0.1, Chocolate 0.5)
--     (Elec 0.07, Water 0.07) (1.0j, lic 1000)
--     -> maks 2 bahan dipotong RPC (2 terbesar): chocolate 0.5 & processed_milk 0.1.
--     -> coffee_beans 0.04, Electricity, & Water hanya referensi. Semua rasio <= 2.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah.
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_milk_coffee_shop_coffee',    'milk_coffee_shop_coffee',    'coffee_beans',   0.04, NULL,             NULL, 'coffee',    1, NULL, NULL),
  ('rec_milk_coffee_shop_milk_jug',  'milk_coffee_shop_milk_jug',  'processed_milk', 0.2,  NULL,             NULL, 'milk_jug',  1, NULL, NULL),
  ('rec_milk_coffee_shop_mocaccino', 'milk_coffee_shop_mocaccino', 'chocolate',      0.5,  'processed_milk', 0.1,  'mocaccino', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_mcs_test', 'Nusantara Milk Coffee Shop Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_mcs_test_coffee',    'comp_mcs_test', 'coffee',    500, 500, true),
  ('lic_comp_mcs_test_milk_jug',  'comp_mcs_test', 'milk_jug',  500, 500, true),
  ('lic_comp_mcs_test_mocaccino', 'comp_mcs_test', 'mocaccino', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_mcs_test', 'coffee_beans',   100),
  ('comp_mcs_test', 'processed_milk', 100),
  ('comp_mcs_test', 'chocolate',      100),
  ('comp_mcs_test', 'coffee',         0),
  ('comp_mcs_test', 'milk_jug',       0),
  ('comp_mcs_test', 'mocaccino',      0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_mcs_test_reg_id_capital_coffee_1',    'comp_mcs_test', 'reg_id_capital', 'coffee',    1.5, 10, 4, true),
  ('comp_mcs_test_reg_id_bandung_coffee_1',    'comp_mcs_test', 'reg_id_bandung', 'coffee',    1.5, 10, 4, true),
  ('comp_mcs_test_reg_id_capital_milk_jug_1',  'comp_mcs_test', 'reg_id_capital', 'milk_jug',  1.5, 10, 4, true),
  ('comp_mcs_test_reg_id_bandung_milk_jug_1',  'comp_mcs_test', 'reg_id_bandung', 'milk_jug',  1.5, 10, 4, true),
  ('comp_mcs_test_reg_id_capital_mocaccino_1', 'comp_mcs_test', 'reg_id_capital', 'mocaccino', 1.5, 10, 4, true),
  ('comp_mcs_test_reg_id_bandung_mocaccino_1', 'comp_mcs_test', 'reg_id_bandung', 'mocaccino', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
