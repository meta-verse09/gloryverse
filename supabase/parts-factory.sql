-- ============================================================================
-- Glory Verse — Parts Factory (Engineering) Seed Data (Supabase Postgres)
-- Jalankan SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING). RPC production_shift & smooth-service TIDAK diubah.
-- Referensi documentation.html (maks 2 bahan/RPC; semua rasio <= 2 sehingga tetap):
--   Vehicles Parts: plastic 1.5, steel 1.5 | ref: Elec 4.0, Water 1.0 (1.5 jam, lic 300)
--   Military Parts: plastic 1.5, steel 1.5 | ref: Elec 4.0, Water 1.0 (1.5 jam, lic 300)
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_parts_vehicles_parts', 'parts_vehicles_parts', 'plastic', 1.5, 'steel', 1.5, 'vehicles_parts', 1, NULL, NULL),
  ('rec_parts_military_parts', 'parts_military_parts', 'plastic', 1.5, 'steel', 1.5, 'military_parts', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_prt_test', 'Nusantara Parts Factory Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_prt_vehicles_parts', 'comp_prt_test', 'vehicles_parts', 500, 500, true),
  ('lic_comp_prt_military_parts', 'comp_prt_test', 'military_parts', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_prt_test', 'plastic',        100),
  ('comp_prt_test', 'steel',          100),
  ('comp_prt_test', 'vehicles_parts', 0),
  ('comp_prt_test', 'military_parts', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_prt_cap_vehicles_parts_1', 'comp_prt_test', 'reg_id_capital', 'vehicles_parts', 1.5, 10, 4, true),
  ('comp_prt_bdg_vehicles_parts_1', 'comp_prt_test', 'reg_id_bandung', 'vehicles_parts', 1.5, 10, 4, true),
  ('comp_prt_cap_military_parts_1', 'comp_prt_test', 'reg_id_capital', 'military_parts', 1.5, 10, 4, true),
  ('comp_prt_bdg_military_parts_1', 'comp_prt_test', 'reg_id_bandung', 'military_parts', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
