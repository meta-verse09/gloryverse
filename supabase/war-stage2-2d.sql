-- war-stage2-2d.sql (4 dari 4) run setelah war-stage2-1.sql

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

REVOKE EXECUTE ON FUNCTION public.war_attack(text, text, text, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.war_attack(text, text, text, text, text, text) TO service_role;

-- SELESAI war-stage2-2d.sql
