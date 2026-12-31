-- war-stage2-2c.sql (3 dari 4) run setelah war-stage2-1.sql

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

REVOKE EXECUTE ON FUNCTION public.war_settle(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.war_settle(text) TO service_role;

-- SELESAI war-stage2-2c.sql
