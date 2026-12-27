-- ============================================================================
-- Glory Verse — Attack Weapons Factory (Engineering) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- Referensi documentation.html:
--   Attack Weapons Factory (Engineering):
--   - Uses Steel (Storage 100) from Foundry and Wood (Storage 200) from Wood Cutter.
--   - Tier 1 (Standard): Small Knife, Flash Grenade, Beretta Pistol, Sight Riffle,
--     Rapid-Fire MG, Bazuka (Storage 25) (Steel 1.0, Wood 0.3) (Elec 1.2, Water 0.3) (1.5j, lic 200)
--   - Tier 2 (Heavy): Hunting Knife, Exploding Grenade, Desert Eagle, Lazer Sight Riffle,
--     Heavy MG, RPG (Storage 25) (Steel 2.0, Wood 0.6) (Elec 2.5, Water 0.6) (2.9j, lic 60)
--   -> Semua rasio <= 2 (tidak dikecilkan); Electricity & Water hanya referensi.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah.
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_attack_weapons_std',   'attack_weapons_std',   'steel', 1.0, 'wood', 0.3, 'attack_weapons_std',   1, NULL, NULL),
  ('rec_attack_weapons_heavy', 'attack_weapons_heavy', 'steel', 2.0, 'wood', 0.6, 'attack_weapons_heavy', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_awf_test', 'Nusantara Attack Weapons Factory Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_awf_test_std',   'comp_awf_test', 'attack_weapons_std',   500, 500, true),
  ('lic_comp_awf_test_heavy', 'comp_awf_test', 'attack_weapons_heavy', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_awf_test', 'steel',                100),
  ('comp_awf_test', 'wood',                 100),
  ('comp_awf_test', 'attack_weapons_std',   0),
  ('comp_awf_test', 'attack_weapons_heavy', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_awf_test_reg_id_capital_aw_std_1',   'comp_awf_test', 'reg_id_capital', 'attack_weapons_std',   1.5, 10, 4, true),
  ('comp_awf_test_reg_id_bandung_aw_std_1',   'comp_awf_test', 'reg_id_bandung', 'attack_weapons_std',   1.5, 10, 4, true),
  ('comp_awf_test_reg_id_capital_aw_heavy_1', 'comp_awf_test', 'reg_id_capital', 'attack_weapons_heavy', 1.5, 10, 4, true),
  ('comp_awf_test_reg_id_bandung_aw_heavy_1', 'comp_awf_test', 'reg_id_bandung', 'attack_weapons_heavy', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;

-- Perbaikan nama company Plastics Factory (poin 4).
-- Catatan: id 'comp_pf_test' juga dipakai supabase/pig-farm.sql (Nusantara Pig Farm Co.).
UPDATE public.companies
SET name = 'Nusantara Plastics Factory Co.'
WHERE id = 'comp_pf_test' AND name = 'Nusantara Pig Farm Co.';
