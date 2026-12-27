-- ============================================================================
-- Glory Verse — Military Factory (Engineering) Seed Data (Supabase Postgres)
-- Jalankan SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING). RPC production_shift & smooth-service TIDAK diubah.
-- Referensi documentation.html (maks 2 bahan/RPC; rasio > 2 dikecilkan 1/10):
--   Chemical Bomb:    military_parts 2.0, processed_fuel 1.0 (10/10) | ref: Chem 5, Elec 45, Wtr 10
--   Nuclear Bomb:     military_parts 1.0 (10/10), processed_fuel 3.5 (35/10) | ref: U 5, Elec 80, Wtr 15
--   Ballistic Missile:military_parts 1.0, processed_fuel 1.0 (10/10) | ref: Elec 20, Wtr 2
--   Heavy Tank:       military_parts 0.5 (5/10), military_schematic 2.0 | ref: Elec 25, Wtr 5
--   Bomber Jet:       military_parts 0.8 (8/10), military_schematic 0.4 (4/10) | ref: Elec 40, Wtr 9
--   Vehicle Upgrade:  military_parts 0.2, military_schematic 0.5 | ref: U 0.05, Elec 10, Wtr 3
--   Gas Mask:         military_parts 0.2, military_schematic 0.6 | ref: Elec 5, Wtr 1
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_military_chemical_bomb',     'military_chemical_bomb',     'military_parts', 2.0, 'processed_fuel',     1.0, 'chemical_bomb',            1, NULL, NULL),
  ('rec_military_nuclear_bomb',      'military_nuclear_bomb',      'military_parts', 1.0, 'processed_fuel',     3.5, 'nuclear_bomb',             1, NULL, NULL),
  ('rec_military_ballistic_missile', 'military_ballistic_missile', 'military_parts', 1.0, 'processed_fuel',     1.0, 'ballistic_missile',        1, NULL, NULL),
  ('rec_military_heavy_tank',        'military_heavy_tank',        'military_parts', 0.5, 'military_schematic', 2.0, 'heavy_tank',               1, NULL, NULL),
  ('rec_military_bomber_jet',        'military_bomber_jet',        'military_parts', 0.8, 'military_schematic', 0.4, 'bomber_jet',               1, NULL, NULL),
  ('rec_military_vehicle_upgrade',   'military_vehicle_upgrade',   'military_parts', 0.2, 'military_schematic', 0.5, 'military_vehicle_upgrade', 1, NULL, NULL),
  ('rec_military_gas_mask',          'military_gas_mask',          'military_parts', 0.2, 'military_schematic', 0.6, 'gas_mask',                 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_milf_test', 'Nusantara Military Factory Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_milf_chemical_bomb',     'comp_milf_test', 'chemical_bomb',            500, 500, true),
  ('lic_comp_milf_nuclear_bomb',      'comp_milf_test', 'nuclear_bomb',             500, 500, true),
  ('lic_comp_milf_ballistic_missile', 'comp_milf_test', 'ballistic_missile',        500, 500, true),
  ('lic_comp_milf_heavy_tank',        'comp_milf_test', 'heavy_tank',               500, 500, true),
  ('lic_comp_milf_bomber_jet',        'comp_milf_test', 'bomber_jet',               500, 500, true),
  ('lic_comp_milf_vehicle_upgrade',   'comp_milf_test', 'military_vehicle_upgrade', 500, 500, true),
  ('lic_comp_milf_gas_mask',          'comp_milf_test', 'gas_mask',                 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_milf_test', 'military_parts',           100),
  ('comp_milf_test', 'processed_fuel',           100),
  ('comp_milf_test', 'chemical_compounds',       100),
  ('comp_milf_test', 'uranium',                  100),
  ('comp_milf_test', 'military_schematic',       100),
  ('comp_milf_test', 'chemical_bomb',            0),
  ('comp_milf_test', 'nuclear_bomb',             0),
  ('comp_milf_test', 'ballistic_missile',        0),
  ('comp_milf_test', 'heavy_tank',               0),
  ('comp_milf_test', 'bomber_jet',               0),
  ('comp_milf_test', 'military_vehicle_upgrade', 0),
  ('comp_milf_test', 'gas_mask',                 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_milf_cap_chemical_bomb_1',     'comp_milf_test', 'reg_id_capital', 'chemical_bomb',            1.5, 10, 4, true),
  ('comp_milf_bdg_chemical_bomb_1',     'comp_milf_test', 'reg_id_bandung', 'chemical_bomb',            1.5, 10, 4, true),
  ('comp_milf_cap_nuclear_bomb_1',      'comp_milf_test', 'reg_id_capital', 'nuclear_bomb',             1.5, 10, 4, true),
  ('comp_milf_bdg_nuclear_bomb_1',      'comp_milf_test', 'reg_id_bandung', 'nuclear_bomb',             1.5, 10, 4, true),
  ('comp_milf_cap_ballistic_missile_1', 'comp_milf_test', 'reg_id_capital', 'ballistic_missile',        1.5, 10, 4, true),
  ('comp_milf_bdg_ballistic_missile_1', 'comp_milf_test', 'reg_id_bandung', 'ballistic_missile',        1.5, 10, 4, true),
  ('comp_milf_cap_heavy_tank_1',        'comp_milf_test', 'reg_id_capital', 'heavy_tank',               1.5, 10, 4, true),
  ('comp_milf_bdg_heavy_tank_1',        'comp_milf_test', 'reg_id_bandung', 'heavy_tank',               1.5, 10, 4, true),
  ('comp_milf_cap_bomber_jet_1',        'comp_milf_test', 'reg_id_capital', 'bomber_jet',               1.5, 10, 4, true),
  ('comp_milf_bdg_bomber_jet_1',        'comp_milf_test', 'reg_id_bandung', 'bomber_jet',               1.5, 10, 4, true),
  ('comp_milf_cap_vehicle_upgrade_1',   'comp_milf_test', 'reg_id_capital', 'military_vehicle_upgrade', 1.5, 10, 4, true),
  ('comp_milf_bdg_vehicle_upgrade_1',   'comp_milf_test', 'reg_id_bandung', 'military_vehicle_upgrade', 1.5, 10, 4, true),
  ('comp_milf_cap_gas_mask_1',          'comp_milf_test', 'reg_id_capital', 'gas_mask',                 1.5, 10, 4, true),
  ('comp_milf_bdg_gas_mask_1',          'comp_milf_test', 'reg_id_bandung', 'gas_mask',                 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
