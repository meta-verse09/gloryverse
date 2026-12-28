-- ============================================================================
-- Glory Verse — Notary (Writing and Aesthetics) Seed Data (Supabase Postgres)
-- Jalankan SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING). RPC production_shift & smooth-service TIDAK diubah.
-- Referensi documentation.html (maks 2 bahan/RPC; semua rasio <= 2):
--   Forms (Governmental Form / Licensing Form / Military Form, Storage 150):
--     Paper 0.1, Ink 0.05 -> 1 Forms
--     | ref: Electricity 0.5, Water 0.09 (1.0 work hours, license docs 300 uses)
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_notary', 'notary', 'paper', 0.1, 'ink', 0.05, 'forms', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_nt_test', 'Nusantara Notary Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_nt_forms', 'comp_nt_test', 'forms', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_nt_test', 'paper', 100),
  ('comp_nt_test', 'ink',   100),
  ('comp_nt_test', 'forms', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_nt_cap_forms_1', 'comp_nt_test', 'reg_id_capital', 'forms', 1.5, 10, 4, true),
  ('comp_nt_bdg_forms_1', 'comp_nt_test', 'reg_id_bandung', 'forms', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
