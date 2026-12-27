-- ============================================================================
-- Glory Verse — Recycling Center (Hand Working, 3 Produk Terpisah) Seed Data
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Aman dijalankan ulang (idempotent): tidak mereset stok, kuota, saldo,
-- inventaris, maupun data Gathering, Mill, Bakery, Cow Farm, Pig Farm,
-- Milk Factory, Foundry, Glass Factory, dan Paper Mill yang sudah ada.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah (sudah umum).
-- ============================================================================
-- Acuan documentation.html (karena semua rasio bahan > 2, dikecilkan 1/10):
--   - Steel:   docs Metal Scraps 50.0,   Elec 2.0,  Water 1.0, 0.8j, lic 300
--       -> aktif: recycling_center_steel:   5.0 metal_scraps   -> 1 steel
--   - Fabrics: docs Cloth Scraps 70.0,   Elec 3.0,  Water 2.0, 1.0j, lic 300
--       -> aktif: recycling_center_fabrics: 7.0 cloth_scraps   -> 1 fabrics
--   - Plastic: docs Plastic Scraps 100.0, Elec 14.0, Water 6.0, 2.0j, lic 300
--       -> aktif: recycling_center_plastic: 10.0 plastic_scraps -> 1 plastic
--
-- CATATAN UJI COBA:
--   Dengan stok awal 100/bahan dan rasio 5 / 7 / 10, 1 shift (PROD ~45-100)
--   membutuhkan 225-1000 scraps sehingga RPC akan menolak karena stok kurang.
--   Untuk tes shift nyata, tambah stok scraps di company_inventory atau sesuaikan
--   rasio ke 1/100 (0.5 / 0.7 / 1.0).
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type,
  input_resource, input_ratio,
  input2_resource, input2_ratio,
  output_resource, output_ratio,
  output2_resource, output2_ratio
)
VALUES
  (
    'rec_recycling_center_steel', 'recycling_center_steel',
    'metal_scraps', 5,
    NULL, NULL,
    'steel', 1,
    NULL, NULL
  ),
  (
    'rec_recycling_center_fabrics', 'recycling_center_fabrics',
    'cloth_scraps', 7,
    NULL, NULL,
    'fabrics', 1,
    NULL, NULL
  ),
  (
    'rec_recycling_center_plastic', 'recycling_center_plastic',
    'plastic_scraps', 10,
    NULL, NULL,
    'plastic', 1,
    NULL, NULL
  )
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_rc_test', 'Nusantara Recycling Center Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_rc_test_steel',   'comp_rc_test', 'steel',   500, 500, true),
  ('lic_comp_rc_test_fabrics', 'comp_rc_test', 'fabrics', 500, 500, true),
  ('lic_comp_rc_test_plastic', 'comp_rc_test', 'plastic', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_rc_test', 'metal_scraps',   100),
  ('comp_rc_test', 'cloth_scraps',   100),
  ('comp_rc_test', 'plastic_scraps', 100),
  ('comp_rc_test', 'steel',          0),
  ('comp_rc_test', 'fabrics',        0),
  ('comp_rc_test', 'plastic',        0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_rc_test_reg_id_capital_rc_steel_1',   'comp_rc_test', 'reg_id_capital', 'steel',   1.5, 10, 4, true),
  ('comp_rc_test_reg_id_bandung_rc_steel_1',   'comp_rc_test', 'reg_id_bandung', 'steel',   1.5, 10, 4, true),
  ('comp_rc_test_reg_id_capital_rc_fabrics_1', 'comp_rc_test', 'reg_id_capital', 'fabrics', 1.5, 10, 4, true),
  ('comp_rc_test_reg_id_bandung_rc_fabrics_1', 'comp_rc_test', 'reg_id_bandung', 'fabrics', 1.5, 10, 4, true),
  ('comp_rc_test_reg_id_capital_rc_plastic_1', 'comp_rc_test', 'reg_id_capital', 'plastic', 1.5, 10, 4, true),
  ('comp_rc_test_reg_id_bandung_rc_plastic_1', 'comp_rc_test', 'reg_id_bandung', 'plastic', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
