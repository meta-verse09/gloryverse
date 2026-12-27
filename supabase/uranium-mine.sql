-- ============================================================================
-- Glory Verse — Uranium Mine (Extraction / Uranium) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- Aturan khusus documentation.html:
--   "5 Uranium regions will change every month in a random way - Capital regions not included"
-- Untuk sekarang rotasi otomatis BELUM dibangun: seed HANYA di region non-capital
-- Bandung (reg_id_bandung), TIDAK ADA workplace/stok untuk Jakarta/Capital.
-- RPC public.work_shift & Edge Function smooth-service TIDAK diubah (sudah umum).
-- Catatan: public.work_shift mensyaratkan baris production_licenses aktif untuk 'uranium'.
-- ============================================================================

INSERT INTO public.region_resources (region_id, resource_type, max_stock, stock_remaining)
VALUES
  ('reg_id_bandung', 'uranium', 15, 15)
ON CONFLICT (region_id, resource_type) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_um_test', 'Nusantara Uranium Mine Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_um_test_uranium', 'comp_um_test', 'uranium', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_um_test', 'uranium', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_um_test_reg_id_bandung_uranium_1', 'comp_um_test', 'reg_id_bandung', 'uranium', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
