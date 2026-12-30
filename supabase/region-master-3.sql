-- Glory Verse — Region Master & Pasar Region (Bagian 3/3: Transaksi Beli Atomik)
-- Jalankan setelah supabase/region-master-2.sql. Idempotent & aman dijalankan ulang.

CREATE OR REPLACE FUNCTION public.buy_region_listing(
  p_buyer_firebase_uid text,
  p_buyer_name         text,
  p_buyer_country_code text,
  p_buyer_country_name text,
  p_region_id          text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_now         timestamptz := now();
  v_region_id   text;
  v_buyer_code  text;
  v_buyer_cname text;
  v_buyer_name  text;
  v_reg         public.regions%ROWTYPE;
  v_listing     public.region_listings%ROWTYPE;
  v_first_uid   text;
  v_second_uid  text;
  v_buyer       public.player_economy%ROWTYPE;
  v_seller      public.player_economy%ROWTYPE;
  v_buyer_after numeric;
  v_sell_after  numeric;
  v_tx_id       text;
BEGIN
  v_region_id   := lower(btrim(COALESCE(p_region_id, '')));
  v_buyer_code  := upper(btrim(COALESCE(p_buyer_country_code, '')));
  v_buyer_cname := btrim(COALESCE(NULLIF(p_buyer_country_name, ''), v_buyer_code));
  v_buyer_name  := btrim(COALESCE(NULLIF(p_buyer_name, ''), 'Player'));

  IF p_buyer_firebase_uid IS NULL OR p_buyer_firebase_uid !~ '^[a-zA-Z0-9_-]{1,128}$' THEN
    RAISE EXCEPTION 'UID pembeli tidak valid.';
  END IF;
  IF v_buyer_code !~ '^[A-Z]{2,3}$' THEN
    RAISE EXCEPTION 'Kode negara kewarganegaraan pembeli tidak valid.';
  END IF;

  -- 1) Kunci baris region & listing
  SELECT * INTO v_reg FROM public.regions WHERE region_id = v_region_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Region tidak ditemukan.'; END IF;
  IF v_reg.is_capital IS TRUE THEN
    RAISE EXCEPTION 'Ibu kota tidak dapat dibeli atau dijual.';
  END IF;

  SELECT * INTO v_listing FROM public.region_listings WHERE region_id = v_reg.region_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Listing region sudah tidak tersedia atau sudah terjual.'; END IF;

  IF v_listing.seller_firebase_uid = p_buyer_firebase_uid OR v_reg.master_firebase_uid = p_buyer_firebase_uid THEN
    RAISE EXCEPTION 'Anda tidak boleh membeli region milik Anda sendiri.';
  END IF;

  -- 2) Kunci baris player_economy pembeli & penjual secara terurut (cegah deadlock)
  v_first_uid  := LEAST(p_buyer_firebase_uid, v_listing.seller_firebase_uid);
  v_second_uid := GREATEST(p_buyer_firebase_uid, v_listing.seller_firebase_uid);
  PERFORM 1 FROM public.player_economy WHERE firebase_uid = v_first_uid FOR UPDATE;
  PERFORM 1 FROM public.player_economy WHERE firebase_uid = v_second_uid FOR UPDATE;

  SELECT * INTO v_buyer FROM public.player_economy WHERE firebase_uid = p_buyer_firebase_uid;
  IF NOT FOUND THEN RAISE EXCEPTION 'Data ekonomi pembeli belum diinisialisasi.'; END IF;
  SELECT * INTO v_seller FROM public.player_economy WHERE firebase_uid = v_listing.seller_firebase_uid;
  IF NOT FOUND THEN RAISE EXCEPTION 'Data ekonomi penjual tidak ditemukan.'; END IF;

  -- 3) Validasi saldo pembeli cukup (bila kurang, batalkan seluruh transaksi)
  IF v_buyer.gold < v_listing.price_gold THEN
    RAISE EXCEPTION 'Saldo Gold tidak cukup (% Gold tersedia, harga % Gold). Transaksi dibatalkan.',
      ROUND(v_buyer.gold, 2), ROUND(v_listing.price_gold, 2);
  END IF;

  -- 4) Hitung saldo baru & ID transaksi atomik
  v_buyer_after := ROUND(v_buyer.gold - v_listing.price_gold, 2);
  v_sell_after  := ROUND(v_seller.gold + v_listing.price_gold, 2);
  v_tx_id       := 'rtx_' || v_reg.region_id || '_' || to_char(v_now AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISSMS') || '_' || substr(md5(random()::text), 1, 6);

  -- 5) Eksekusi seluruh perubahan secara atomik dalam satu transaksi Postgres
  UPDATE public.player_economy SET gold = v_buyer_after, updated_at = v_now WHERE firebase_uid = v_buyer.firebase_uid;
  UPDATE public.player_economy SET gold = v_sell_after,  updated_at = v_now WHERE firebase_uid = v_seller.firebase_uid;

  UPDATE public.regions
  SET master_firebase_uid = v_buyer.firebase_uid,
      master_name         = v_buyer_name,
      master_country_code = v_buyer_code,
      master_country_name = v_buyer_cname,
      country_code        = v_buyer_code,
      country_name        = v_buyer_cname,
      master_assigned_at  = v_now,
      master_source       = 'market_purchase',
      updated_at          = v_now
  WHERE region_id = v_reg.region_id;

  DELETE FROM public.region_listings WHERE region_id = v_reg.region_id;

  INSERT INTO public.region_transactions (
    id, region_id, region_name,
    seller_firebase_uid, seller_name, seller_country_code, seller_country_name,
    buyer_firebase_uid,  buyer_name,  buyer_country_code,  buyer_country_name,
    price_gold, created_at
  ) VALUES (
    v_tx_id, v_reg.region_id, v_reg.region_name,
    v_seller.firebase_uid, v_listing.seller_name, v_listing.seller_country_code, v_listing.seller_country_name,
    v_buyer.firebase_uid,  v_buyer_name,          v_buyer_code,                  v_buyer_cname,
    v_listing.price_gold, v_now
  );

  RETURN jsonb_build_object(
    'ok', true, 'tx_id', v_tx_id, 'region_id', v_reg.region_id, 'region_name', v_reg.region_name,
    'price_gold', v_listing.price_gold,
    'seller_uid', v_seller.firebase_uid, 'seller_name', v_listing.seller_name, 'seller_gold_after', v_sell_after,
    'buyer_uid', v_buyer.firebase_uid,   'buyer_name', v_buyer_name,           'buyer_gold_after', v_buyer_after,
    'new_country_code', v_buyer_code,    'new_country_name', v_buyer_cname,
    'utc_time', to_char(v_now AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.buy_region_listing(text, text, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.buy_region_listing(text, text, text, text, text) TO service_role;
