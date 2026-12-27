-- ============================================================================
-- Glory Verse — Stone Quarry (Extraction / Stone) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- RPC public.work_shift & Edge Function smooth-service TIDAK diubah (sudah umum).
-- Stok awal region_resources mengikuti pola Sand Pit: Capital 50, Bandung 15.
-- Catatan: public.work_shift mensyaratkan baris production_licenses aktif untuk 'stone'.
-- ============================================================================

INSERT INTO public.region_resources (region_id, resource_type, max_stock, stock_remaining)
VALUES
  ('reg_id_capital', 'stone', 50, 50),
  ('reg_id_bandung', 'stone', 15, 15)
ON CONFLICT (region_id, resource_type) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_sq_test', 'Nusantara Stone Quarry Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_sq_test_stone', 'comp_sq_test', 'stone', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_sq_test', 'stone', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_sq_test_reg_id_capital_stone_1', 'comp_sq_test', 'reg_id_capital', 'stone', 1.5, 10, 4, true),
  ('comp_sq_test_reg_id_bandung_stone_1', 'comp_sq_test', 'reg_id_bandung', 'stone', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
