-- Glory Verse — Weather Bagian 1/2: Tabel & Fungsi Cuaca/Prakiraan (Idempotent)
-- Jalankan setelah supabase/resource-refill.sql.
CREATE TABLE IF NOT EXISTS public.region_weather (
  region_id      text NOT NULL CHECK (region_id ~ '^[a-z0-9_-]{1,64}$'),
  utc_date       date NOT NULL,
  weather_code   text NOT NULL CHECK (weather_code IN ('cerah','berawan','hujan','hujan_lebat','kemarau')),
  multiplier_pct numeric NOT NULL CHECK (multiplier_pct IN (110,100,85,70,60)),
  forecast_code  text NOT NULL CHECK (forecast_code IN ('cerah','berawan','hujan','hujan_lebat','kemarau')),
  created_at     timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (region_id, utc_date)
);
CREATE INDEX IF NOT EXISTS idx_region_weather_date ON public.region_weather (utc_date);

CREATE OR REPLACE FUNCTION public.weather_code_by_index(p_idx integer)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = public, pg_temp AS $$
  SELECT CASE GREATEST(0, LEAST(4, p_idx))
    WHEN 0 THEN 'cerah'
    WHEN 1 THEN 'berawan'
    WHEN 2 THEN 'hujan'
    WHEN 3 THEN 'hujan_lebat'
    ELSE 'kemarau'
  END;
$$;

