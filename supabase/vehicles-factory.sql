-- ============================================================================
-- Glory Verse — Vehicles Factory (Engineering) Seed Data (Supabase Postgres)
-- Jalankan SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING). RPC production_shift & smooth-service TIDAK diubah.
-- Referensi documentation.html (maks 2 bahan/RPC; rasio > 2 dikecilkan 1/10):
--   Citrozën C4: vehicles_parts 0.6 (6.0/10), steel 0.5 (5.0/10)
--                | ref: Fabrics 2.0, Glass Panel 3.0, Elec 25.0, Water 5.0 (30 jam, lic 15)
--   Private Jet: vehicles_parts 2.0 (20.0/10), steel 1.5 (15.0/10)
--                | ref: Fabrics 8.0, Glass Panel 10.0, Elec 40.0, Water 9.0 (60 jam, lic 8)
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_vehicles_citrozen_c4', 'vehicles_citrozen_c4', 'vehicles_parts', 0.6, 'steel', 0.5, 'citrozen_c4', 1, NULL, NULL),
  ('rec_vehicles_private_jet', 'vehicles_private_jet', 'vehicles_parts', 2.0, 'steel', 1.5, 'private_jet', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_vf_test', 'Nusantara Vehicles Factory Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_vf_citrozen_c4', 'comp_vf_test', 'citrozen_c4', 500, 500, true),
  ('lic_comp_vf_private_jet', 'comp_vf_test', 'private_jet', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_vf_test', 'vehicles_parts', 100),
  ('comp_vf_test', 'steel',          100),
  ('comp_vf_test', 'fabrics',        100),
  ('comp_vf_test', 'glass_panel',    100),
  ('comp_vf_test', 'citrozen_c4',    0),
  ('comp_vf_test', 'private_jet',    0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_vf_cap_citrozen_c4_1', 'comp_vf_test', 'reg_id_capital', 'citrozen_c4', 1.5, 10, 4, true),
  ('comp_vf_bdg_citrozen_c4_1', 'comp_vf_test', 'reg_id_bandung', 'citrozen_c4', 1.5, 10, 4, true),
  ('comp_vf_cap_private_jet_1', 'comp_vf_test', 'reg_id_capital', 'private_jet', 1.5, 10, 4, true),
  ('comp_vf_bdg_private_jet_1', 'comp_vf_test', 'reg_id_bandung', 'private_jet', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
