-- ============================================================================
-- Glory Verse — Fabrics Factory (Writing and Aesthetics) Seed Data (Supabase Postgres)
-- Jalankan SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING). RPC production_shift & smooth-service TIDAK diubah.
-- Referensi documentation.html (maks 2 bahan/RPC; semua rasio <= 2):
--   Fabrics Factory: Cotton 0.3 -> 1 Fabrics (Storage 50)
--     | ref: Electricity 0.6, Water 0.6 (1.0 work hours, license docs 180 uses)
--   Konsumen: Clothes Factory, Vehicles Factory.
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_fabrics_factory', 'fabrics_factory', 'cotton', 0.3, NULL, NULL, 'fabrics', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_ff_test', 'Nusantara Fabrics Factory Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_ff_fabrics', 'comp_ff_test', 'fabrics', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_ff_test', 'cotton',  100),
  ('comp_ff_test', 'fabrics', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_ff_cap_fabrics_1', 'comp_ff_test', 'reg_id_capital', 'fabrics', 1.5, 10, 4, true),
  ('comp_ff_bdg_fabrics_1', 'comp_ff_test', 'reg_id_bandung', 'fabrics', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