CREATE OR REPLACE FUNCTION public.weather_label_by_code(p_code text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = public, pg_temp AS $$
  SELECT CASE lower(COALESCE(p_code, ''))
    WHEN 'cerah'       THEN 'Cerah'
    WHEN 'berawan'     THEN 'Berawan'
    WHEN 'hujan'       THEN 'Hujan'
    WHEN 'hujan_lebat' THEN 'Hujan Lebat'
    WHEN 'kemarau'     THEN 'Kemarau'
    ELSE 'Berawan'
  END;
$$;

CREATE OR REPLACE FUNCTION public.weather_multiplier_by_code(p_code text)
RETURNS numeric LANGUAGE sql IMMUTABLE SET search_path = public, pg_temp AS $$
  SELECT CASE lower(COALESCE(p_code, ''))
    WHEN 'cerah'       THEN 110::numeric
    WHEN 'berawan'     THEN 100::numeric
    WHEN 'hujan'       THEN  85::numeric
    WHEN 'hujan_lebat' THEN  70::numeric
    WHEN 'kemarau'     THEN  60::numeric
    ELSE 100::numeric
  END;
$$;

CREATE OR REPLACE FUNCTION public.compute_region_weather_index(p_region_id text, p_utc_date date)
RETURNS integer LANGUAGE plpgsql IMMUTABLE SET search_path = public, pg_temp AS $$
DECLARE
  v_num bigint;
  v_b   integer;
BEGIN
  v_num := ('x' || substr(md5('gv_weather_v1|' || lower(btrim(p_region_id)) || '|' || to_char(p_utc_date, 'YYYY-MM-DD')), 1, 8))::bit(32)::bigint;
  IF v_num < 0 THEN v_num := -v_num; END IF;
  v_b := (v_num % 100)::integer;
  IF v_b < 25 THEN RETURN 0;
  ELSIF v_b < 50 THEN RETURN 1;
  ELSIF v_b < 72 THEN RETURN 2;
  ELSIF v_b < 88 THEN RETURN 3;
  ELSE RETURN 4;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.compute_region_forecast_code(p_region_id text, p_utc_date date, p_actual_idx integer)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = public, pg_temp AS $$
DECLARE
  v_num      bigint;
  v_b        integer;
  v_fore_idx integer;
BEGIN
  v_num := ('x' || substr(md5('gv_forecast_v1|' || lower(btrim(p_region_id)) || '|' || to_char(p_utc_date, 'YYYY-MM-DD')), 1, 8))::bit(32)::bigint;
  IF v_num < 0 THEN v_num := -v_num; END IF;
  v_b := (v_num % 100)::integer;
  IF v_b < 70 THEN
    v_fore_idx := p_actual_idx;
  ELSIF v_b < 85 THEN
    v_fore_idx := CASE WHEN p_actual_idx <= 0 THEN 1 ELSE p_actual_idx - 1 END;
  ELSE
    v_fore_idx := CASE WHEN p_actual_idx >= 4 THEN 3 ELSE p_actual_idx + 1 END;
  END IF;
  RETURN public.weather_code_by_index(v_fore_idx);
END;
$$;

CREATE OR REPLACE FUNCTION public.ensure_region_weather(p_region_id text, p_utc_date date)
RETURNS public.region_weather LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_region   text;
  v_idx      integer;
  v_code     text;
  v_mult     numeric;
  v_forecast text;
  v_row      public.region_weather%ROWTYPE;
BEGIN
  v_region := lower(btrim(COALESCE(p_region_id, '')));
  IF v_region !~ '^[a-z0-9_-]{1,64}$' THEN RAISE EXCEPTION 'Parameter region_id tidak valid.'; END IF;
  IF p_utc_date IS NULL THEN RAISE EXCEPTION 'Parameter utc_date tidak valid.'; END IF;
  SELECT * INTO v_row FROM public.region_weather WHERE region_id = v_region AND utc_date = p_utc_date;
  IF FOUND THEN RETURN v_row; END IF;
  v_idx      := public.compute_region_weather_index(v_region, p_utc_date);
  v_code     := public.weather_code_by_index(v_idx);
  v_mult     := public.weather_multiplier_by_code(v_code);
  v_forecast := public.compute_region_forecast_code(v_region, p_utc_date, v_idx);
  INSERT INTO public.region_weather (region_id, utc_date, weather_code, multiplier_pct, forecast_code)
  VALUES (v_region, p_utc_date, v_code, v_mult, v_forecast)
  ON CONFLICT (region_id, utc_date) DO NOTHING;
  SELECT * INTO v_row FROM public.region_weather WHERE region_id = v_region AND utc_date = p_utc_date;
  RETURN v_row;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_region_weather(p_region_id text DEFAULT 'reg_id_capital')
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_region   text;
  v_today    date;
  v_tomorrow date;
  v_row_tdy  public.region_weather%ROWTYPE;
  v_row_tmr  public.region_weather%ROWTYPE;
BEGIN
  v_region := lower(btrim(COALESCE(p_region_id, 'reg_id_capital')));
  IF v_region = '' THEN v_region := 'reg_id_capital'; END IF;
  IF v_region !~ '^[a-z0-9_-]{1,64}$' THEN RAISE EXCEPTION 'Parameter region_id tidak valid.'; END IF;
  v_today    := (now() AT TIME ZONE 'UTC')::date;
  v_tomorrow := v_today + 1;
  v_row_tdy  := public.ensure_region_weather(v_region, v_today);
  v_row_tmr  := public.ensure_region_weather(v_region, v_tomorrow);
  RETURN jsonb_build_object(
    'ok', true,
    'region_id', v_region,
    'utc_date', to_char(v_today, 'YYYY-MM-DD'),
    'today', jsonb_build_object(
      'utc_date', to_char(v_row_tdy.utc_date, 'YYYY-MM-DD'),
      'weather_code', v_row_tdy.weather_code,
      'label', public.weather_label_by_code(v_row_tdy.weather_code),
      'multiplier_pct', v_row_tdy.multiplier_pct,
      'multiplier', ROUND(v_row_tdy.multiplier_pct / 100::numeric, 2),
      'forecast_code', v_row_tdy.forecast_code,
      'forecast_label', public.weather_label_by_code(v_row_tdy.forecast_code)
    ),
    'tomorrow', jsonb_build_object(
      'utc_date', to_char(v_row_tmr.utc_date, 'YYYY-MM-DD'),
      'forecast_code', v_row_tmr.forecast_code,
      'forecast_label', public.weather_label_by_code(v_row_tmr.forecast_code)
    )
  );
END;
$$;

ALTER TABLE public.region_weather ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.region_weather FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.region_weather TO anon, authenticated;
GRANT ALL    ON TABLE public.region_weather TO service_role;
DROP POLICY IF EXISTS "public_select_region_weather" ON public.region_weather;
CREATE POLICY "public_select_region_weather"
  ON public.region_weather FOR SELECT TO anon, authenticated USING (true);
REVOKE EXECUTE ON FUNCTION public.ensure_region_weather(text, date) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.ensure_region_weather(text, date) TO service_role;
REVOKE EXECUTE ON FUNCTION public.get_region_weather(text) FROM PUBLIC;
GRANT  EXECUTE ON FUNCTION public.get_region_weather(text) TO anon, authenticated, service_role;
