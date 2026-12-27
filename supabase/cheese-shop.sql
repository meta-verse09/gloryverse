-- ============================================================================
-- Glory Verse — Cheese Shop (Guest Service) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- Referensi documentation.html:
--   Cheese Shop (Guest Servicing): Uses Raw Milk (Storage 100) from Cow Farm.
--   - Bitto Cheese (Storage 8) (Raw Milk 30.0) (Elec 4.0, Water 8.0) (10.0j, lic 40)
--     -> rasio > 2 dikecilkan 1/10 menjadi raw_milk 3.0.
--   - Cheese (Storage 200) (Raw Milk 0.2) (Elec 0.5, Water 1.0) (0.5j, lic 600)
--     -> rasio <= 2 tetap raw_milk 0.2.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah.
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_cheese_shop_bitto_cheese', 'cheese_shop_bitto_cheese', 'raw_milk', 3.0, NULL, NULL, 'bitto_cheese', 1, NULL, NULL),
  ('rec_cheese_shop_cheese',       'cheese_shop_cheese',       'raw_milk', 0.2, NULL, NULL, 'cheese',       1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_cs_test', 'Nusantara Cheese Shop Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_cs_test_bitto_cheese', 'comp_cs_test', 'bitto_cheese', 500, 500, true),
  ('lic_comp_cs_test_cheese',       'comp_cs_test', 'cheese',       500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_cs_test', 'raw_milk',     100),
  ('comp_cs_test', 'bitto_cheese', 0),
  ('comp_cs_test', 'cheese',       0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_cs_test_reg_id_capital_bitto_cheese_1', 'comp_cs_test', 'reg_id_capital', 'bitto_cheese', 1.5, 10, 4, true),
  ('comp_cs_test_reg_id_bandung_bitto_cheese_1', 'comp_cs_test', 'reg_id_bandung', 'bitto_cheese', 1.5, 10, 4, true),
  ('comp_cs_test_reg_id_capital_cheese_1',       'comp_cs_test', 'reg_id_capital', 'cheese',       1.5, 10, 4, true),
  ('comp_cs_test_reg_id_bandung_cheese_1',       'comp_cs_test', 'reg_id_bandung', 'cheese',       1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
