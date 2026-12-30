-- Glory Verse — War Safe untuk Region Non-Ibu Kota (UTC)
-- Idempotent & aman dijalankan ulang.
-- TIDAK mengubah tabel/fungsi Region Master & Pasar Region yang sudah jalan
-- (assign_region_master, list_region_for_sale, cancel_region_listing, buy_region_listing).

CREATE TABLE IF NOT EXISTS public.region_war_safe (
  region_id        text PRIMARY KEY REFERENCES public.region_masters(region_id) ON DELETE CASCADE,
  reign_version    integer NOT NULL DEFAULT 1 CHECK (reign_version >= 1),
  used_in_reign    boolean NOT NULL DEFAULT false,
  duration_days    integer CHECK (duration_days IS NULL OR (duration_days >= 1 AND duration_days <= 15)),
  activated_at     timestamptz,
  active_until     timestamptz,
  activated_by_uid text CHECK (activated_by_uid IS NULL OR activated_by_uid ~ '^[a-zA-Z0-9_-]{1,128}$'),
  updated_at       timestamptz NOT NULL DEFAULT now()
);

-- Seed awal untuk semua region non-ibu kota yang sudah terdaftar di region_masters
INSERT INTO public.region_war_safe (region_id, reign_version, used_in_reign)
SELECT region_id, 1, false
FROM public.region_masters
WHERE is_capital IS FALSE
ON CONFLICT (region_id) DO NOTHING;

-- RLS & hak akses: baca publik (SELECT), tulis hanya lewat service_role RPC
ALTER TABLE public.region_war_safe ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.region_war_safe FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.region_war_safe TO anon, authenticated;
GRANT ALL ON TABLE public.region_war_safe TO service_role;

DROP POLICY IF EXISTS "public_select_region_war_safe" ON public.region_war_safe;
CREATE POLICY "public_select_region_war_safe"
  ON public.region_war_safe FOR SELECT TO anon, authenticated USING (true);

-- Trigger reset jatah War Safe HANYA saat region berpindah tangan lewat PERANG (war_winner).
-- Penjualan di Pasar Region (market_purchase) TIDAK mereset: sisa War Safe tetap jalan
-- dan pembeli TIDAK mendapat jatah pasang baru. Ibu kota selalu diabaikan.
CREATE OR REPLACE FUNCTION public.handle_region_war_reign_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF NEW.is_capital IS TRUE THEN
    DELETE FROM public.region_war_safe WHERE region_id = NEW.region_id;
    RETURN NEW;
  END IF;

  -- Pastikan baris tersedia untuk region non-ibu kota baru
  INSERT INTO public.region_war_safe (region_id, reign_version, used_in_reign, updated_at)
  VALUES (NEW.region_id, 1, false, now())
  ON CONFLICT (region_id) DO NOTHING;

  IF TG_OP = 'UPDATE'
     AND NEW.master_source = 'war_winner'
     AND (
       OLD.master_assigned_at IS DISTINCT FROM NEW.master_assigned_at
       OR OLD.master_firebase_uid IS DISTINCT FROM NEW.master_firebase_uid
       OR OLD.master_source IS DISTINCT FROM NEW.master_source
     )
  THEN
    UPDATE public.region_war_safe
    SET reign_version    = reign_version + 1,
        used_in_reign    = false,
        duration_days    = NULL,
        activated_at     = NULL,
        active_until     = NULL,
        activated_by_uid = NULL,
        updated_at       = now()
    WHERE region_id = NEW.region_id;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_region_masters_war_safe_reign ON public.region_masters;
CREATE TRIGGER trg_region_masters_war_safe_reign
  AFTER INSERT OR UPDATE ON public.region_masters
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_region_war_reign_change();

