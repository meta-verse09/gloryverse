-- ============================================================================
-- Glory Verse — Pig Farm (Hand Working) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Aman dijalankan ulang (idempotent): tidak mereset stok, kuota, saldo,
-- inventaris, maupun data Gathering, Mill, Bakery, dan Cow Farm yang sudah ada.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah.
-- ============================================================================
-- CATATAN DOKUMENTASI (documentation.html):
--   Pig Farm memiliki 2 BAHAN BAKU (Corn Flour 0.2 + Vegetables 0.8) dan
--   1 OUTPUT (Bacon). Tidak ada output kedua di documentation.html.
--   Karena RPC production_shift saat ini tidak diubah (hanya 1 input_resource
--   + 1 output utama + opsional output2), maka:
--     - input_resource   = 'corn_flour' (ratio 1, aktif dipotong RPC)
--     - output_resource  = 'bacon' (ratio 1, output tunggal sesuai docs)
--     - output2_resource = NULL, output2_ratio = NULL
--   Stok awal company_inventory 'vegetables' (100) ikut di-seed untuk referensi
--   & kesiapan jika nanti RPC ditambah dukungan input kedua (input2_resource).
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
)
VALUES (
  'rec_pig_farm_bacon', 'pig_farm', 'corn_flour', 1,
  'bacon', 1, NULL, NULL
)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_pf_test', 'Nusantara Pig Farm Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_pf_test_bacon', 'comp_pf_test', 'bacon', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_pf_test', 'corn_flour', 100),
  ('comp_pf_test', 'vegetables', 100),
  ('comp_pf_test', 'bacon', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_pf_test_reg_id_capital_pig_farm_1', 'comp_pf_test', 'reg_id_capital', 'bacon', 1.5, 10, 4, true),
  ('comp_pf_test_reg_id_bandung_pig_farm_1', 'comp_pf_test', 'reg_id_bandung', 'bacon', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
