-- ============================================================================
-- Glory Verse — Bakery (Hand Working) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Aman dijalankan ulang (idempotent): tidak mereset stok, kuota, saldo,
-- inventaris, maupun data Gathering & Mill yang sudah ada.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah (sudah umum).
-- ============================================================================

INSERT INTO public.production_recipes (id, workplace_type, input_resource, input_ratio, output_resource, output_ratio)
VALUES
  ('rec_bakery_bread', 'bakery', 'wheat_flour', 1, 'bread', 1)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_bk_test', 'Nusantara Bakery Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_bk_test_bread', 'comp_bk_test', 'bread', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_bk_test', 'wheat_flour', 100),
  ('comp_bk_test', 'bread', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_bk_test_reg_id_capital_bakery_1', 'comp_bk_test', 'reg_id_capital', 'bread', 1.5, 10, 4, true),
  ('comp_bk_test_reg_id_bandung_bakery_1', 'comp_bk_test', 'reg_id_bandung', 'bread', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
