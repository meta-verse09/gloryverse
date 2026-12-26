-- ============================================================================
-- Glory Verse — Vegetable Farm (Vegetables) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Aman dijalankan ulang (idempotent): tidak mereset atau mengubah stok,
-- kuota, saldo, inventaris, maupun data wood/coffee/grapes/cotton/cereal.
-- RPC work_shift & Edge Function smooth-service TIDAK diubah (sudah umum).
-- ============================================================================

INSERT INTO public.region_resources (region_id, resource_type, max_stock, stock_remaining)
VALUES
  ('reg_id_capital', 'vegetables', 50, 50),
  ('reg_id_bandung', 'vegetables', 15, 15)
ON CONFLICT (region_id, resource_type) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_vg_test', 'Nusantara Vegetable Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_vg_test_vegetables', 'comp_vg_test', 'vegetables', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_vg_test', 'vegetables', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_vg_test_reg_id_capital_vegetables_1', 'comp_vg_test', 'reg_id_capital', 'vegetables', 1.5, 10, 4, true),
  ('comp_vg_test_reg_id_bandung_vegetables_1', 'comp_vg_test', 'reg_id_bandung', 'vegetables', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
