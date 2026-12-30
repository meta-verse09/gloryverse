-- Glory Verse — Region Master & Pasar Region (Bagian 2/3: Penetapan Master, Listing, Batalkan)
-- Jalankan setelah supabase/region-master-1.sql. Idempotent & aman dijalankan ulang.

-- 1) Hook penetapan master (untuk pemenang perang damage tertinggi di tahap berikutnya)
CREATE OR REPLACE FUNCTION public.assign_region_master(
  p_region_id           text,
  p_master_firebase_uid text,
  p_master_name         text,
  p_master_country_code text,
  p_master_country_name text,
  p_source              text DEFAULT 'war_winner'
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_reg    public.regions%ROWTYPE;
  v_code   text;
  v_source text;
  v_now    timestamptz := now();
BEGIN
  v_code   := upper(btrim(COALESCE(p_master_country_code, '')));
  v_source := lower(btrim(COALESCE(p_source, 'war_winner')));
  IF p_master_firebase_uid IS NULL OR p_master_firebase_uid !~ '^[a-zA-Z0-9_-]{1,128}$' THEN
    RAISE EXCEPTION 'UID master tidak valid.';
  END IF;
  IF v_code !~ '^[A-Z]{2,3}$' THEN
    RAISE EXCEPTION 'Kode negara master tidak valid.';
  END IF;
  IF v_source NOT IN ('war_winner', 'admin_seed') THEN
    RAISE EXCEPTION 'Sumber penetapan master tidak valid.';
  END IF;

  SELECT * INTO v_reg FROM public.regions WHERE region_id = lower(btrim(p_region_id)) FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Region tidak ditemukan.'; END IF;
  IF v_reg.is_capital IS TRUE THEN
    RAISE EXCEPTION 'Ibu kota tidak memiliki Region Master dan tidak dapat diserang atau dijual.';
  END IF;

  -- Batalkan listing lama jika master sebelumnya masih memasang region di pasar
  DELETE FROM public.region_listings WHERE region_id = v_reg.region_id;

  UPDATE public.regions
  SET master_firebase_uid = p_master_firebase_uid,
      master_name         = btrim(COALESCE(NULLIF(p_master_name, ''), 'Player')),
      master_country_code = v_code,
      master_country_name = btrim(COALESCE(NULLIF(p_master_country_name, ''), v_code)),
      country_code        = v_code,
      country_name        = btrim(COALESCE(NULLIF(p_master_country_name, ''), v_code)),
      master_assigned_at  = v_now,
      master_source       = v_source,
      updated_at          = v_now
  WHERE region_id = v_reg.region_id
  RETURNING * INTO v_reg;

  RETURN jsonb_build_object(
    'ok', true, 'region_id', v_reg.region_id, 'region_name', v_reg.region_name,
    'master_firebase_uid', v_reg.master_firebase_uid, 'master_name', v_reg.master_name,
    'country_code', v_reg.country_code, 'country_name', v_reg.country_name,
    'master_source', v_reg.master_source
  );
END;
$$;

-- 2) Master memasang region untuk dijual / mengubah harga listing yang masih aktif
CREATE OR REPLACE FUNCTION public.list_region_for_sale(
  p_firebase_uid text,
  p_region_id    text,
  p_price_gold   numeric
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_reg     public.regions%ROWTYPE;
  v_price   numeric;
  v_listing public.region_listings%ROWTYPE;
  v_now     timestamptz := now();
BEGIN
  IF p_firebase_uid IS NULL OR p_firebase_uid !~ '^[a-zA-Z0-9_-]{1,128}$' THEN
    RAISE EXCEPTION 'UID pemain tidak valid.';
  END IF;
  v_price := ROUND(COALESCE(p_price_gold, 0)::numeric, 2);
  IF v_price <= 0 OR v_price > 10000000 THEN
    RAISE EXCEPTION 'Harga listing harus lebih dari 0 Gold (maksimal 10.000.000 Gold).';
  END IF;

  SELECT * INTO v_reg FROM public.regions WHERE region_id = lower(btrim(p_region_id)) FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Region tidak ditemukan.'; END IF;
  IF v_reg.is_capital IS TRUE THEN
    RAISE EXCEPTION 'Ibu kota tidak dapat dijual di Pasar Region.';
  END IF;
  IF v_reg.master_firebase_uid IS NULL OR v_reg.master_firebase_uid <> p_firebase_uid THEN
    RAISE EXCEPTION 'Hanya Region Master yang dapat memasang atau mengubah harga region ini.';
  END IF;

  INSERT INTO public.region_listings (
    region_id, seller_firebase_uid, seller_name, seller_country_code, seller_country_name,
    price_gold, listed_at, updated_at
  ) VALUES (
    v_reg.region_id, v_reg.master_firebase_uid,
    COALESCE(NULLIF(v_reg.master_name, ''), 'Master'),
    COALESCE(v_reg.master_country_code, v_reg.country_code),
    COALESCE(v_reg.master_country_name, v_reg.country_name),
    v_price, v_now, v_now
  )
  ON CONFLICT (region_id) DO UPDATE
  SET price_gold          = EXCLUDED.price_gold,
      seller_firebase_uid = EXCLUDED.seller_firebase_uid,
      seller_name         = EXCLUDED.seller_name,
      seller_country_code = EXCLUDED.seller_country_code,
      seller_country_name = EXCLUDED.seller_country_name,
      updated_at          = v_now
  RETURNING * INTO v_listing;

  RETURN jsonb_build_object(
    'ok', true, 'region_id', v_listing.region_id,
    'region_name', v_reg.region_name, 'price_gold', v_listing.price_gold,
    'updated_at', to_char(v_listing.updated_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  );
END;
$$;

-- 3) Master membatalkan listing selama belum terjual
CREATE OR REPLACE FUNCTION public.cancel_region_listing(
  p_firebase_uid text,
  p_region_id    text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_reg     public.regions%ROWTYPE;
  v_listing public.region_listings%ROWTYPE;
BEGIN
  IF p_firebase_uid IS NULL OR p_firebase_uid !~ '^[a-zA-Z0-9_-]{1,128}$' THEN
    RAISE EXCEPTION 'UID pemain tidak valid.';
  END IF;

  SELECT * INTO v_reg FROM public.regions WHERE region_id = lower(btrim(p_region_id)) FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Region tidak ditemukan.'; END IF;

  SELECT * INTO v_listing FROM public.region_listings WHERE region_id = v_reg.region_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Region ini tidak sedang dijual di pasar.'; END IF;
  IF v_listing.seller_firebase_uid <> p_firebase_uid AND v_reg.master_firebase_uid <> p_firebase_uid THEN
    RAISE EXCEPTION 'Hanya Region Master penjual yang dapat membatalkan listing ini.';
  END IF;

  DELETE FROM public.region_listings WHERE region_id = v_reg.region_id;
  RETURN jsonb_build_object('ok', true, 'region_id', v_reg.region_id, 'region_name', v_reg.region_name);
END;
$$;

REVOKE EXECUTE ON FUNCTION public.assign_region_master(text, text, text, text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.list_region_for_sale(text, text, numeric) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.cancel_region_listing(text, text) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.assign_region_master(text, text, text, text, text, text) TO service_role;
GRANT  EXECUTE ON FUNCTION public.list_region_for_sale(text, text, numeric) TO service_role;
GRANT  EXECUTE ON FUNCTION public.cancel_region_listing(text, text) TO service_role;