-- RPC pasang War Safe (1-15 hari UTC, sekali per masa penguasaan perang, hanya Region Master).
-- Tidak bisa diperpanjang maupun dipasang ulang walau sudah kedaluwarsa atau dijual.
CREATE OR REPLACE FUNCTION public.activate_region_war_safe(
  p_firebase_uid  text,
  p_region_id     text,
  p_duration_days integer
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_now       timestamptz := now();
  v_region_id text;
  v_reg       public.region_masters%ROWTYPE;
  v_ws        public.region_war_safe%ROWTYPE;
  v_until     timestamptz;
BEGIN
  v_region_id := lower(btrim(COALESCE(p_region_id, '')));

  IF p_firebase_uid IS NULL OR p_firebase_uid !~ '^[a-zA-Z0-9_-]{1,128}$' THEN
    RAISE EXCEPTION 'UID pemain tidak valid.';
  END IF;
  IF v_region_id = '' THEN
    RAISE EXCEPTION 'ID region tidak valid.';
  END IF;
  IF p_duration_days IS NULL OR p_duration_days < 1 OR p_duration_days > 15 THEN
    RAISE EXCEPTION 'Durasi War Safe harus antara 1 sampai 15 hari.';
  END IF;

  SELECT * INTO v_reg
  FROM public.region_masters
  WHERE region_id = v_region_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Region tidak ditemukan.';
  END IF;
  IF v_reg.is_capital IS TRUE THEN
    RAISE EXCEPTION 'Ibu kota tidak menggunakan fitur War Safe.';
  END IF;
  IF v_reg.master_firebase_uid IS NULL OR v_reg.master_firebase_uid <> p_firebase_uid THEN
    RAISE EXCEPTION 'Hanya Region Master region ini yang dapat memasang War Safe.';
  END IF;

  INSERT INTO public.region_war_safe (region_id, reign_version, used_in_reign, updated_at)
  VALUES (v_reg.region_id, 1, false, v_now)
  ON CONFLICT (region_id) DO NOTHING;

  SELECT * INTO v_ws
  FROM public.region_war_safe
  WHERE region_id = v_reg.region_id
  FOR UPDATE;

  IF v_ws.used_in_reign IS TRUE THEN
    RAISE EXCEPTION 'War Safe sudah pernah dipasang pada masa penguasaan ini. Tidak dapat diperpanjang atau dipasang ulang sampai region berpindah tangan lewat perang.';
  END IF;

  v_until := v_now + make_interval(days => p_duration_days);

  UPDATE public.region_war_safe
  SET used_in_reign    = true,
      duration_days    = p_duration_days,
      activated_at     = v_now,
      active_until     = v_until,
      activated_by_uid = p_firebase_uid,
      updated_at       = v_now
  WHERE region_id = v_reg.region_id
  RETURNING * INTO v_ws;

  RETURN jsonb_build_object(
    'ok', true,
    'region_id', v_reg.region_id,
    'region_name', v_reg.region_name,
    'reign_version', v_ws.reign_version,
    'used_in_reign', v_ws.used_in_reign,
    'duration_days', v_ws.duration_days,
    'activated_at', to_char(v_ws.activated_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'active_until', to_char(v_ws.active_until AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'is_active', true
  );
END;
$$;

-- Fungsi bantu untuk sistem perang nanti: cek apakah region boleh diserang (UTC server).
CREATE OR REPLACE FUNCTION public.is_region_attackable(p_region_id text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT COALESCE((
    SELECT (rm.is_capital IS FALSE)
       AND NOT EXISTS (
         SELECT 1
         FROM public.region_war_safe ws
         WHERE ws.region_id = rm.region_id
           AND ws.active_until IS NOT NULL
           AND ws.active_until > now()
       )
    FROM public.region_masters rm
    WHERE rm.region_id = lower(btrim(COALESCE(p_region_id, '')))
  ), false);
$$;

REVOKE EXECUTE ON FUNCTION public.activate_region_war_safe(text, text, integer) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.activate_region_war_safe(text, text, integer) TO service_role;

REVOKE EXECUTE ON FUNCTION public.is_region_attackable(text) FROM PUBLIC;
GRANT  EXECUTE ON FUNCTION public.is_region_attackable(text) TO anon, authenticated, service_role;
