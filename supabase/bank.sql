-- ============================================================================
-- Glory Verse — Bank (Writing and Aesthetics) Seed Data (Supabase Postgres)
-- Jalankan SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING). RPC production_shift & smooth-service TIDAK diubah.
-- Referensi documentation.html (maks 2 bahan/RPC; tidak ada rasio > 2):
--   Receipts (Storage 100): Paper 0.05, Ink 0.02
--     | ref: Electricity 0.1, Water 0.02 (0.20 work hours, license docs 800 uses)
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_bank_receipts', 'bank_receipts', 'paper', 0.05, 'ink', 0.02, 'receipts', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_bnk_test', 'Nusantara Bank Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_bnk_receipts', 'comp_bnk_test', 'receipts', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_bnk_test', 'paper',    100),
  ('comp_bnk_test', 'ink',      100),
  ('comp_bnk_test', 'receipts', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_bnk_cap_receipts_1', 'comp_bnk_test', 'reg_id_capital', 'receipts', 1.5, 10, 4, true),
  ('comp_bnk_bdg_receipts_1', 'comp_bnk_test', 'reg_id_bandung', 'receipts', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
