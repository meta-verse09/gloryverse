-- Glory Verse — Organisasi Tahap 1 (Bagian 1/2: Tabel, Index, Trigger, RLS)
-- Memakai ulang public.player_economy(firebase_uid) dan public.region_masters(region_id).
-- Tidak membuat tabel player baru, tidak menyentuh tabel lama (guilds, profiles, regions, wars).
-- Idempotent & aman dijalankan ulang.

CREATE TABLE IF NOT EXISTS public.organizations (
  id                  text PRIMARY KEY CHECK (id ~ '^[a-z0-9_-]{3,80}$'),
  name                text NOT NULL CHECK (char_length(btrim(name)) BETWEEN 3 AND 64),
  org_type            text NOT NULL CHECK (org_type IN ('war_damage', 'productivity')),
  recruitment         text NOT NULL DEFAULT 'open' CHECK (recruitment IN ('open', 'closed')),
  banner_url          text NOT NULL DEFAULT '/assets/org-banner-default.jpg' CHECK (btrim(banner_url) <> ''),
  gold_balance        numeric NOT NULL DEFAULT 0 CHECK (gold_balance >= 0),
  country_code        text NOT NULL DEFAULT 'ID' CHECK (country_code ~ '^[A-Z]{2,3}$'),
  country_name        text NOT NULL DEFAULT 'Indonesia',
  leader_firebase_uid text NOT NULL REFERENCES public.player_economy(firebase_uid),
  created_at          timestamptz NOT NULL DEFAULT now(),
  updated_at          timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_organizations_name_lower
  ON public.organizations (lower(btrim(name)));

-- Satu player HANYA boleh menjadi anggota satu organisasi (PRIMARY KEY pada firebase_uid).
CREATE TABLE IF NOT EXISTS public.organization_members (
  firebase_uid  text PRIMARY KEY REFERENCES public.player_economy(firebase_uid) ON DELETE CASCADE,
  org_id        text NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  role          text NOT NULL CHECK (role IN ('leader', 'officer', 'member')),
  display_name  text NOT NULL,
  avatar_url    text,
  country_code  text NOT NULL DEFAULT 'ID' CHECK (country_code ~ '^[A-Z]{2,3}$'),
  country_name  text NOT NULL DEFAULT 'Indonesia',
  joined_at     timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_org_members_org_role
  ON public.organization_members (org_id, role, joined_at);

CREATE TABLE IF NOT EXISTS public.organization_applicants (
  id            text PRIMARY KEY,
  org_id        text NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  firebase_uid  text NOT NULL REFERENCES public.player_economy(firebase_uid) ON DELETE CASCADE,
  display_name  text NOT NULL,
  avatar_url    text,
  country_code  text NOT NULL DEFAULT 'ID' CHECK (country_code ~ '^[A-Z]{2,3}$'),
  country_name  text NOT NULL DEFAULT 'Indonesia',
  message       text NOT NULL DEFAULT '',
  status        text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted', 'rejected')),
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_org_applicants_pending_unique
  ON public.organization_applicants (org_id, firebase_uid)
  WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS idx_org_applicants_org_status
  ON public.organization_applicants (org_id, status, created_at DESC);

CREATE TABLE IF NOT EXISTS public.organization_alerts (
  id           text PRIMARY KEY,
  org_id       text NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  event_type   text NOT NULL CHECK (event_type IN (
    'created', 'member_joined', 'member_rejected', 'member_kicked',
    'member_left', 'role_changed', 'leader_transferred', 'settings_updated'
  )),
  message      text NOT NULL,
  actor_uid    text,
  actor_name   text,
  target_uid   text,
  target_name  text,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_org_alerts_org_created
  ON public.organization_alerts (org_id, created_at DESC);

-- Fondasi baca-saja untuk tab Wars (Start War belum diaktifkan di Tahap 1).
CREATE TABLE IF NOT EXISTS public.organization_wars (
  id                  text PRIMARY KEY,
  org_id              text NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  target_region_id    text REFERENCES public.region_masters(region_id) ON DELETE SET NULL,
  target_region_name  text NOT NULL,
  status              text NOT NULL DEFAULT 'scheduled' CHECK (status IN ('scheduled', 'active', 'won', 'lost', 'cancelled')),
  started_at          timestamptz,
  ended_at            timestamptz,
  created_at          timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_org_wars_org_created
  ON public.organization_wars (org_id, created_at DESC);

-- Fondasi baca-saja untuk tab Regions (hanya region non-ibu kota).
CREATE TABLE IF NOT EXISTS public.organization_regions (
  region_id           text PRIMARY KEY REFERENCES public.region_masters(region_id) ON DELETE CASCADE,
  org_id              text NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  conquered_by_war_id text,
  conquered_at        timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_org_regions_org
  ON public.organization_regions (org_id, conquered_at DESC);

-- Lindungi ibu kota agar tidak pernah masuk daftar region jatuh/ditaklukkan.
CREATE OR REPLACE FUNCTION public.prevent_capital_org_region()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_is_cap boolean;
BEGIN
  SELECT is_capital INTO v_is_cap FROM public.region_masters WHERE region_id = NEW.region_id;
  IF v_is_cap IS TRUE THEN
    RAISE EXCEPTION 'Ibu kota tidak dapat diserang atau ditaklukkan oleh organisasi.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_prevent_capital_org_region ON public.organization_regions;
CREATE TRIGGER trg_prevent_capital_org_region
  BEFORE INSERT OR UPDATE ON public.organization_regions
  FOR EACH ROW
  EXECUTE FUNCTION public.prevent_capital_org_region();

-- RLS & Hak Akses: semua tulis lewat service_role RPC; daftar pelamar tertutup dari anon.
ALTER TABLE public.organizations           ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.organization_members    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.organization_applicants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.organization_alerts     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.organization_wars       ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.organization_regions    ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.organizations           FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.organization_members    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.organization_applicants FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.organization_alerts     FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.organization_wars       FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.organization_regions    FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE public.organizations        TO anon, authenticated;
GRANT SELECT ON TABLE public.organization_members TO anon, authenticated;
GRANT SELECT ON TABLE public.organization_alerts  TO anon, authenticated;
GRANT SELECT ON TABLE public.organization_wars    TO anon, authenticated;
GRANT SELECT ON TABLE public.organization_regions TO anon, authenticated;

GRANT ALL ON TABLE public.organizations           TO service_role;
GRANT ALL ON TABLE public.organization_members    TO service_role;
GRANT ALL ON TABLE public.organization_applicants TO service_role;
GRANT ALL ON TABLE public.organization_alerts     TO service_role;
GRANT ALL ON TABLE public.organization_wars       TO service_role;
GRANT ALL ON TABLE public.organization_regions    TO service_role;

DROP POLICY IF EXISTS "public_select_organizations"        ON public.organizations;
DROP POLICY IF EXISTS "public_select_organization_members" ON public.organization_members;
DROP POLICY IF EXISTS "public_select_organization_alerts"  ON public.organization_alerts;
DROP POLICY IF EXISTS "public_select_organization_wars"    ON public.organization_wars;
DROP POLICY IF EXISTS "public_select_organization_regions" ON public.organization_regions;

CREATE POLICY "public_select_organizations"
  ON public.organizations FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "public_select_organization_members"
  ON public.organization_members FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "public_select_organization_alerts"
  ON public.organization_alerts FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "public_select_organization_wars"
  ON public.organization_wars FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "public_select_organization_regions"
  ON public.organization_regions FOR SELECT TO anon, authenticated USING (true);
