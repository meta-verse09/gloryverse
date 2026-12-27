-- ============================================================================
-- Glory Verse — Glass Factory (Hand Working, 2 Produk Terpisah) Seed Data
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Aman dijalankan ulang (idempotent): tidak mereset stok, kuota, saldo,
-- inventaris, maupun data Gathering, Mill, Bakery, Cow Farm, Pig Farm,
-- Milk Factory, dan Foundry yang sudah ada.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah (sudah umum).
-- ============================================================================
-- Acuan documentation.html (rasio aktif = 1/10 dari dokumentasi):
--   - House Window: docs Sand 4.0, Wood 12.0, Elec 1.0, Water 0.5, 3.0j, lic 200
--       -> aktif: glass_factory_window: 0.4 sand + 1.2 wood -> 1 house_window
--   - Glass Panel:  docs Sand 2.0, Elec 1.0, Water 0.5, 2.0j, lic 200
--       -> aktif: glass_factory_panel:  0.2 sand -> 1 glass_panel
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
    'rec_glass_factory_window', 'glass_factory_window',
    'sand', 0.4,
    'wood', 1.2,
    'house_window', 1,
    NULL, NULL
  ),
  (
    'rec_glass_factory_panel', 'glass_factory_panel',
    'sand', 0.2,
    NULL, NULL,
    'glass_panel', 1,
    NULL, NULL
  )
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_gf_test', 'Nusantara Glass Factory Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_gf_test_house_window', 'comp_gf_test', 'house_window', 500, 500, true),
  ('lic_comp_gf_test_glass_panel',  'comp_gf_test', 'glass_panel',  500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_gf_test', 'sand', 100),
  ('comp_gf_test', 'wood', 100),
  ('comp_gf_test', 'house_window', 0),
  ('comp_gf_test', 'glass_panel', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_gf_test_reg_id_capital_gf_window_1', 'comp_gf_test', 'reg_id_capital', 'house_window', 1.5, 10, 4, true),
  ('comp_gf_test_reg_id_bandung_gf_window_1', 'comp_gf_test', 'reg_id_bandung', 'house_window', 1.5, 10, 4, true),
  ('comp_gf_test_reg_id_capital_gf_panel_1',  'comp_gf_test', 'reg_id_capital', 'glass_panel',  1.5, 10, 4, true),
  ('comp_gf_test_reg_id_bandung_gf_panel_1',  'comp_gf_test', 'reg_id_bandung', 'glass_panel',  1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
