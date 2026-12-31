-- war-stage2-2a.sql (1 dari 4) run setelah war-stage2-1.sql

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

REVOKE EXECUTE ON FUNCTION public.war_calc_military_rank(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.war_calc_military_rank(text) TO service_role;

-- SELESAI war-stage2-2a.sql
