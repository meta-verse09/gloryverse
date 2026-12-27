-- ============================================================================
-- Glory Verse — Sand Pit (Extraction / Sand) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- RPC public.work_shift & Edge Function smooth-service TIDAK diubah (sudah umum).
-- Stok awal region_resources mengikuti pola Oil Extraction: Capital 50, Bandung 15.
-- Catatan: public.work_shift mensyaratkan baris production_licenses aktif untuk 'sand'.
-- ============================================================================

INSERT INTO public.region_resources (region_id, resource_type, max_stock, stock_remaining)
VALUES
  ('reg_id_capital', 'sand', 50, 50),
  ('reg_id_bandung', 'sand', 15, 15)
ON CONFLICT (region_id, resource_type) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_sp_test', 'Nusantara Sand Pit Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_sp_test_sand', 'comp_sp_test', 'sand', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_sp_test', 'sand', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_sp_test_reg_id_capital_sand_1', 'comp_sp_test', 'reg_id_capital', 'sand', 1.5, 10, 4, true),
  ('comp_sp_test_reg_id_bandung_sand_1', 'comp_sp_test', 'reg_id_bandung', 'sand', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
