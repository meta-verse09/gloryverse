-- Glory Verse — Organisasi Tahap 2 (Bagian 2/2: RPC Start War, Attack, Auto-Close & Settlement)
-- Jalankan SETELAH supabase/war-stage2-1.sql.
-- Semua fungsi dikunci khusus service_role (dipanggil lewat Edge Function smooth-service).
-- Sumber aturan: documentation.html (biaya 7G, penalti fake war <450.000 = +7G dari 5 perang terakhir,
-- durasi 24 jam, org bonus War Damage +5%, rank bonus +5%/rank maks +40% per 10 medali, org gold = gold/6)
-- serta war.html (tabel medali 20k..1.5M, energi 5%/hit, Tangan Kosong 20-45 DMG).

CREATE OR REPLACE FUNCTION public.war_calc_military_rank(p_firebase_uid text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_tiers   text[] := ARRAY['Private','Corporal','Sergeant','Lieutenant','Captain','Major','Colonel','General'];
  v_tier    text;
  v_cnt     integer;
  v_level   integer := 0;
  v_name    text := 'Recruit';
  v_i       integer;
  v_pct     numeric;
BEGIN
  FOR v_i IN 1..array_length(v_tiers, 1) LOOP
    v_tier := v_tiers[v_i];
    SELECT COALESCE(medal_count, 0) INTO v_cnt
    FROM public.player_war_medals
    WHERE firebase_uid = p_firebase_uid AND medal_tier = v_tier;
    IF COALESCE(v_cnt, 0) >= 10 THEN
      v_level := v_i;
      v_name  := v_tier;
    END IF;
  END LOOP;
  v_pct := LEAST(40, v_level * 5);
  RETURN jsonb_build_object(
    'rank_level', v_level,
    'rank_name', v_name,
    'bonus_pct', v_pct,
    'multiplier', ROUND(1.0 + (v_pct / 100.0), 4)
  );
END;
$$;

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

CREATE OR REPLACE FUNCTION public.war_settle(p_war_id text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_now         timestamptz := now();
  v_war         public.organization_wars%ROWTYPE;
  v_winner_side text;
  v_new_status  text;
  v_win_code    text;
  v_win_name    text;
  v_is_fake     boolean;
  v_top         RECORD;
  v_master_uid  text := NULL;
  v_master_name text := NULL;
  v_wf_bal      numeric := 0;
  v_p           RECORD;
  v_tiers_name  text[] := ARRAY['Private','Corporal','Sergeant','Lieutenant','Captain','Major','Colonel','General'];
  v_tiers_dmg   numeric[] := ARRAY[20000,40000,90000,150000,300000,600000,1000000,1500000];
  v_tiers_gold  numeric[] := ARRAY[6,10,13,20,36,45,68,86];
  v_i           integer;
  v_earned      jsonb;
  v_highest     text;
  v_p_reward    numeric;
  v_p_paid      numeric;
  v_tier_pay    numeric;
  v_org_gold    numeric;
  v_org_total   numeric := 0;
  v_tx_id       text;
  v_alert_id    text;
BEGIN
  SELECT * INTO v_war FROM public.organization_wars WHERE id = btrim(COALESCE(p_war_id, '')) FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Perang tidak ditemukan.'; END IF;
  IF v_war.status <> 'active' OR v_war.settled_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already_settled', true, 'status', v_war.status);
  END IF;
  IF v_war.ends_at IS NOT NULL AND v_now < v_war.ends_at THEN
    RETURN jsonb_build_object('ok', true, 'already_settled', false, 'status', 'active');
  END IF;

  -- Aturan 1 & 10: pemenang ditentukan dari TOTAL DAMAGE kedua kubu
  v_is_fake := (COALESCE(v_war.attacker_damage, 0) < 450000);
  IF COALESCE(v_war.attacker_damage, 0) > COALESCE(v_war.defender_damage, 0) THEN
    v_winner_side := 'attacker';
    v_new_status  := 'won';
    v_win_code    := v_war.attacker_country_code;
    v_win_name    := v_war.attacker_country_name;
  ELSIF COALESCE(v_war.attacker_damage, 0) < COALESCE(v_war.defender_damage, 0) THEN
    v_winner_side := 'defender';
    v_new_status  := 'lost';
    v_win_code    := v_war.defender_country_code;
    v_win_name    := v_war.defender_country_name;
  ELSE
    v_winner_side := 'draw';
    v_new_status  := 'draw';
    v_win_code    := v_war.defender_country_code;
    v_win_name    := v_war.defender_country_name;
  END IF;

  -- Jika penyerang menang: pindah negara penguasa region & angkat Top Damage sebagai Region Master
  IF v_winner_side = 'attacker' AND v_war.target_region_id IS NOT NULL THEN
    SELECT firebase_uid, display_name INTO v_top
    FROM public.war_player_stats
    WHERE war_id = v_war.id AND side = 'attacker' AND total_damage > 0
    ORDER BY total_damage DESC, last_hit_at ASC NULLS LAST
    LIMIT 1;
    IF FOUND THEN
      v_master_uid  := v_top.firebase_uid;
      v_master_name := v_top.display_name;
      PERFORM public.assign_region_master(
        v_war.target_region_id,
        v_top.firebase_uid,
        v_top.display_name,
        v_war.attacker_country_code,
        v_war.attacker_country_name,
        'war_winner'
      );
      INSERT INTO public.organization_regions (region_id, org_id, conquered_by_war_id, conquered_at)
      VALUES (v_war.target_region_id, v_war.org_id, v_war.id, v_now)
      ON CONFLICT (region_id) DO UPDATE
        SET org_id = EXCLUDED.org_id,
            conquered_by_war_id = EXCLUDED.conquered_by_war_id,
            conquered_at = EXCLUDED.conquered_at;
    END IF;
  END IF;

  -- Kunci War Fund global & hitung medali + gold rank + org gold (gold / 6)
  INSERT INTO public.war_fund (id, balance_gold, updated_at)
  VALUES ('global', 0, v_now) ON CONFLICT (id) DO NOTHING;
  SELECT balance_gold INTO v_wf_bal FROM public.war_fund WHERE id = 'global' FOR UPDATE;

  FOR v_p IN
    SELECT * FROM public.war_player_stats
    WHERE war_id = v_war.id AND settled IS FALSE
    ORDER BY total_damage DESC, last_hit_at ASC NULLS LAST
  LOOP
    v_earned   := '[]'::jsonb;
    v_highest  := NULL;
    v_p_reward := 0;
    v_p_paid   := 0;
    v_org_gold := 0;

    FOR v_i IN 1..array_length(v_tiers_name, 1) LOOP
      IF v_p.total_damage >= v_tiers_dmg[v_i] THEN
        v_highest  := v_tiers_name[v_i];
        v_p_reward := v_p_reward + v_tiers_gold[v_i];
        v_earned   := v_earned || jsonb_build_object(
          'tier', v_tiers_name[v_i],
          'gold', v_tiers_gold[v_i],
          'org_gold', ROUND((v_tiers_gold[v_i] / 6.0)::numeric, 2)
        );
        INSERT INTO public.player_war_medals (firebase_uid, medal_tier, medal_count, updated_at)
        VALUES (v_p.firebase_uid, v_tiers_name[v_i], 1, v_now)
        ON CONFLICT (firebase_uid, medal_tier) DO UPDATE
          SET medal_count = public.player_war_medals.medal_count + 1,
              updated_at = v_now;

        v_tier_pay := LEAST(v_wf_bal, v_tiers_gold[v_i]);
        IF v_tier_pay > 0 THEN
          v_wf_bal := ROUND((v_wf_bal - v_tier_pay)::numeric, 2);
          v_p_paid := ROUND((v_p_paid + v_tier_pay)::numeric, 2);
        END IF;
      END IF;
    END LOOP;

    IF v_p_paid > 0 THEN
      UPDATE public.player_economy
      SET gold = ROUND((gold + v_p_paid)::numeric, 2), updated_at = v_now
      WHERE firebase_uid = v_p.firebase_uid;

      -- Aturan 9: Org Gold (gold / 6) HANYA masuk ke organisasi pembuka perang jika pemain anggotanya
      IF v_p.org_id IS NOT NULL AND v_p.org_id = v_war.org_id THEN
        v_org_gold := ROUND((v_p_paid / 6.0)::numeric, 2);
        IF v_org_gold > 0 THEN
          v_org_total := ROUND((v_org_total + v_org_gold)::numeric, 2);
          v_tx_id := 'otx_' || to_char(v_now AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISSMS') || '_' || substr(md5(random()::text || v_p.firebase_uid), 1, 6);
          INSERT INTO public.organization_transactions (
            id, org_id, tx_type, war_id, player_uid, player_name, medal_tier, amount_gold, note, created_at
          ) VALUES (
            v_tx_id, v_war.org_id, 'war_org_gold', v_war.id,
            v_p.firebase_uid, v_p.display_name, v_highest, v_org_gold,
            'Bonus Gold Organisasi (gold/6) dari medali perang di ' || v_war.target_region_name || ' oleh ' || v_p.display_name,
            v_now
          );
        END IF;
      END IF;
    END IF;

    UPDATE public.war_player_stats
    SET medal_highest   = v_highest,
        medals_earned   = v_earned,
        gold_reward     = v_p_reward,
        gold_paid       = v_p_paid,
        org_gold_reward = v_org_gold,
        settled         = true
    WHERE war_id = v_war.id AND firebase_uid = v_p.firebase_uid;
  END LOOP;

  UPDATE public.war_fund SET balance_gold = v_wf_bal, updated_at = v_now WHERE id = 'global';
  IF v_org_total > 0 THEN
    UPDATE public.organizations
    SET gold_balance = ROUND((gold_balance + v_org_total)::numeric, 2), updated_at = v_now
    WHERE id = v_war.org_id;
  END IF;

  UPDATE public.organization_wars
  SET status              = v_new_status,
      ended_at            = COALESCE(ends_at, v_now),
      settled_at          = v_now,
      winner_side         = v_winner_side,
      winner_country_code = v_win_code,
      winner_country_name = v_win_name,
      region_master_uid   = v_master_uid,
      region_master_name  = v_master_name,
      is_fake_war         = v_is_fake
  WHERE id = v_war.id;

  v_alert_id := 'oal_' || to_char(v_now AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISSMS') || '_' || substr(md5(random()::text), 1, 6);
  INSERT INTO public.organization_alerts (id, org_id, event_type, message, created_at)
  VALUES (
    v_alert_id, v_war.org_id, 'war_finished',
    'Perang di ' || v_war.target_region_name || ' selesai: '
      || CASE
           WHEN v_winner_side = 'attacker' THEN 'MENANG (' || v_war.attacker_country_name || ').'
           WHEN v_winner_side = 'defender' THEN 'KALAH (' || v_war.defender_country_name || ' bertahan).'
           ELSE 'SERI (' || v_war.defender_country_name || ' tetap menguasai region).'
         END
      || CASE WHEN v_master_name IS NOT NULL THEN ' Region Master baru: ' || v_master_name || '.' ELSE '' END
      || CASE WHEN v_is_fake THEN ' [Fake War: <450.000 DMG penyerang]' ELSE '' END,
    v_now
  );

  RETURN jsonb_build_object(
    'ok', true,
    'already_settled', false,
    'status', v_new_status,
    'winner_side', v_winner_side,
    'winner_country_name', v_win_name,
    'region_master_name', v_master_name,
    'is_fake_war', v_is_fake,
    'org_gold_credited', v_org_total
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.war_attack(
  p_war_id       text,
  p_firebase_uid text,
  p_display_name text,
  p_avatar_url   text,
  p_country_code text,
  p_country_name text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_now         timestamptz := now();
  v_war         public.organization_wars%ROWTYPE;
  v_code        text := upper(btrim(COALESCE(p_country_code, '')));
  v_cname       text := btrim(COALESCE(NULLIF(p_country_name, ''), v_code));
  v_dname       text := btrim(COALESCE(NULLIF(p_display_name, ''), 'Player'));
  v_side        text;
  v_econ        public.player_economy%ROWTYPE;
  v_energy_cost numeric := 5;
  v_weapon_min  integer := 20;
  v_weapon_max  integer := 45;
  v_weapon_roll numeric;
  v_energy_fac  numeric;
  v_org_id      text := NULL;
  v_org_name    text := NULL;
  v_org_type    text := NULL;
  v_org_bonus   numeric := 1.0;
  v_mil_json    jsonb;
  v_mil_bonus   numeric := 1.0;
  v_mil_name    text := 'Recruit';
  v_hit_damage  numeric;
  v_new_energy  numeric;
  v_new_atk     numeric;
  v_new_def     numeric;
BEGIN
  IF p_firebase_uid IS NULL OR p_firebase_uid !~ '^[a-zA-Z0-9_-]{1,128}$' THEN
    RAISE EXCEPTION 'UID pemain tidak valid.';
  END IF;

  SELECT * INTO v_war FROM public.organization_wars WHERE id = btrim(COALESCE(p_war_id, '')) FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Perang tidak ditemukan.'; END IF;

  -- Tutup otomatis jika durasi 24 jam sudah habis
  IF v_war.status = 'active' AND v_war.ends_at IS NOT NULL AND v_now >= v_war.ends_at THEN
    PERFORM public.war_settle(v_war.id);
    RAISE EXCEPTION 'Waktu perang 24 jam sudah habis dan perang telah ditutup otomatis.';
  END IF;
  IF v_war.status <> 'active' THEN
    RAISE EXCEPTION 'Perang ini sudah selesai dan tidak dapat diserang lagi.';
  END IF;

  -- Aturan 6: kubu ditentukan dari kewarganegaraan pemain
  IF v_code = upper(COALESCE(v_war.attacker_country_code, '')) THEN
    v_side := 'attacker';
  ELSIF v_code = upper(COALESCE(v_war.defender_country_code, '')) THEN
    v_side := 'defender';
  ELSE
    RAISE EXCEPTION 'Hanya warga negara % atau % yang dapat bertempur dalam perang ini.',
      v_war.attacker_country_name, v_war.defender_country_name;
  END IF;

  SELECT * INTO v_econ FROM public.player_economy WHERE firebase_uid = p_firebase_uid FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Data ekonomi pemain tidak ditemukan.'; END IF;
  IF v_econ.energy < v_energy_cost THEN
    RAISE EXCEPTION 'Energy tidak cukup. Dibutuhkan minimal % energy untuk menyerang (saat ini: %).',
      v_energy_cost, trim(to_char(v_econ.energy, 'FM999999990.##'));
  END IF;

  -- Aturan 7: bonus organisasi (War Damage = +5%, Productivity/non-org = 1.00)
  SELECT om.org_id, o.name, o.org_type
  INTO v_org_id, v_org_name, v_org_type
  FROM public.organization_members om
  JOIN public.organizations o ON o.id = om.org_id
  WHERE om.firebase_uid = p_firebase_uid;

  IF v_org_id IS NOT NULL AND v_org_type = 'war_damage' THEN
    v_org_bonus := 1.05;
  END IF;

  -- Bonus pangkat militer (+5% per rank s/d +40%, dari 10 medali per rank)
  v_mil_json  := public.war_calc_military_rank(p_firebase_uid);
  v_mil_bonus := COALESCE((v_mil_json->>'multiplier')::numeric, 1.0);
  v_mil_name  := COALESCE(v_mil_json->>'rank_name', 'Recruit');

  -- Tangan Kosong (war.html: 20 - 45 DMG), Energy% (documentation.html: 100% Energy = Full Weapon Damage)
  v_weapon_roll := v_weapon_min + floor(random() * (v_weapon_max - v_weapon_min + 1));
  v_energy_fac  := GREATEST(0, LEAST(100, v_econ.energy)) / 100.0;
  v_hit_damage  := GREATEST(1, ROUND(v_weapon_roll * v_energy_fac * v_org_bonus * v_mil_bonus));
  v_new_energy  := GREATEST(0, ROUND((v_econ.energy - v_energy_cost)::numeric, 2));

  UPDATE public.player_economy
  SET energy = v_new_energy, updated_at = v_now
  WHERE firebase_uid = p_firebase_uid;

  INSERT INTO public.war_player_stats (
    war_id, firebase_uid, side, display_name, avatar_url, country_code, country_name,
    org_id, org_name, hits, total_damage, last_org_bonus, last_military_bonus, last_hit_at
  ) VALUES (
    v_war.id, p_firebase_uid, v_side, v_dname, NULLIF(btrim(COALESCE(p_avatar_url, '')), ''),
    v_code, v_cname, v_org_id, v_org_name, 1, v_hit_damage, v_org_bonus, v_mil_bonus, v_now
  )
  ON CONFLICT (war_id, firebase_uid) DO UPDATE
    SET display_name        = EXCLUDED.display_name,
        avatar_url          = COALESCE(EXCLUDED.avatar_url, public.war_player_stats.avatar_url),
        org_id              = EXCLUDED.org_id,
        org_name            = EXCLUDED.org_name,
        hits                = public.war_player_stats.hits + 1,
        total_damage        = public.war_player_stats.total_damage + v_hit_damage,
        last_org_bonus      = v_org_bonus,
        last_military_bonus = v_mil_bonus,
        last_hit_at         = v_now;

  IF v_side = 'attacker' THEN
    UPDATE public.organization_wars
    SET attacker_damage = attacker_damage + v_hit_damage
    WHERE id = v_war.id
    RETURNING attacker_damage, defender_damage INTO v_new_atk, v_new_def;
  ELSE
    UPDATE public.organization_wars
    SET defender_damage = defender_damage + v_hit_damage
    WHERE id = v_war.id
    RETURNING attacker_damage, defender_damage INTO v_new_atk, v_new_def;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'war_id', v_war.id,
    'side', v_side,
    'damage', v_hit_damage,
    'weapon_roll', v_weapon_roll,
    'energy_before', v_econ.energy,
    'energy_after', v_new_energy,
    'energy_cost', v_energy_cost,
    'energy_factor', ROUND(v_energy_fac, 4),
    'org_bonus', v_org_bonus,
    'military_bonus', v_mil_bonus,
    'military_rank', v_mil_name,
    'attacker_damage', v_new_atk,
    'defender_damage', v_new_def
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.war_calc_military_rank(text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.war_start(text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.war_settle(text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.war_attack(text, text, text, text, text, text) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.war_calc_military_rank(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.war_start(text, text, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.war_settle(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.war_attack(text, text, text, text, text, text) TO service_role;
