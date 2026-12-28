-- ============================================================================
-- Glory Verse — Clothes Factory (Writing and Aesthetics) Seed Data (Supabase Postgres)
-- Jalankan SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING). RPC production_shift & smooth-service TIDAK diubah.
-- Referensi documentation.html (maks 2 bahan/RPC; semua rasio <= 2):
--   Clothes utama (pola Jeans, Fabrics): Fabrics 0.25 -> 1 Clothes
--     | ref: Electricity 0.4, Water 0.4 (1.0 work hours, license docs 200 uses)
--   Bahan lain referensi grup lain: Leather (Storage 50), Polyester (Storage 25).
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_clothes_factory', 'clothes_factory', 'fabrics', 0.25, NULL, NULL, 'clothes', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_cf_test', 'Nusantara Clothes Factory Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_cf_clothes', 'comp_cf_test', 'clothes', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_cf_test', 'fabrics',   100),
  ('comp_cf_test', 'leather',   100),
  ('comp_cf_test', 'polyester', 100),
  ('comp_cf_test', 'clothes',   0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_cf_cap_clothes_1', 'comp_cf_test', 'reg_id_capital', 'clothes', 1.5, 10, 4, true),
  ('comp_cf_bdg_clothes_1', 'comp_cf_test', 'reg_id_bandung', 'clothes', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
