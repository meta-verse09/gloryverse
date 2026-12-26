-- ============================================================================
-- Glory Verse — Milk Factory (Hand Working) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Aman dijalankan ulang (idempotent): tidak mereset stok, kuota, saldo,
-- inventaris, maupun data Gathering, Mill, Bakery, Cow Farm, dan Pig Farm yang sudah ada.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah (sudah umum).
-- ============================================================================
-- Acuan documentation.html (referensi, belum dipotong RPC):
--   Raw Milk 1.1, Electricity 0.19, Water 0.35, 0.7 work hours, license 1600 uses.
-- Rasio sederhana pola produksi aktif:
--   1 raw_milk -> 1 processed_milk
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
)
VALUES (
  'rec_milk_factory_processed_milk', 'milk_factory', 'raw_milk', 1,
  'processed_milk', 1, NULL, NULL
)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_mf_test', 'Nusantara Milk Factory Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_mf_test_processed_milk', 'comp_mf_test', 'processed_milk', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_mf_test', 'raw_milk', 100),
  ('comp_mf_test', 'processed_milk', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_mf_test_reg_id_capital_milk_factory_1', 'comp_mf_test', 'reg_id_capital', 'processed_milk', 1.5, 10, 4, true),
  ('comp_mf_test_reg_id_bandung_milk_factory_1', 'comp_mf_test', 'reg_id_bandung', 'processed_milk', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
