-- ============================================================================
-- Glory Verse — Defense Weapons Factory (Engineering) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- Referensi documentation.html:
--   Defense Weapons Factory (Engineering):
--   - Uses Steel (Storage 100) from Foundry and Wood (Storage 200) from Wood Cutter.
--   - Tier 1 (Light): Light Helmet, Protective Gloves, Army Boots, Protective Glasses,
--     Lightweight Vest, Lightweight Shield (Storage 25) (Steel 1.0, Wood 0.3) (Elec 1.2, Water 0.3) (1.5j, lic 200)
--   - Tier 2 (Reinforced): Plated Helmet, Armoured Gloves, Reinforced Boots, Carbon Glasses,
--     Plated Vest, Reinforced Shield (Storage 25) (Steel 2.0, Wood 0.6) (Elec 2.5, Water 0.6) (2.9j, lic 60)
--   -> Semua rasio <= 2 (tidak dikecilkan); Electricity & Water hanya referensi.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah.
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_defense_weapons_light', 'defense_weapons_light', 'steel', 1.0, 'wood', 0.3, 'defense_weapons_light', 1, NULL, NULL),
  ('rec_defense_weapons_heavy', 'defense_weapons_heavy', 'steel', 2.0, 'wood', 0.6, 'defense_weapons_heavy', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_dwf_test', 'Nusantara Defense Weapons Factory Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_dwf_test_light', 'comp_dwf_test', 'defense_weapons_light', 500, 500, true),
  ('lic_comp_dwf_test_heavy', 'comp_dwf_test', 'defense_weapons_heavy', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_dwf_test', 'steel',                 100),
  ('comp_dwf_test', 'wood',                  100),
  ('comp_dwf_test', 'defense_weapons_light', 0),
  ('comp_dwf_test', 'defense_weapons_heavy', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_dwf_test_reg_id_capital_dw_light_1', 'comp_dwf_test', 'reg_id_capital', 'defense_weapons_light', 1.5, 10, 4, true),
  ('comp_dwf_test_reg_id_bandung_dw_light_1', 'comp_dwf_test', 'reg_id_bandung', 'defense_weapons_light', 1.5, 10, 4, true),
  ('comp_dwf_test_reg_id_capital_dw_heavy_1', 'comp_dwf_test', 'reg_id_capital', 'defense_weapons_heavy', 1.5, 10, 4, true),
  ('comp_dwf_test_reg_id_bandung_dw_heavy_1', 'comp_dwf_test', 'reg_id_bandung', 'defense_weapons_heavy', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
