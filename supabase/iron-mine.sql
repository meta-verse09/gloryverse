-- ============================================================================
-- Glory Verse — Iron Mine (Extraction / Iron) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- RPC public.work_shift & Edge Function smooth-service TIDAK diubah (sudah umum).
-- Stok awal region_resources mengikuti pola Coal Mine: Capital 50, Bandung 15.
-- Catatan: public.work_shift mensyaratkan baris production_licenses aktif untuk 'iron'.
-- ============================================================================

INSERT INTO public.region_resources (region_id, resource_type, max_stock, stock_remaining)
VALUES
  ('reg_id_capital', 'iron', 50, 50),
  ('reg_id_bandung', 'iron', 15, 15)
ON CONFLICT (region_id, resource_type) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_im_test', 'Nusantara Iron Mine Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_im_test_iron', 'comp_im_test', 'iron', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_im_test', 'iron', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_im_test_reg_id_capital_iron_1', 'comp_im_test', 'reg_id_capital', 'iron', 1.5, 10, 4, true),
  ('comp_im_test_reg_id_bandung_iron_1', 'comp_im_test', 'reg_id_bandung', 'iron', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
