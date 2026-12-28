-- ============================================================================
-- Glory Verse — Newspaper (Writing and Aesthetics) Seed Data (Supabase Postgres)
-- Jalankan SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING). RPC production_shift & smooth-service TIDAK diubah.
-- Referensi documentation.html (maks 2 bahan/RPC; semua rasio <= 2):
--   Newspaper: Paper 0.02, Ink 0.005 -> 1 Newspaper (Storage 1000)
--     | ref: Electricity 0.1, Water 0.02 (0.02 work hours, license docs 1200 uses)
--   Aturan energi docs: membaca koran +2 energi per artikel (premium hingga 3%),
--     maksimal 10 artikel per 24 jam.
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_newspaper', 'newspaper', 'paper', 0.02, 'ink', 0.005, 'newspaper', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_np_test', 'Nusantara Newspaper Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_np_newspaper', 'comp_np_test', 'newspaper', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_np_test', 'paper',     100),
  ('comp_np_test', 'ink',       100),
  ('comp_np_test', 'newspaper', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_np_cap_newspaper_1', 'comp_np_test', 'reg_id_capital', 'newspaper', 1.5, 10, 4, true),
  ('comp_np_bdg_newspaper_1', 'comp_np_test', 'reg_id_bandung', 'newspaper', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
