-- ============================================================================
-- Glory Verse — Knowledge Academy (Writing and Aesthetics) Seed Data (Supabase Postgres)
-- Jalankan SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING). RPC production_shift & smooth-service TIDAK diubah.
-- Referensi documentation.html (maks 2 bahan/RPC; semua rasio <= 2):
--   Learning Book (utama): Cotton Paper 0.5, Paper 1.2 -> 1 Books (Storage 80)
--     | ref: Ink 0.5, Electricity 1.0, Water 0.3 (4.0 jam kerja, lisensi docs 100 uses)
--   Efficiency Book (ref): Cotton Paper 1.0, Paper 2.0, Ink 1.0 (Elec 1.0, Water 0.3, 2.0h, lic 10)
--   Work Ethics Course (ref): Cotton Paper 10.0, Paper 15.0, Ink 30.0 (Elec 2.0, Water 0.6, 40.0h, lic 10)
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_knowledge_academy', 'knowledge_academy', 'cotton_paper', 0.5, 'paper', 1.2, 'books', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_ka_test', 'Nusantara Knowledge Academy Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_ka_books', 'comp_ka_test', 'books', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_ka_test', 'cotton_paper', 100),
  ('comp_ka_test', 'paper',        100),
  ('comp_ka_test', 'ink',          100),
  ('comp_ka_test', 'books',        0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_ka_cap_books_1', 'comp_ka_test', 'reg_id_capital', 'books', 1.5, 10, 4, true),
  ('comp_ka_bdg_books_1', 'comp_ka_test', 'reg_id_bandung', 'books', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
