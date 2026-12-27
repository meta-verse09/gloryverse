-- ============================================================================
-- Glory Verse — Paper Mill (Hand Working, 2 Produk Terpisah) Seed Data
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Aman dijalankan ulang (idempotent): tidak mereset stok, kuota, saldo,
-- inventaris, maupun data Gathering, Mill, Bakery, Cow Farm, Pig Farm,
-- Milk Factory, Foundry, dan Glass Factory yang sudah ada.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah (sudah umum).
-- ============================================================================
-- Acuan documentation.html (tidak ada rasio bahan > 2, dipakai langsung):
--   - Paper:        docs Wood 0.1, Elec 0.3, Water 0.07, 1.0j, lic 400
--       -> aktif: paper_mill_paper:        0.1 wood   -> 1 paper
--   - Cotton Paper: docs Cotton 1.0, Elec 0.3, Water 0.07, 2.0j, lic 300
--       -> aktif: paper_mill_cotton_paper: 1.0 cotton -> 1 cotton_paper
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
    'rec_paper_mill_paper', 'paper_mill_paper',
    'wood', 0.1,
    NULL, NULL,
    'paper', 1,
    NULL, NULL
  ),
  (
    'rec_paper_mill_cotton_paper', 'paper_mill_cotton_paper',
    'cotton', 1,
    NULL, NULL,
    'cotton_paper', 1,
    NULL, NULL
  )
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_pm_test', 'Nusantara Paper Mill Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_pm_test_paper',        'comp_pm_test', 'paper',        500, 500, true),
  ('lic_comp_pm_test_cotton_paper', 'comp_pm_test', 'cotton_paper', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_pm_test', 'wood', 100),
  ('comp_pm_test', 'cotton', 100),
  ('comp_pm_test', 'paper', 0),
  ('comp_pm_test', 'cotton_paper', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_pm_test_reg_id_capital_pm_paper_1',        'comp_pm_test', 'reg_id_capital', 'paper',        1.5, 10, 4, true),
  ('comp_pm_test_reg_id_bandung_pm_paper_1',        'comp_pm_test', 'reg_id_bandung', 'paper',        1.5, 10, 4, true),
  ('comp_pm_test_reg_id_capital_pm_cotton_paper_1', 'comp_pm_test', 'reg_id_capital', 'cotton_paper', 1.5, 10, 4, true),
  ('comp_pm_test_reg_id_bandung_pm_cotton_paper_1', 'comp_pm_test', 'reg_id_bandung', 'cotton_paper', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
