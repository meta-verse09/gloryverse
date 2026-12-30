-- Glory Verse — Region Master & Pasar Region (Bagian 1/3: Tabel, Seed, RLS)
-- Memakai tabel baru public.region_masters (tidak menyentuh public.regions lama).
-- Idempotent & aman dijalankan ulang.
CREATE TABLE IF NOT EXISTS public.region_masters (
  region_id            text PRIMARY KEY CHECK (region_id ~ '^[a-z0-9_-]{1,64}$'),
  region_name          text NOT NULL,
  country_code         text NOT NULL CHECK (country_code ~ '^[A-Z]{2,3}$'),
  country_name         text NOT NULL,
  is_capital           boolean NOT NULL DEFAULT false,
  master_firebase_uid  text CHECK (master_firebase_uid IS NULL OR master_firebase_uid ~ '^[a-zA-Z0-9_-]{1,128}$'),
  master_name          text,
  master_country_code  text CHECK (master_country_code IS NULL OR master_country_code ~ '^[A-Z]{2,3}$'),
  master_country_name  text,
  master_assigned_at   timestamptz,
  master_source        text NOT NULL DEFAULT 'none' CHECK (master_source IN ('none','war_winner','market_purchase','admin_seed')),
  image_url            text,
  updated_at           timestamptz NOT NULL DEFAULT now(),
  CHECK (NOT is_capital OR master_firebase_uid IS NULL)
);

CREATE TABLE IF NOT EXISTS public.region_listings (
  region_id            text PRIMARY KEY REFERENCES public.region_masters(region_id) ON DELETE CASCADE,
  seller_firebase_uid  text NOT NULL CHECK (seller_firebase_uid ~ '^[a-zA-Z0-9_-]{1,128}$'),
  seller_name          text NOT NULL,
  seller_country_code  text NOT NULL CHECK (seller_country_code ~ '^[A-Z]{2,3}$'),
  seller_country_name  text NOT NULL,
  price_gold           numeric NOT NULL CHECK (price_gold > 0 AND price_gold <= 10000000),
  listed_at            timestamptz NOT NULL DEFAULT now(),
  updated_at           timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.region_transactions (
  id                   text PRIMARY KEY,
  region_id            text NOT NULL REFERENCES public.region_masters(region_id) ON DELETE CASCADE,
  region_name          text NOT NULL,
  seller_firebase_uid  text NOT NULL,
  seller_name          text NOT NULL,
  seller_country_code  text NOT NULL,
  seller_country_name  text NOT NULL,
  buyer_firebase_uid   text NOT NULL,
  buyer_name           text NOT NULL,
  buyer_country_code   text NOT NULL,
  buyer_country_name   text NOT NULL,
  price_gold           numeric NOT NULL CHECK (price_gold > 0),
  created_at           timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_region_tx_region_date
  ON public.region_transactions (region_id, created_at DESC);

INSERT INTO public.region_masters (
  region_id, region_name, country_code, country_name, is_capital, image_url, master_source
) VALUES
  ('reg_id_capital', 'Jakarta', 'ID', 'Indonesia', true,  '/assets/region-jakarta.jpg', 'none'),
  ('reg_id_bandung', 'Bandung', 'ID', 'Indonesia', false, '/assets/region-bandung.jpg', 'none'),
  ('reg_ph_iloilo',  'Iloilo',  'PH', 'Filipina',  false, '/assets/region-iloilo.jpg',  'none')
ON CONFLICT (region_id) DO NOTHING;

ALTER TABLE public.region_masters      ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.region_listings     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.region_transactions ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.region_masters      FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.region_listings     FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.region_transactions FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE public.region_masters      TO anon, authenticated;
GRANT SELECT ON TABLE public.region_listings     TO anon, authenticated;
GRANT SELECT ON TABLE public.region_transactions TO anon, authenticated;

GRANT ALL ON TABLE public.region_masters      TO service_role;
GRANT ALL ON TABLE public.region_listings     TO service_role;
GRANT ALL ON TABLE public.region_transactions TO service_role;

DROP POLICY IF EXISTS "public_select_region_masters"      ON public.region_masters;
DROP POLICY IF EXISTS "public_select_region_listings"     ON public.region_listings;
DROP POLICY IF EXISTS "public_select_region_transactions" ON public.region_transactions;

CREATE POLICY "public_select_region_masters"
  ON public.region_masters FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "public_select_region_listings"
  ON public.region_listings FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "public_select_region_transactions"
  ON public.region_transactions FOR SELECT TO anon, authenticated USING (true);
