-- ============================================================================
-- Glory Verse — Brewery (Guest Service / Beer Pint) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- Referensi documentation.html:
--   Brewery (Guest Servicing): Uses Wheat (Storage 200) from Cereal Farm.
--   Beer Pint (Storage 200) (Wheat 0.5) (Electricity 0.1, Water 0.2)
--   (0.5 work hours, license for 1000 uses).
-- Rasio Wheat 0.5 <= 2 (tidak perlu dikecilkan).
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah.
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_brewery_beer_pint', 'brewery', 'wheat', 0.5, NULL, NULL, 'beer_pint', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_br_test', 'Nusantara Brewery Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_br_test_beer_pint', 'comp_br_test', 'beer_pint', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_br_test', 'wheat',     100),
  ('comp_br_test', 'beer_pint', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_br_test_reg_id_capital_beer_pint_1', 'comp_br_test', 'reg_id_capital', 'beer_pint', 1.5, 10, 4, true),
  ('comp_br_test_reg_id_bandung_beer_pint_1', 'comp_br_test', 'reg_id_bandung', 'beer_pint', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
