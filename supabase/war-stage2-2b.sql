-- war-stage2-2b.sql (2 dari 4) run setelah war-stage2-1.sql

CREATE OR REPLACE FUNCTION public.war_start(
  p_actor_uid        text,
  p_target_region_id text,
  p_actor_name       text DEFAULT 'Player'
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_now         timestamptz := now();
  v_region_id   text := lower(btrim(COALESCE(p_target_region_id, '')));
  v_mem         public.organization_members%ROWTYPE;
  v_org         public.organizations%ROWTYPE;
  v_leader_code text;
  v_leader_name text;
  v_reg         public.region_masters%ROWTYPE;
  v_fake_cnt    integer := 0;
  v_cost_gold   numeric := 7;
  v_actor_econ  public.player_economy%ROWTYPE;
  v_war_id      text;
  v_alert_id    text;
  v_ends_at     timestamptz;
BEGIN
  IF p_actor_uid IS NULL OR p_actor_uid !~ '^[a-zA-Z0-9_-]{1,128}$' THEN
    RAISE EXCEPTION 'UID pemain tidak valid.';
  END IF;
  IF v_region_id = '' THEN
    RAISE EXCEPTION 'Region target wajib dipilih.';
  END IF;

  SELECT * INTO v_mem FROM public.organization_members WHERE firebase_uid = p_actor_uid;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Anda belum tergabung dalam organisasi.';
  END IF;
  IF v_mem.role NOT IN ('leader', 'officer') THEN
    RAISE EXCEPTION 'Hanya Leader dan Officer organisasi yang boleh memulai perang.';
  END IF;

  SELECT * INTO v_org FROM public.organizations WHERE id = v_mem.org_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Organisasi tidak ditemukan.'; END IF;

  -- Negara penyerang = kewarganegaraan Leader organisasi
  SELECT upper(country_code), country_name INTO v_leader_code, v_leader_name
  FROM public.organization_members
  WHERE org_id = v_org.id AND role = 'leader'
  LIMIT 1;
  v_leader_code := COALESCE(NULLIF(v_leader_code, ''), upper(v_org.country_code));
  v_leader_name := COALESCE(NULLIF(v_leader_name, ''), v_org.country_name);

  -- Aturan 11: maksimal 1 perang aktif per organisasi
  IF EXISTS (
    SELECT 1 FROM public.organization_wars
    WHERE org_id = v_org.id AND status = 'active'
  ) THEN
    RAISE EXCEPTION 'Organisasi % masih memiliki 1 perang aktif. Tunggu hingga perang selesai.', v_org.name;
  END IF;

  -- Validasi region target (bukan ibu kota, bukan negara sendiri, bukan War Safe, bukan sedang perang)
  SELECT * INTO v_reg FROM public.region_masters WHERE region_id = v_region_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Region target tidak ditemukan.'; END IF;
  IF v_reg.is_capital IS TRUE THEN
    RAISE EXCEPTION 'Ibu kota (%) tidak dapat diserang.', v_reg.region_name;
  END IF;
  IF upper(v_reg.country_code) = v_leader_code THEN
    RAISE EXCEPTION 'Region % sudah dikuasai negara Anda (%).', v_reg.region_name, v_leader_name;
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.region_war_safe
    WHERE region_id = v_reg.region_id AND active_until IS NOT NULL AND active_until > v_now
  ) THEN
    RAISE EXCEPTION 'Region % sedang dilindungi War Safe dan tidak dapat diserang.', v_reg.region_name;
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.organization_wars
    WHERE target_region_id = v_reg.region_id AND status = 'active'
  ) THEN
    RAISE EXCEPTION 'Region % sedang dalam perang aktif.', v_reg.region_name;
  END IF;

  -- Hitung fake war (<450.000 damage penyerang) pada 5 perang terakhir organisasi
  SELECT COUNT(*) INTO v_fake_cnt
  FROM (
    SELECT is_fake_war
    FROM public.organization_wars
    WHERE org_id = v_org.id AND status IN ('won', 'lost', 'draw')
    ORDER BY COALESCE(settled_at, ended_at, created_at) DESC
    LIMIT 5
  ) last5
  WHERE last5.is_fake_war IS TRUE;

  v_cost_gold := 7 + (7 * v_fake_cnt);

  -- Kunci & potong saldo Gold pribadi Leader/Officer
  SELECT * INTO v_actor_econ FROM public.player_economy WHERE firebase_uid = p_actor_uid FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Data ekonomi pemain tidak ditemukan.'; END IF;
  IF v_actor_econ.gold < v_cost_gold THEN
    RAISE EXCEPTION 'Gold pribadi tidak cukup. Dibutuhkan % Gold (saldo Anda: % Gold).',
      trim(to_char(v_cost_gold, 'FM999999990.00')),
      trim(to_char(v_actor_econ.gold, 'FM999999990.00'));
  END IF;

  UPDATE public.player_economy
  SET gold = ROUND((gold - v_cost_gold)::numeric, 2), updated_at = v_now
  WHERE firebase_uid = p_actor_uid;

  v_war_id   := 'war_' || to_char(v_now AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISSMS') || '_' || substr(md5(random()::text), 1, 6);
  v_alert_id := 'oal_' || to_char(v_now AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISSMS') || '_' || substr(md5(random()::text), 1, 6);
  v_ends_at  := v_now + interval '24 hours';

  INSERT INTO public.organization_wars (
    id, org_id, opener_org_name, target_region_id, target_region_name, status,
    attacker_country_code, attacker_country_name,
    defender_country_code, defender_country_name,
    started_by_uid, started_by_name, cost_gold, fake_war_count,
    started_at, ends_at, created_at
  ) VALUES (
    v_war_id, v_org.id, v_org.name, v_reg.region_id, v_reg.region_name, 'active',
    v_leader_code, v_leader_name,
    upper(v_reg.country_code), v_reg.country_name,
    p_actor_uid, btrim(COALESCE(NULLIF(p_actor_name, ''), v_mem.display_name)),
    v_cost_gold, v_fake_cnt,
    v_now, v_ends_at, v_now
  );

  INSERT INTO public.organization_alerts (
    id, org_id, event_type, message, actor_uid, actor_name, created_at
  ) VALUES (
    v_alert_id, v_org.id, 'war_started',
    btrim(COALESCE(NULLIF(p_actor_name, ''), v_mem.display_name))
      || ' memulai perang terhadap ' || v_reg.region_name
      || ' (' || v_leader_name || ' vs ' || v_reg.country_name || '). Biaya: '
      || trim(to_char(v_cost_gold, 'FM999999990.##')) || ' Gold.',
    p_actor_uid, btrim(COALESCE(NULLIF(p_actor_name, ''), v_mem.display_name)), v_now
  );

  RETURN jsonb_build_object(
    'ok', true,
    'war_id', v_war_id,
    'target_region_id', v_reg.region_id,
    'target_region_name', v_reg.region_name,
    'cost_gold', v_cost_gold,
    'fake_war_count', v_fake_cnt,
    'ends_at', to_char(v_ends_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  );
END;
$$;
REVOKE EXECUTE ON FUNCTION public.war_start(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.war_start(text, text, text) TO service_role;

-- SELESAI war-stage2-2b.sql
