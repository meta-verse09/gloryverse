-- ============================================================================
-- Glory Verse — Fertilizing Factory (Engineering) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- Referensi documentation.html:
--   Fertilizing Factory (Engineering):
--   - Uses Manure (Storage 1000) from Recyclable Waste gathered by citizens.
--   - Produces Fertilizer used to put a resource in a region back to 100%:
--     Fertilizer (Storage 10) (Manure 80.0) (Electricity 35.0, Water 60.0)
--     (5.0 work hours, license for 15 uses).
--   -> rasio Manure 80.0 > 2 dikecilkan 1/10 menjadi 8.0; Electricity & Water hanya referensi.
--   Catatan: dengan stok awal Manure 100 dan rasio 8.0, kapasitas maks = 12.5 unit sebelum restok.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah.
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_fertilizing_factory_fertilizer', 'fertilizing_factory', 'manure', 8.0, NULL, NULL, 'fertilizer', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_ff_test', 'Nusantara Fertilizing Factory Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_ff_test_fertilizer', 'comp_ff_test', 'fertilizer', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_ff_test', 'manure',     100),
  ('comp_ff_test', 'fertilizer', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_ff_test_reg_id_capital_fertilizer_1', 'comp_ff_test', 'reg_id_capital', 'fertilizer', 1.5, 10, 4, true),
  ('comp_ff_test_reg_id_bandung_fertilizer_1', 'comp_ff_test', 'reg_id_bandung', 'fertilizer', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
