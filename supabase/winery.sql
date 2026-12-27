-- ============================================================================
-- Glory Verse — Winery (Guest Service) Seed Data (Supabase Postgres)
-- Jalankan file ini SEKALI di Supabase Dashboard -> SQL Editor (project gloryverse-id).
-- Idempotent (ON CONFLICT DO NOTHING): aman dijalankan ulang, tidak mereset stok,
-- kuota, saldo, inventaris, maupun data sub-bidang lain.
-- Referensi documentation.html:
--   Winery (Guest Servicing): Uses Grapes (Storage 450) from Vineyard.
--   Produces 3 types of Wine (Cheap, Good, Great) used to restore energy.
--   - Pressed Wine (Storage 300) (Grapes 0.5) (Elec 0.1, Water 0.2) (0.5j, lic 2000)
--     -> rasio <= 2 tetap grapes 0.5; Electricity & Water hanya referensi.
-- RPC public.production_shift & Edge Function smooth-service TIDAK diubah.
-- ============================================================================

INSERT INTO public.production_recipes (
  id, workplace_type, input_resource, input_ratio, input2_resource, input2_ratio,
  output_resource, output_ratio, output2_resource, output2_ratio
) VALUES
  ('rec_winery_pressed_wine', 'winery', 'grapes', 0.5, NULL, NULL, 'pressed_wine', 1, NULL, NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.companies (id, name, balance_gold, active)
VALUES
  ('comp_wn_test', 'Nusantara Winery Co.', 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.production_licenses (id, company_id, resource_type, quota_total, quota_remaining, active)
VALUES
  ('lic_comp_wn_test_pressed_wine', 'comp_wn_test', 'pressed_wine', 500, 500, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.company_inventory (company_id, resource_type, amount)
VALUES
  ('comp_wn_test', 'grapes',       100),
  ('comp_wn_test', 'pressed_wine', 0)
ON CONFLICT (company_id, resource_type) DO NOTHING;

INSERT INTO public.workplaces (id, company_id, region_id, resource_type, wage_per_hour, base_output, shift_hours, active)
VALUES
  ('comp_wn_test_reg_id_capital_pressed_wine_1', 'comp_wn_test', 'reg_id_capital', 'pressed_wine', 1.5, 10, 4, true),
  ('comp_wn_test_reg_id_bandung_pressed_wine_1', 'comp_wn_test', 'reg_id_bandung', 'pressed_wine', 1.5, 10, 4, true)
ON CONFLICT (id) DO NOTHING;
