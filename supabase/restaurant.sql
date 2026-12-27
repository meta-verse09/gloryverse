-- ============================================================================
-- Glory Verse — Restaurant (Guest Service) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- Referensi documentation.html (semua rasio <= 2, tidak dikecilkan; maks 2 bahan/RPC):
--   - Coffee:    coffee_beans 0.04 (Elec/Water ref)
--   - Breakfast: bread 0.4, bacon 0.2 (Vegetables 0.1/Elec/Water ref)
--   - Snack:     bread 0.1, cheese 0.1 (Elec/Water ref)
--   - Lunch:     meat 0.2, vegetables 0.15 (Elec/Water ref)
--   - Dinner:    meat 0.2, vegetables 0.15 (Elec/Water ref)
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah.
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_restaurant_coffee',    'restaurant_coffee',    'coffee_beans', 0.04, NULL,         NULL, 'coffee',    1, NULL, NULL),
  ('rec_restaurant_breakfast', 'restaurant_breakfast', 'bread',        0.4,  'bacon',      0.2,  'breakfast', 1, NULL, NULL),
  ('rec_restaurant_snack',     'restaurant_snack',     'bread',        0.1,  'cheese',     0.1,  'snack',     1, NULL, NULL),
  ('rec_restaurant_lunch',     'restaurant_lunch',     'meat',         0.2,  'vegetables', 0.15, 'lunch',     1, NULL, NULL),
  ('rec_restaurant_dinner',    'restaurant_dinner',    'meat',         0.2,  'vegetables', 0.15, 'dinner',    1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_rs_test', 'Nusantara Restaurant Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_rs_test_coffee',    'comp_rs_test', 'coffee',    500, 500, true),
  ('lic_comp_rs_test_breakfast', 'comp_rs_test', 'breakfast', 500, 500, true),
  ('lic_comp_rs_test_snack',     'comp_rs_test', 'snack',     500, 500, true),
  ('lic_comp_rs_test_lunch',     'comp_rs_test', 'lunch',     500, 500, true),
  ('lic_comp_rs_test_dinner',    'comp_rs_test', 'dinner',    500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_rs_test', 'coffee_beans', 100),
  ('comp_rs_test', 'meat',         100),
  ('comp_rs_test', 'bread',        100),
  ('comp_rs_test', 'bacon',        100),
  ('comp_rs_test', 'vegetables',   100),
  ('comp_rs_test', 'cheese',       100),
  ('comp_rs_test', 'coffee',       0),
  ('comp_rs_test', 'breakfast',    0),
  ('comp_rs_test', 'snack',        0),
  ('comp_rs_test', 'lunch',        0),
  ('comp_rs_test', 'dinner',       0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_rs_test_reg_id_capital_coffee_1',    'comp_rs_test', 'reg_id_capital', 'coffee',    1.5, 10, 4, true),
  ('comp_rs_test_reg_id_bandung_coffee_1',    'comp_rs_test', 'reg_id_bandung', 'coffee',    1.5, 10, 4, true),
  ('comp_rs_test_reg_id_capital_breakfast_1', 'comp_rs_test', 'reg_id_capital', 'breakfast', 1.5, 10, 4, true),
  ('comp_rs_test_reg_id_bandung_breakfast_1', 'comp_rs_test', 'reg_id_bandung', 'breakfast', 1.5, 10, 4, true),
  ('comp_rs_test_reg_id_capital_snack_1',     'comp_rs_test', 'reg_id_capital', 'snack',     1.5, 10, 4, true),
  ('comp_rs_test_reg_id_bandung_snack_1',     'comp_rs_test', 'reg_id_bandung', 'snack',     1.5, 10, 4, true),
  ('comp_rs_test_reg_id_capital_lunch_1',     'comp_rs_test', 'reg_id_capital', 'lunch',     1.5, 10, 4, true),
  ('comp_rs_test_reg_id_bandung_lunch_1',     'comp_rs_test', 'reg_id_bandung', 'lunch',     1.5, 10, 4, true),
  ('comp_rs_test_reg_id_capital_dinner_1',    'comp_rs_test', 'reg_id_capital', 'dinner',    1.5, 10, 4, true),
  ('comp_rs_test_reg_id_bandung_dinner_1',    'comp_rs_test', 'reg_id_bandung', 'dinner',    1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
