-- ============================================================================
-- Glory Verse — Filling Station (Guest Service) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- Referensi documentation.html:
--   Filling Station (Guest Servicing): Uses Processed Fuel (Storage 150) from Refinery.
--   - Diesel (Storage 500) (Processed Fuel 0.05) (Elec 0.05, Water 0.01) (0.04j, lic 2000)
--     -> rasio <= 2 tetap processed_fuel 0.05.
--   - Kerosene (Storage 500) (Processed Fuel 0.1) (Elec 0.1, Water 0.02) (0.08j, lic 1000)
--     -> rasio <= 2 tetap processed_fuel 0.1.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah.
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_filling_station_diesel',   'filling_station_diesel',   'processed_fuel', 0.05, NULL, NULL, 'diesel',   1, NULL, NULL),
  ('rec_filling_station_kerosene', 'filling_station_kerosene', 'processed_fuel', 0.1,  NULL, NULL, 'kerosene', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_fs_test', 'Nusantara Filling Station Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_fs_test_diesel',   'comp_fs_test', 'diesel',   500, 500, true),
  ('lic_comp_fs_test_kerosene', 'comp_fs_test', 'kerosene', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_fs_test', 'processed_fuel', 100),
  ('comp_fs_test', 'diesel',         0),
  ('comp_fs_test', 'kerosene',       0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_fs_test_reg_id_capital_diesel_1',   'comp_fs_test', 'reg_id_capital', 'diesel',   1.5, 10, 4, true),
  ('comp_fs_test_reg_id_bandung_diesel_1',   'comp_fs_test', 'reg_id_bandung', 'diesel',   1.5, 10, 4, true),
  ('comp_fs_test_reg_id_capital_kerosene_1', 'comp_fs_test', 'reg_id_capital', 'kerosene', 1.5, 10, 4, true),
  ('comp_fs_test_reg_id_bandung_kerosene_1', 'comp_fs_test', 'reg_id_bandung', 'kerosene', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
