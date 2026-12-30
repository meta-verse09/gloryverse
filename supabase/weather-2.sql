-- Glory Verse — Weather Bagian 2/2: Penggantian Fungsi work_shift (Idempotent)
-- Jalankan setelah supabase/weather-1.sql.
-- Catatan: fungsi Gathering/Extraction adalah public.work_shift (bukan production_shift).
CREATE OR REPLACE FUNCTION public.work_shift(
  p_firebase_uid  text,
  p_workplace_id  text,
  p_resource_type text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_now            timestamptz;
  v_utc_date       date;
  v_due_refill     timestamptz;
  v_next_refill    timestamptz;
  v_refill_applied boolean := false;
  v_is_gathering   boolean := false;
  v_weather        public.region_weather%ROWTYPE;
  v_weather_code   text    := NULL;
  v_weather_label  text    := NULL;
  v_weather_mult   numeric := 100::numeric;
  v_forecast_code  text    := NULL;
  v_forecast_label text    := NULL;
  v_shift_count    integer;
  v_slot           smallint;
  v_shift_id       text;
  v_req_resource   text;
  v_wp             public.workplaces%ROWTYPE;
  v_comp           public.companies%ROWTYPE;
  v_rr             public.region_resources%ROWTYPE;
  v_lic            public.production_licenses%ROWTYPE;
  v_inv            public.company_inventory%ROWTYPE;
  v_player         public.player_economy%ROWTYPE;
  v_prod_raw       numeric;
  v_prod_pct       numeric;
  v_normal_output  numeric;
  v_formula_output numeric;
  v_actual_output  numeric;
  v_wage_paid      numeric;
  v_stock_after    numeric;
  v_quota_after    numeric;
  v_comp_bal_after numeric;
  v_inv_after      numeric;
  v_energy_after   numeric;
  v_gold_after     numeric;
  v_eco_after      numeric;
  v_skill_after    numeric;
BEGIN
  IF p_firebase_uid IS NULL OR btrim(p_firebase_uid) = '' OR p_firebase_uid !~ '^[a-zA-Z0-9_-]{1,128}$' THEN
    RAISE EXCEPTION 'UID pemain tidak valid.';
  END IF;
  IF p_workplace_id IS NULL OR btrim(p_workplace_id) = '' THEN
    RAISE EXCEPTION 'ID workplace tidak valid.';
  END IF;
  IF p_resource_type IS NOT NULL AND btrim(p_resource_type) <> '' THEN
    v_req_resource := lower(btrim(p_resource_type));
    IF v_req_resource !~ '^[a-z0-9_]{1,40}$' THEN
      RAISE EXCEPTION 'Parameter resource_type tidak valid.';
    END IF;
  END IF;

  v_now         := now();
  v_utc_date    := (v_now AT TIME ZONE 'UTC')::date;
  v_due_refill  := public.get_latest_resource_refill_slot(v_now);
  v_next_refill := public.get_next_resource_refill_slot(v_now);

  SELECT * INTO v_wp FROM public.workplaces WHERE id = p_workplace_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Workplace % tidak ditemukan.', p_workplace_id; END IF;
  IF v_wp.active IS NOT TRUE THEN RAISE EXCEPTION 'Workplace sedang tidak aktif.'; END IF;
  IF v_req_resource IS NOT NULL AND lower(v_wp.resource_type) <> v_req_resource THEN
    RAISE EXCEPTION 'Resource workplace (%) tidak cocok dengan permintaan (%).', v_wp.resource_type, v_req_resource;
  END IF;

  SELECT * INTO v_player FROM public.player_economy WHERE firebase_uid = p_firebase_uid FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Data ekonomi pemain belum diinisialisasi.'; END IF;

  SELECT * INTO v_comp FROM public.companies WHERE id = v_wp.company_id FOR UPDATE;
  IF NOT FOUND OR v_comp.active IS NOT TRUE THEN
    RAISE EXCEPTION 'Perusahaan sedang tidak aktif atau tidak ditemukan.';
  END IF;

  SELECT * INTO v_rr FROM public.region_resources
  WHERE region_id = v_wp.region_id AND resource_type = v_wp.resource_type FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Stok resource region (%) untuk % tidak ditemukan.', v_wp.region_id, v_wp.resource_type;
  END IF;

  -- Lazy refill berkala (idempotent, reset ke max_stock 1x per jadwal UTC)
  IF lower(v_rr.resource_type) IN (
       'cereal','coffee','cotton','herbs','vegetables','grapes','wood',
       'coal','iron','oil','sand','stone','uranium'
     )
     AND (v_rr.last_refill_at IS NULL OR v_rr.last_refill_at < v_due_refill)
  THEN
    UPDATE public.region_resources
    SET stock_remaining = v_rr.max_stock, last_refill_at = v_due_refill, updated_at = v_now
    WHERE region_id = v_rr.region_id AND resource_type = v_rr.resource_type
    RETURNING * INTO v_rr;
    v_refill_applied := true;
  END IF;

  -- Cuaca harian (HANYA untuk 7 resource Gathering; Extraction tetap 100%)
  v_is_gathering := lower(v_rr.resource_type) IN (
    'cereal','coffee','cotton','herbs','vegetables','grapes','wood'
  );
  IF v_is_gathering THEN
    v_weather        := public.ensure_region_weather(v_wp.region_id, v_utc_date);
    v_weather_code   := v_weather.weather_code;
    v_weather_label  := public.weather_label_by_code(v_weather.weather_code);
    v_weather_mult   := v_weather.multiplier_pct;
    v_forecast_code  := v_weather.forecast_code;
    v_forecast_label := public.weather_label_by_code(v_weather.forecast_code);
  END IF;

  SELECT * INTO v_lic FROM public.production_licenses
  WHERE company_id = v_wp.company_id AND resource_type = v_wp.resource_type AND active = true
  ORDER BY quota_remaining DESC, id ASC LIMIT 1 FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Licence produksi aktif (%) untuk perusahaan tidak ditemukan.', v_wp.resource_type;
  END IF;

  INSERT INTO public.company_inventory (company_id, resource_type, amount)
  VALUES (v_wp.company_id, v_wp.resource_type, 0)
  ON CONFLICT (company_id, resource_type) DO NOTHING;
  SELECT * INTO v_inv FROM public.company_inventory
  WHERE company_id = v_wp.company_id AND resource_type = v_wp.resource_type FOR UPDATE;

  SELECT COUNT(*)::integer INTO v_shift_count FROM public.work_shifts
  WHERE firebase_uid = p_firebase_uid AND utc_date = v_utc_date;
  IF v_shift_count >= 2 THEN
    RAISE EXCEPTION 'Batas shift hari ini sudah tercapai (maksimal 2 shift per hari UTC).';
  END IF;
  v_slot := (v_shift_count + 1)::smallint;
  v_shift_id := 'shift_' || p_firebase_uid || '_' || to_char(v_utc_date, 'YYYY-MM-DD') || '_' || v_slot::text;
  IF EXISTS (SELECT 1 FROM public.work_shifts WHERE id = v_shift_id) THEN
    RAISE EXCEPTION 'Shift ini sudah diproses (%).', v_shift_id;
  END IF;

  IF v_player.energy < 40 THEN
    RAISE EXCEPTION 'Energy Anda di bawah 40%% (% tersedia). Pulihkan Energy terlebih dahulu.', ROUND(v_player.energy, 2);
  END IF;
  IF v_rr.stock_remaining <= 0 THEN
    RAISE EXCEPTION 'Stok resource region (%) habis (0).', v_wp.resource_type;
  END IF;
  IF v_lic.quota_remaining <= 0 THEN
    RAISE EXCEPTION 'Kuota licence produksi (%) company habis (0).', v_wp.resource_type;
  END IF;

  v_prod_raw       := (v_player.energy * 0.45) + (v_player.economic_score * 0.30) + (v_player.gathering_skill * 0.25) + v_player.country_bonus + v_player.org_bonus;
  v_prod_pct       := ROUND(GREATEST(0::numeric, v_prod_raw), 2);
  v_normal_output  := ROUND(GREATEST(0::numeric, v_wp.base_output * (v_prod_pct / 100::numeric) * (v_rr.stock_remaining / 100::numeric)), 2);
  v_formula_output := ROUND(GREATEST(0::numeric, v_normal_output * (v_weather_mult / 100::numeric)), 2);
  v_actual_output  := ROUND(GREATEST(0::numeric, LEAST(v_formula_output, v_rr.stock_remaining, v_lic.quota_remaining)), 2);
  v_wage_paid      := ROUND(GREATEST(0::numeric, v_wp.wage_per_hour * v_wp.shift_hours * (v_prod_pct / 100::numeric)), 2);
  IF v_formula_output > 0 AND v_actual_output < v_formula_output THEN
    v_wage_paid := ROUND(GREATEST(0::numeric, v_wage_paid * (v_actual_output / v_formula_output)), 2);
  END IF;
  IF v_comp.balance_gold < v_wage_paid THEN
    RAISE EXCEPTION 'Saldo company tidak cukup untuk membayar upah (% Gold dibutuhkan, saldo % Gold).', ROUND(v_wage_paid, 2), ROUND(v_comp.balance_gold, 2);
  END IF;

  v_stock_after    := ROUND(GREATEST(0::numeric, v_rr.stock_remaining - v_actual_output), 2);
  v_quota_after    := ROUND(GREATEST(0::numeric, v_lic.quota_remaining - v_actual_output), 2);
  v_comp_bal_after := ROUND(GREATEST(0::numeric, v_comp.balance_gold - v_wage_paid), 2);
  v_inv_after      := ROUND(v_inv.amount + v_actual_output, 2);
  v_energy_after   := ROUND(GREATEST(0::numeric, v_player.energy - 20), 2);
  v_gold_after     := ROUND(v_player.gold + v_wage_paid, 2);
  v_eco_after      := v_player.economic_score + 1;
  v_skill_after    := LEAST(100::numeric, v_player.gathering_skill + 1);

  UPDATE public.region_resources SET stock_remaining = v_stock_after, updated_at = v_now
  WHERE region_id = v_wp.region_id AND resource_type = v_wp.resource_type;
  UPDATE public.production_licenses SET quota_remaining = v_quota_after, updated_at = v_now WHERE id = v_lic.id;
  UPDATE public.companies SET balance_gold = v_comp_bal_after, updated_at = v_now WHERE id = v_comp.id;
  UPDATE public.company_inventory SET amount = v_inv_after, updated_at = v_now
  WHERE company_id = v_wp.company_id AND resource_type = v_wp.resource_type;
  UPDATE public.player_economy
  SET energy = v_energy_after, gold = v_gold_after, economic_score = v_eco_after, gathering_skill = v_skill_after, updated_at = v_now
  WHERE firebase_uid = p_firebase_uid;

  INSERT INTO public.work_shifts (
    id, firebase_uid, workplace_id, utc_date, slot,
    prod_pct, formula_output, actual_output, wage_paid_gold,
    stock_before, stock_after, quota_before, quota_after,
    inventory_after, company_balance_after,
    energy_before, energy_after, gold_before, gold_after
  ) VALUES (
    v_shift_id, p_firebase_uid, v_wp.id, v_utc_date, v_slot,
    v_prod_pct, v_formula_output, v_actual_output, v_wage_paid,
    v_rr.stock_remaining, v_stock_after, v_lic.quota_remaining, v_quota_after,
    v_inv_after, v_comp_bal_after,
    v_player.energy, v_energy_after, v_player.gold, v_gold_after
  );

  RETURN jsonb_build_object(
    'shift_id', v_shift_id, 'workplace_id', v_wp.id, 'region_id', v_wp.region_id,
    'resource_type', v_wp.resource_type, 'utc_date', to_char(v_utc_date, 'YYYY-MM-DD'),
    'slot', v_slot, 'prod', v_prod_pct, 'normal_output', v_normal_output,
    'formula_output', v_formula_output, 'hasil', v_actual_output, 'upah', v_wage_paid,
    'stok_sebelum', v_rr.stock_remaining, 'stok_sesudah', v_stock_after,
    'kuota_sebelum', v_lic.quota_remaining, 'kuota_sesudah', v_quota_after,
    'saldo_company_sesudah', v_comp_bal_after, 'inventaris_sesudah', v_inv_after,
    'gold_sesudah', v_gold_after, 'energy_sesudah', v_energy_after,
    'economic_score_sesudah', v_eco_after, 'gathering_skill_sesudah', v_skill_after,
    'pohon_tumbang', FLOOR(v_actual_output), 'refill_applied', v_refill_applied,
    'last_refill_at', to_char(v_rr.last_refill_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'next_refill_at', to_char(v_next_refill AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'weather_applied', v_is_gathering, 'weather_code', v_weather_code,
    'weather_label', v_weather_label, 'weather_multiplier_pct', v_weather_mult,
    'forecast_code', v_forecast_code, 'forecast_label', v_forecast_label
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.work_shift(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.work_shift(text, text, text) TO service_role;
