-- ============================================================================
-- Glory Verse — Plastics Factory (Engineering) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- Referensi documentation.html:
--   Plastics Factory (Engineering):
--   - Uses Chemical Compounds (Storage 25) from the Refinery company.
--   - Produces Plastic (Storage 50) (Chemical Compounds 1.1) (Electricity 2.0, Water 0.5)
--     (1.0 work hours, license for 250 uses) to be used by: Parts Factory, Pharmacy.
--   -> rasio Chemical Compounds 1.1 <= 2 (tetap 1.1, tidak dikecilkan);
--      Electricity 2.0 & Water 0.5 hanya referensi.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah.
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_plastics_factory_plastic', 'plastics_factory', 'chemical_compounds', 1.1, NULL, NULL, 'plastic', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_pf_test', 'Nusantara Plastics Factory Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_pf_test_plastic', 'comp_pf_test', 'plastic', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_pf_test', 'chemical_compounds', 100),
  ('comp_pf_test', 'plastic',            0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_pf_test_reg_id_capital_plastic_1', 'comp_pf_test', 'reg_id_capital', 'plastic', 1.5, 10, 4, true),
  ('comp_pf_test_reg_id_bandung_plastic_1', 'comp_pf_test', 'reg_id_bandung', 'plastic', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
