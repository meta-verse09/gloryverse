-- Glory Verse — Organisasi Tahap 1 (Bagian 2/2: RPC Manajemen Organisasi)
-- Jalankan setelah supabase/organizations-1.sql.
-- Semua fungsi dikunci khusus service_role (dipanggil lewat Edge Function smooth-service).

CREATE OR REPLACE FUNCTION public.org_create(
  p_firebase_uid text,
  p_name         text,
  p_org_type     text,
  p_recruitment  text,
  p_display_name text,
  p_avatar_url   text,
  p_country_code text,
  p_country_name text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_now    timestamptz := now();
  v_name   text := btrim(COALESCE(p_name, ''));
  v_type   text := lower(btrim(COALESCE(p_org_type, '')));
  v_rec    text := lower(btrim(COALESCE(p_recruitment, 'open')));
  v_code   text := upper(btrim(COALESCE(NULLIF(p_country_code, ''), 'ID')));
  v_cname  text := btrim(COALESCE(NULLIF(p_country_name, ''), 'Indonesia'));
  v_dname  text := btrim(COALESCE(NULLIF(p_display_name, ''), 'Player'));
  v_org_id text;
  v_slug   text;
  v_alert  text;
BEGIN
  IF p_firebase_uid IS NULL OR p_firebase_uid !~ '^[a-zA-Z0-9_-]{1,128}$' THEN
    RAISE EXCEPTION 'UID pemain tidak valid.';
  END IF;
  IF char_length(v_name) < 3 OR char_length(v_name) > 64 THEN
    RAISE EXCEPTION 'Nama organisasi harus 3 sampai 64 karakter.';
  END IF;
  IF v_type NOT IN ('war_damage', 'productivity') THEN
    RAISE EXCEPTION 'Tipe organisasi harus War Damage atau Productivity.';
  END IF;
  IF v_rec NOT IN ('open', 'closed') THEN
    RAISE EXCEPTION 'Rekrutmen harus Open atau Closed.';
  END IF;
  IF v_code !~ '^[A-Z]{2,3}$' THEN v_code := 'ID'; END IF;

  IF EXISTS (SELECT 1 FROM public.organization_members WHERE firebase_uid = p_firebase_uid) THEN
    RAISE EXCEPTION 'Anda sudah tergabung dalam organisasi lain. Satu pemain hanya boleh punya satu organisasi.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.organizations WHERE lower(btrim(name)) = lower(v_name)) THEN
    RAISE EXCEPTION 'Nama organisasi "%" sudah digunakan.', v_name;
  END IF;

  v_slug   := substr(regexp_replace(lower(v_name), '[^a-z0-9]+', '_', 'g'), 1, 24);
  v_org_id := 'org_' || COALESCE(NULLIF(trim(both '_' from v_slug), ''), 'group') || '_' || substr(md5(random()::text || v_now::text), 1, 6);
  v_alert  := 'oal_' || to_char(v_now AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISSMS') || '_' || substr(md5(random()::text), 1, 6);

  INSERT INTO public.organizations (
    id, name, org_type, recruitment, banner_url, gold_balance, country_code, country_name, leader_firebase_uid, created_at, updated_at
  ) VALUES (
    v_org_id, v_name, v_type, v_rec, '/assets/org-banner-default.jpg', 0, v_code, v_cname, p_firebase_uid, v_now, v_now
  );

  INSERT INTO public.organization_members (
    firebase_uid, org_id, role, display_name, avatar_url, country_code, country_name, joined_at, updated_at
  ) VALUES (
    p_firebase_uid, v_org_id, 'leader', v_dname, NULLIF(btrim(COALESCE(p_avatar_url, '')), ''), v_code, v_cname, v_now, v_now
  );

  DELETE FROM public.organization_applicants WHERE firebase_uid = p_firebase_uid AND status = 'pending';

  INSERT INTO public.organization_alerts (id, org_id, event_type, message, actor_uid, actor_name, created_at)
  VALUES (v_alert, v_org_id, 'created', v_dname || ' mendirikan organisasi ' || v_name || '.', p_firebase_uid, v_dname, v_now);

  RETURN jsonb_build_object('ok', true, 'org_id', v_org_id, 'name', v_name, 'role', 'leader');
END;
$$;

CREATE OR REPLACE FUNCTION public.org_apply(
  p_firebase_uid text,
  p_org_id       text,
  p_display_name text,
  p_avatar_url   text,
  p_country_code text,
  p_country_name text,
  p_message      text DEFAULT ''
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_now   timestamptz := now();
  v_org   public.organizations%ROWTYPE;
  v_code  text := upper(btrim(COALESCE(NULLIF(p_country_code, ''), 'ID')));
  v_cname text := btrim(COALESCE(NULLIF(p_country_name, ''), 'Indonesia'));
  v_dname text := btrim(COALESCE(NULLIF(p_display_name, ''), 'Player'));
  v_app   text;
BEGIN
  IF p_firebase_uid IS NULL OR p_firebase_uid !~ '^[a-zA-Z0-9_-]{1,128}$' THEN
    RAISE EXCEPTION 'UID pemain tidak valid.';
  END IF;
  IF v_code !~ '^[A-Z]{2,3}$' THEN v_code := 'ID'; END IF;
  IF EXISTS (SELECT 1 FROM public.organization_members WHERE firebase_uid = p_firebase_uid) THEN
    RAISE EXCEPTION 'Anda sudah tergabung dalam organisasi.';
  END IF;

  SELECT * INTO v_org FROM public.organizations WHERE id = lower(btrim(COALESCE(p_org_id, '')));
  IF NOT FOUND THEN RAISE EXCEPTION 'Organisasi tidak ditemukan.'; END IF;
  IF v_org.recruitment <> 'open' THEN
    RAISE EXCEPTION 'Rekrutmen organisasi % sedang ditutup.', v_org.name;
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.organization_applicants
    WHERE org_id = v_org.id AND firebase_uid = p_firebase_uid AND status = 'pending'
  ) THEN
    RAISE EXCEPTION 'Lamaran Anda ke % masih menunggu persetujuan.', v_org.name;
  END IF;

  v_app := 'oap_' || to_char(v_now AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISSMS') || '_' || substr(md5(random()::text), 1, 6);
  INSERT INTO public.organization_applicants (
    id, org_id, firebase_uid, display_name, avatar_url, country_code, country_name, message, status, created_at, updated_at
  ) VALUES (
    v_app, v_org.id, p_firebase_uid, v_dname, NULLIF(btrim(COALESCE(p_avatar_url, '')), ''),
    v_code, v_cname, left(btrim(COALESCE(p_message, '')), 200), 'pending', v_now, v_now
  );
  RETURN jsonb_build_object('ok', true, 'applicant_id', v_app, 'org_id', v_org.id, 'org_name', v_org.name);
END;
$$;

CREATE OR REPLACE FUNCTION public.org_decide_applicant(
  p_actor_uid    text,
  p_applicant_id text,
  p_decision     text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_now   timestamptz := now();
  v_dec   text := lower(btrim(COALESCE(p_decision, '')));
  v_app   public.organization_applicants%ROWTYPE;
  v_actor public.organization_members%ROWTYPE;
  v_alert text;
BEGIN
  IF v_dec NOT IN ('accept', 'reject') THEN
    RAISE EXCEPTION 'Keputusan lamaran tidak valid.';
  END IF;
  SELECT * INTO v_app FROM public.organization_applicants WHERE id = btrim(COALESCE(p_applicant_id, '')) FOR UPDATE;
  IF NOT FOUND OR v_app.status <> 'pending' THEN
    RAISE EXCEPTION 'Lamaran tidak ditemukan atau sudah diproses.';
  END IF;

  SELECT * INTO v_actor FROM public.organization_members WHERE firebase_uid = p_actor_uid FOR UPDATE;
  IF NOT FOUND OR v_actor.org_id <> v_app.org_id OR v_actor.role NOT IN ('leader', 'officer') THEN
    RAISE EXCEPTION 'Hanya Leader atau Officer yang dapat memproses lamaran masuk.';
  END IF;

  v_alert := 'oal_' || to_char(v_now AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISSMS') || '_' || substr(md5(random()::text), 1, 6);

  IF v_dec = 'accept' THEN
    IF EXISTS (SELECT 1 FROM public.organization_members WHERE firebase_uid = v_app.firebase_uid) THEN
      UPDATE public.organization_applicants SET status = 'rejected', updated_at = v_now WHERE id = v_app.id;
      RAISE EXCEPTION '% sudah bergabung dengan organisasi lain.', v_app.display_name;
    END IF;
    INSERT INTO public.organization_members (
      firebase_uid, org_id, role, display_name, avatar_url, country_code, country_name, joined_at, updated_at
    ) VALUES (
      v_app.firebase_uid, v_app.org_id, 'member', v_app.display_name, v_app.avatar_url,
      v_app.country_code, v_app.country_name, v_now, v_now
    );
    UPDATE public.organization_applicants SET status = 'accepted', updated_at = v_now WHERE id = v_app.id;
    DELETE FROM public.organization_applicants WHERE firebase_uid = v_app.firebase_uid AND status = 'pending' AND id <> v_app.id;
    INSERT INTO public.organization_alerts (id, org_id, event_type, message, actor_uid, actor_name, target_uid, target_name, created_at)
    VALUES (v_alert, v_app.org_id, 'member_joined', v_app.display_name || ' diterima sebagai Member oleh ' || v_actor.display_name || '.', v_actor.firebase_uid, v_actor.display_name, v_app.firebase_uid, v_app.display_name, v_now);
  ELSE
    UPDATE public.organization_applicants SET status = 'rejected', updated_at = v_now WHERE id = v_app.id;
    INSERT INTO public.organization_alerts (id, org_id, event_type, message, actor_uid, actor_name, target_uid, target_name, created_at)
    VALUES (v_alert, v_app.org_id, 'member_rejected', 'Lamaran ' || v_app.display_name || ' ditolak oleh ' || v_actor.display_name || '.', v_actor.firebase_uid, v_actor.display_name, v_app.firebase_uid, v_app.display_name, v_now);
  END IF;

  RETURN jsonb_build_object('ok', true, 'decision', v_dec, 'applicant_id', v_app.id);
END;
$$;

CREATE OR REPLACE FUNCTION public.org_change_member_role(
  p_actor_uid  text,
  p_target_uid text,
  p_new_role   text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_now    timestamptz := now();
  v_role   text := lower(btrim(COALESCE(p_new_role, '')));
  v_actor  public.organization_members%ROWTYPE;
  v_target public.organization_members%ROWTYPE;
  v_alert  text;
BEGIN
  IF v_role NOT IN ('leader', 'officer', 'member') THEN
    RAISE EXCEPTION 'Pangkat tidak valid.';
  END IF;
  SELECT * INTO v_actor FROM public.organization_members WHERE firebase_uid = p_actor_uid FOR UPDATE;
  IF NOT FOUND OR v_actor.role <> 'leader' THEN
    RAISE EXCEPTION 'Hanya Leader yang dapat mengubah pangkat anggota.';
  END IF;
  IF p_target_uid = p_actor_uid THEN
    RAISE EXCEPTION 'Pilih anggota lain untuk mengubah pangkat.';
  END IF;

  SELECT * INTO v_target FROM public.organization_members WHERE firebase_uid = p_target_uid FOR UPDATE;
  IF NOT FOUND OR v_target.org_id <> v_actor.org_id THEN
    RAISE EXCEPTION 'Anggota tidak ditemukan di organisasi Anda.';
  END IF;

  v_alert := 'oal_' || to_char(v_now AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISSMS') || '_' || substr(md5(random()::text), 1, 6);

  IF v_role = 'leader' THEN
    IF v_target.role <> 'officer' THEN
      RAISE EXCEPTION 'Kepemimpinan hanya dapat diserahkan kepada Officer.';
    END IF;
    UPDATE public.organization_members SET role = 'officer', updated_at = v_now WHERE firebase_uid = v_actor.firebase_uid;
    UPDATE public.organization_members SET role = 'leader',  updated_at = v_now WHERE firebase_uid = v_target.firebase_uid;
    UPDATE public.organizations SET leader_firebase_uid = v_target.firebase_uid, updated_at = v_now WHERE id = v_actor.org_id;
    INSERT INTO public.organization_alerts (id, org_id, event_type, message, actor_uid, actor_name, target_uid, target_name, created_at)
    VALUES (v_alert, v_actor.org_id, 'leader_transferred', v_actor.display_name || ' menyerahkan jabatan Leader kepada ' || v_target.display_name || '.', v_actor.firebase_uid, v_actor.display_name, v_target.firebase_uid, v_target.display_name, v_now);
  ELSE
    IF v_target.role = v_role THEN
      RETURN jsonb_build_object('ok', true, 'role', v_role);
    END IF;
    UPDATE public.organization_members SET role = v_role, updated_at = v_now WHERE firebase_uid = v_target.firebase_uid;
    INSERT INTO public.organization_alerts (id, org_id, event_type, message, actor_uid, actor_name, target_uid, target_name, created_at)
    VALUES (v_alert, v_actor.org_id, 'role_changed', 'Pangkat ' || v_target.display_name || ' diubah menjadi ' || initcap(v_role) || ' oleh ' || v_actor.display_name || '.', v_actor.firebase_uid, v_actor.display_name, v_target.firebase_uid, v_target.display_name, v_now);
  END IF;

  RETURN jsonb_build_object('ok', true, 'target_uid', v_target.firebase_uid, 'new_role', v_role);
END;
$$;

CREATE OR REPLACE FUNCTION public.org_kick_member(
  p_actor_uid  text,
  p_target_uid text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_now    timestamptz := now();
  v_actor  public.organization_members%ROWTYPE;
  v_target public.organization_members%ROWTYPE;
  v_alert  text;
BEGIN
  SELECT * INTO v_actor FROM public.organization_members WHERE firebase_uid = p_actor_uid FOR UPDATE;
  IF NOT FOUND OR v_actor.role <> 'leader' THEN
    RAISE EXCEPTION 'Hanya Leader yang dapat mengeluarkan anggota.';
  END IF;
  IF p_target_uid = p_actor_uid THEN
    RAISE EXCEPTION 'Leader tidak dapat mengeluarkan diri sendiri.';
  END IF;
  SELECT * INTO v_target FROM public.organization_members WHERE firebase_uid = p_target_uid FOR UPDATE;
  IF NOT FOUND OR v_target.org_id <> v_actor.org_id THEN
    RAISE EXCEPTION 'Anggota tidak ditemukan di organisasi Anda.';
  END IF;

  DELETE FROM public.organization_members WHERE firebase_uid = v_target.firebase_uid;
  v_alert := 'oal_' || to_char(v_now AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISSMS') || '_' || substr(md5(random()::text), 1, 6);
  INSERT INTO public.organization_alerts (id, org_id, event_type, message, actor_uid, actor_name, target_uid, target_name, created_at)
  VALUES (v_alert, v_actor.org_id, 'member_kicked', v_target.display_name || ' dikeluarkan dari organisasi oleh ' || v_actor.display_name || '.', v_actor.firebase_uid, v_actor.display_name, v_target.firebase_uid, v_target.display_name, v_now);

  RETURN jsonb_build_object('ok', true, 'kicked_uid', v_target.firebase_uid);
END;
$$;

CREATE OR REPLACE FUNCTION public.org_leave(p_firebase_uid text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_now    timestamptz := now();
  v_member public.organization_members%ROWTYPE;
  v_alert  text;
BEGIN
  SELECT * INTO v_member FROM public.organization_members WHERE firebase_uid = p_firebase_uid FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Anda tidak sedang bergabung di organisasi mana pun.'; END IF;
  IF v_member.role = 'leader' THEN
    RAISE EXCEPTION 'Leader tidak dapat keluar sebelum menyerahkan kepemimpinan ke Officer lain.';
  END IF;

  DELETE FROM public.organization_members WHERE firebase_uid = v_member.firebase_uid;
  v_alert := 'oal_' || to_char(v_now AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISSMS') || '_' || substr(md5(random()::text), 1, 6);
  INSERT INTO public.organization_alerts (id, org_id, event_type, message, actor_uid, actor_name, created_at)
  VALUES (v_alert, v_member.org_id, 'member_left', v_member.display_name || ' keluar dari organisasi.', v_member.firebase_uid, v_member.display_name, v_now);

  RETURN jsonb_build_object('ok', true, 'org_id', v_member.org_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.org_update_settings(
  p_actor_uid   text,
  p_name        text,
  p_org_type    text,
  p_recruitment text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_now   timestamptz := now();
  v_name  text := btrim(COALESCE(p_name, ''));
  v_type  text := lower(btrim(COALESCE(p_org_type, '')));
  v_rec   text := lower(btrim(COALESCE(p_recruitment, '')));
  v_actor public.organization_members%ROWTYPE;
  v_org   public.organizations%ROWTYPE;
  v_alert text;
BEGIN
  IF char_length(v_name) < 3 OR char_length(v_name) > 64 THEN
    RAISE EXCEPTION 'Nama organisasi harus 3 sampai 64 karakter.';
  END IF;
  IF v_type NOT IN ('war_damage', 'productivity') THEN
    RAISE EXCEPTION 'Tipe organisasi harus War Damage atau Productivity.';
  END IF;
  IF v_rec NOT IN ('open', 'closed') THEN
    RAISE EXCEPTION 'Rekrutmen harus Open atau Closed.';
  END IF;

  SELECT * INTO v_actor FROM public.organization_members WHERE firebase_uid = p_actor_uid FOR UPDATE;
  IF NOT FOUND OR v_actor.role NOT IN ('leader', 'officer') THEN
    RAISE EXCEPTION 'Hanya Leader atau Officer yang dapat mengubah pengaturan organisasi.';
  END IF;
  SELECT * INTO v_org FROM public.organizations WHERE id = v_actor.org_id FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.organizations WHERE lower(btrim(name)) = lower(v_name) AND id <> v_org.id) THEN
    RAISE EXCEPTION 'Nama organisasi "%" sudah digunakan organisasi lain.', v_name;
  END IF;

  UPDATE public.organizations
  SET name = v_name, org_type = v_type, recruitment = v_rec, updated_at = v_now
  WHERE id = v_org.id;

  v_alert := 'oal_' || to_char(v_now AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISSMS') || '_' || substr(md5(random()::text), 1, 6);
  INSERT INTO public.organization_alerts (id, org_id, event_type, message, actor_uid, actor_name, created_at)
  VALUES (v_alert, v_org.id, 'settings_updated', v_actor.display_name || ' memperbarui pengaturan organisasi (' || v_name || ', ' || CASE WHEN v_type = 'war_damage' THEN 'War Damage' ELSE 'Productivity' END || ', ' || initcap(v_rec) || ').', v_actor.firebase_uid, v_actor.display_name, v_now);

  RETURN jsonb_build_object('ok', true, 'org_id', v_org.id, 'name', v_name, 'org_type', v_type, 'recruitment', v_rec);
END;
$$;

REVOKE EXECUTE ON FUNCTION public.org_create(text, text, text, text, text, text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.org_apply(text, text, text, text, text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.org_decide_applicant(text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.org_change_member_role(text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.org_kick_member(text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.org_leave(text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.org_update_settings(text, text, text, text) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.org_create(text, text, text, text, text, text, text, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.org_apply(text, text, text, text, text, text, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.org_decide_applicant(text, text, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.org_change_member_role(text, text, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.org_kick_member(text, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.org_leave(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.org_update_settings(text, text, text, text) TO service_role;
