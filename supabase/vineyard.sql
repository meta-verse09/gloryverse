-- ============================================================================
-- Glory Verse — Vineyard (Grapes) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor.
-- Aman dijalankan ulang (idempotent): tidak mereset atau mengubah stok,
-- kuota, saldo, inventaris, maupun data Wood Cutter dan Coffee Plantation.
-- RPC work_shift & Edge Function smooth-service TIDAK diubah (sudah umum).
-- ============================================================================

INSERT INTO public.region_resources (region_id, resource_type, max_stock, stock_remaining)
VALUES
  ('reg_id_capital', 'grapes', 50, 50),
  ('reg_id_bandung', 'grapes', 15, 15)
ON CONFLICT (region_id, resource_type) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_vy_test', 'Nusantara Vineyard Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_vy_test_grapes', 'comp_vy_test', 'grapes', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_vy_test', 'grapes', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_vy_test_reg_id_capital_grapes_1', 'comp_vy_test', 'reg_id_capital', 'grapes', 1.5, 10, 4, true),
  ('comp_vy_test_reg_id_bandung_grapes_1', 'comp_vy_test', 'reg_id_bandung', 'grapes', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
