-- ============================================================================
-- Glory Verse — Refinery (Engineering) Seed Data (Supabase Postgres)
-- Jalankan SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING). RPC production_shift & smooth-service TIDAK diubah.
-- Referensi documentation.html (maks 2 bahan/RPC; rasio > 2 dikecilkan 1/10):
--   Chemical Compounds: oil 0.3 (3.0/10) | ref: Elec 1.0, Water 1.0 (1.0 jam, lic 300)
--   Polyester:          oil 0.3 (3.0/10) | ref: Elec 1.0, Water 1.0 (1.0 jam, lic 180)
--   Processed Fuel:     oil 0.4 (tetap)  | ref: Elec 0.21, Water 0.07 (0.3 jam, lic 1500)
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_refinery_chemical_compounds', 'refinery_chemical_compounds', 'oil', 0.3, NULL, NULL, 'chemical_compounds', 1, NULL, NULL),
  ('rec_refinery_polyester',          'refinery_polyester',          'oil', 0.3, NULL, NULL, 'polyester',          1, NULL, NULL),
  ('rec_refinery_processed_fuel',     'refinery_processed_fuel',     'oil', 0.4, NULL, NULL, 'processed_fuel',     1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_ref_test', 'Nusantara Refinery Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_ref_chemical_compounds', 'comp_ref_test', 'chemical_compounds', 500, 500, true),
  ('lic_comp_ref_polyester',          'comp_ref_test', 'polyester',          500, 500, true),
  ('lic_comp_ref_processed_fuel',     'comp_ref_test', 'processed_fuel',     500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_ref_test', 'oil',                100),
  ('comp_ref_test', 'chemical_compounds', 0),
  ('comp_ref_test', 'polyester',          0),
  ('comp_ref_test', 'processed_fuel',     0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_ref_cap_chemical_compounds_1', 'comp_ref_test', 'reg_id_capital', 'chemical_compounds', 1.5, 10, 4, true),
  ('comp_ref_bdg_chemical_compounds_1', 'comp_ref_test', 'reg_id_bandung', 'chemical_compounds', 1.5, 10, 4, true),
  ('comp_ref_cap_polyester_1',          'comp_ref_test', 'reg_id_capital', 'polyester',          1.5, 10, 4, true),
  ('comp_ref_bdg_polyester_1',          'comp_ref_test', 'reg_id_bandung', 'polyester',          1.5, 10, 4, true),
  ('comp_ref_cap_processed_fuel_1',     'comp_ref_test', 'reg_id_capital', 'processed_fuel',     1.5, 10, 4, true),
  ('comp_ref_bdg_processed_fuel_1',     'comp_ref_test', 'reg_id_bandung', 'processed_fuel',     1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
