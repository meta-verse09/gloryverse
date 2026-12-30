import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { createRemoteJWKSet, jwtVerify } from "https://esm.sh/jose@5.9.6";

const FIREBASE_PROJECT_ID = "gen-lang-client-0514427323";
const FIREBASE_ISSUER = `https://securetoken.google.com/${FIREBASE_PROJECT_ID}`;
const FIREBASE_JWKS_URL =
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";

const JWKS = createRemoteJWKSet(new URL(FIREBASE_JWKS_URL));

const ALLOWED_ORIGINS = new Set([
  "https://gloryverse.id",
  "https://www.gloryverse.id",
  "https://ais-dev-pxcheb33cg7n5lsepeslqd-201229179919.asia-southeast1.run.app",
  "https://ais-pre-pxcheb33cg7n5lsepeslqd-201229179919.asia-southeast1.run.app",
  "http://localhost:3000",
  "http://127.0.0.1:3000",
]);

function corsHeaders(req: Request): Record<string, string> {
  const origin = req.headers.get("origin") || "";
  const allowOrigin = ALLOWED_ORIGINS.has(origin) ? origin : "https://gloryverse.id";
  return {
    "Access-Control-Allow-Origin": allowOrigin,
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Access-Control-Allow-Headers": "Authorization, Content-Type, apikey, x-client-info, x-firebase-token",
    "Vary": "Origin",
    "Content-Type": "application/json; charset=utf-8",
  };
}

function jsonRes(req: Request, status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: corsHeaders(req),
  });
}

function clampNum(val: unknown, min: number, max: number, fallback: number): number {
  const n = Number(val);
  if (!Number.isFinite(n)) return fallback;
  return Math.round(Math.min(max, Math.max(min, n)) * 100) / 100;
}

async function verifyFirebaseIdToken(req: Request): Promise<string> {
  const customHeader = (
    req.headers.get("x-firebase-token") ||
    req.headers.get("X-Firebase-Token") ||
    ""
  ).trim();

  let token = customHeader;
  if (!token) {
    const authHeader = req.headers.get("authorization") || req.headers.get("Authorization") || "";
    const match = authHeader.match(/^Bearer\s+(.+)$/i);
    if (!match || !match[1]) {
      throw new Error("Token login Firebase tidak ditemukan di header x-firebase-token maupun Authorization.");
    }
    token = match[1].trim();
  }
  const { payload } = await jwtVerify(token, JWKS, {
    issuer: FIREBASE_ISSUER,
    audience: FIREBASE_PROJECT_ID,
    algorithms: ["RS256"],
  });

  const sub = typeof payload.sub === "string" ? payload.sub.trim() : "";
  if (!sub || !/^[a-zA-Z0-9_-]{1,128}$/.test(sub)) {
    throw new Error("UID di dalam token Firebase tidak valid.");
  }
  if (typeof payload.user_id === "string" && payload.user_id !== sub) {
    throw new Error("Klaim token Firebase tidak konsisten.");
  }
  return sub;
}

async function ensurePlayerEconomy(
  supabaseAdmin: ReturnType<typeof createClient>,
  uid: string,
  initial: Record<string, unknown> | null | undefined,
) {
  const { data: existing, error: selErr } = await supabaseAdmin
    .from("player_economy")
    .select("firebase_uid, energy, gold, economic_score, gathering_skill, country_bonus, org_bonus, updated_at")
    .eq("firebase_uid", uid)
    .maybeSingle();

  if (selErr) {
    throw new Error(`Gagal membaca player_economy: ${selErr.message}`);
  }
  if (existing) {
    return existing;
  }

  // Bootstrap SATU KALI saja saat baris pemain belum ada di Supabase.
  // Setelah baris dibuat, Supabase menjadi satu-satunya sumber kebenaran.
  const initRow = {
    firebase_uid: uid,
    energy: clampNum(initial?.energy, 0, 100, 100),
    gold: clampNum(initial?.gold, 0, 1000000, 10),
    economic_score: clampNum(initial?.economic_score, 0, 1000000, 0),
    gathering_skill: clampNum(initial?.gathering_skill, 0, 100, 0),
    country_bonus: 0,
    org_bonus: 0,
  };

  const { error: upErr } = await supabaseAdmin
    .from("player_economy")
    .upsert(initRow, { onConflict: "firebase_uid", ignoreDuplicates: true });

  if (upErr) {
    throw new Error(`Gagal membuat data awal player_economy: ${upErr.message}`);
  }

  const { data: created, error: readBackErr } = await supabaseAdmin
    .from("player_economy")
    .select("firebase_uid, energy, gold, economic_score, gathering_skill, country_bonus, org_bonus, updated_at")
    .eq("firebase_uid", uid)
    .single();

  if (readBackErr) {
    throw new Error(`Gagal membaca ulang player_economy: ${readBackErr.message}`);
  }
  return created;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders(req) });
  }

  if (req.method !== "POST" && req.method !== "GET") {
    return jsonRes(req, 405, { ok: false, error: "Metode HTTP tidak diizinkan." });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonRes(req, 500, { ok: false, error: "Konfigurasi server Supabase belum lengkap." });
  }

  let uid: string;
  try {
    uid = await verifyFirebaseIdToken(req);
  } catch (err) {
    const msg = err instanceof Error ? err.message : "Token Firebase tidak valid.";
    return jsonRes(req, 401, { ok: false, error: `Autentikasi ditolak: ${msg}` });
  }

  const supabaseAdmin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  let body: Record<string, unknown> = {};
  if (req.method === "POST") {
    try {
      const parsed = await req.json();
      if (parsed && typeof parsed === "object") {
        body = parsed as Record<string, unknown>;
      }
    } catch {
      return jsonRes(req, 400, { ok: false, error: "Body JSON tidak valid." });
    }
  }

  const action = req.method === "GET" ? "state" : String(body.action || "work").toLowerCase();
  const initial = (body.initial && typeof body.initial === "object")
    ? (body.initial as Record<string, unknown>)
    : null;

  try {
    // 1) Pastikan baris player_economy ada (bootstrap 1x jika belum ada)
    const player = await ensurePlayerEconomy(supabaseAdmin, uid, initial);
    const utcDate = new Date().toISOString().slice(0, 10);

    // 2) Mode baca state pemain (energy, gold, skill, eco, shift UTC hari ini)
    if (action === "state") {
      const { data: shifts, error: shErr } = await supabaseAdmin
        .from("work_shifts")
        .select("id, workplace_id, utc_date, slot, prod_pct, actual_output, wage_paid_gold, created_at")
        .eq("firebase_uid", uid)
        .eq("utc_date", utcDate)
        .order("slot", { ascending: true });

      if (shErr) {
        return jsonRes(req, 500, { ok: false, error: `Gagal membaca riwayat shift: ${shErr.message}` });
      }
      return jsonRes(req, 200, {
        ok: true,
        utc_date: utcDate,
        player,
        shifts_today: shifts || [],
      });
    }

    // 3) Mode eksekusi Produksi Hand Working (memanggil RPC production_shift via service_role)
    if (action === "produce" || action === "production") {
      const workplaceId = typeof body.workplaceId === "string"
        ? body.workplaceId.trim()
        : (typeof body.workplace_id === "string" ? body.workplace_id.trim() : "");

      if (!workplaceId || !/^[a-zA-Z0-9_-]{1,128}$/.test(workplaceId)) {
        return jsonRes(req, 400, { ok: false, error: "workplaceId tidak valid." });
      }

      const rawWorkplaceType = typeof body.workplaceType === "string"
        ? body.workplaceType.trim().toLowerCase()
        : (typeof body.workplace_type === "string" ? body.workplace_type.trim().toLowerCase() : "");

      if (rawWorkplaceType && !/^[a-z0-9_]{1,40}$/.test(rawWorkplaceType)) {
        return jsonRes(req, 400, { ok: false, error: "workplaceType tidak valid." });
      }

      const prodRpcParams: Record<string, unknown> = {
        p_firebase_uid: uid,
        p_workplace_id: workplaceId,
      };
      if (rawWorkplaceType) {
        prodRpcParams.p_workplace_type = rawWorkplaceType;
      }

      const { data: result, error: rpcErr } = await supabaseAdmin.rpc("production_shift", prodRpcParams);

      if (rpcErr) {
        return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Transaksi produksi ditolak." });
      }

      return jsonRes(req, 200, { ok: true, result });
    }

    // 3b) Mode Pasar Region (service_role RPC — UID selalu dari token Firebase terverifikasi)
    if (action === "region_list") {
      const regionId = typeof body.regionId === "string" ? body.regionId.trim().toLowerCase() : "";
      const priceGold = Number(body.priceGold);
      if (!regionId || !/^[a-z0-9_-]{1,64}$/.test(regionId)) {
        return jsonRes(req, 400, { ok: false, error: "regionId tidak valid." });
      }
      if (!Number.isFinite(priceGold) || priceGold <= 0 || priceGold > 10000000) {
        return jsonRes(req, 400, { ok: false, error: "Harga listing tidak valid." });
      }
      const { data: result, error: rpcErr } = await supabaseAdmin.rpc("list_region_for_sale", {
        p_firebase_uid: uid,
        p_region_id: regionId,
        p_price_gold: Math.round(priceGold * 100) / 100,
      });
      if (rpcErr) {
        return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Gagal memasang listing region." });
      }
      return jsonRes(req, 200, { ok: true, result });
    }

    if (action === "region_cancel") {
      const regionId = typeof body.regionId === "string" ? body.regionId.trim().toLowerCase() : "";
      if (!regionId || !/^[a-z0-9_-]{1,64}$/.test(regionId)) {
        return jsonRes(req, 400, { ok: false, error: "regionId tidak valid." });
      }
      const { data: result, error: rpcErr } = await supabaseAdmin.rpc("cancel_region_listing", {
        p_firebase_uid: uid,
        p_region_id: regionId,
      });
      if (rpcErr) {
        return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Gagal membatalkan listing region." });
      }
      return jsonRes(req, 200, { ok: true, result });
    }

    if (action === "region_buy") {
      const regionId = typeof body.regionId === "string" ? body.regionId.trim().toLowerCase() : "";
      const buyerName = typeof body.buyerName === "string" ? body.buyerName.trim().slice(0, 64) : "Player";
      const buyerCountryCode = typeof body.buyerCountryCode === "string"
        ? body.buyerCountryCode.trim().toUpperCase()
        : "";
      const buyerCountryName = typeof body.buyerCountryName === "string"
        ? body.buyerCountryName.trim().slice(0, 64)
        : buyerCountryCode;
      if (!regionId || !/^[a-z0-9_-]{1,64}$/.test(regionId)) {
        return jsonRes(req, 400, { ok: false, error: "regionId tidak valid." });
      }
      if (!/^[A-Z]{2,3}$/.test(buyerCountryCode)) {
        return jsonRes(req, 400, { ok: false, error: "Kode negara pembeli tidak valid." });
      }
      const { data: result, error: rpcErr } = await supabaseAdmin.rpc("buy_region_listing", {
        p_buyer_firebase_uid: uid,
        p_buyer_name: buyerName || "Player",
        p_buyer_country_code: buyerCountryCode,
        p_buyer_country_name: buyerCountryName || buyerCountryCode,
        p_region_id: regionId,
      });
      if (rpcErr) {
        return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Pembelian region dibatalkan." });
      }
      return jsonRes(req, 200, { ok: true, result });
    }

    // 3c) Mode pasang War Safe (hanya Region Master, durasi 1-15 hari, sekali per masa penguasaan perang)
    if (action === "region_war_safe") {
      const regionId = typeof body.regionId === "string" ? body.regionId.trim().toLowerCase() : "";
      const rawDays = Number(body.durationDays);
      if (!regionId || !/^[a-z0-9_-]{1,64}$/.test(regionId)) {
        return jsonRes(req, 400, { ok: false, error: "regionId tidak valid." });
      }
      if (!Number.isInteger(rawDays) || rawDays < 1 || rawDays > 15) {
        return jsonRes(req, 400, { ok: false, error: "Durasi War Safe harus bilangan bulat 1 sampai 15 hari." });
      }
      const { data: result, error: rpcErr } = await supabaseAdmin.rpc("activate_region_war_safe", {
        p_firebase_uid: uid,
        p_region_id: regionId,
        p_duration_days: rawDays,
      });
      if (rpcErr) {
        return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Gagal memasang War Safe." });
      }
      return jsonRes(req, 200, { ok: true, result });
    }

    // 3d) Mode Organisasi Tahap 1 (UID selalu dari token Firebase terverifikasi)
    if (action === "org_state") {
      const { data: myMembership, error: mmErr } = await supabaseAdmin
        .from("organization_members")
        .select("firebase_uid, org_id, role, display_name, avatar_url, country_code, country_name, joined_at")
        .eq("firebase_uid", uid)
        .maybeSingle();

      if (mmErr) {
        return jsonRes(req, 400, { ok: false, error: mmErr.message || "Gagal membaca keanggotaan organisasi." });
      }

      const [{ data: allOrgs, error: orgsErr }, { data: allMemberRefs, error: refsErr }] = await Promise.all([
        supabaseAdmin
          .from("organizations")
          .select("id, name, org_type, recruitment, banner_url, gold_balance, country_code, country_name, leader_firebase_uid, created_at, updated_at")
          .order("created_at", { ascending: false }),
        supabaseAdmin
          .from("organization_members")
          .select("org_id"),
      ]);
      if (orgsErr) {
        return jsonRes(req, 400, { ok: false, error: orgsErr.message || "Gagal membaca daftar organisasi." });
      }
      if (refsErr) {
        return jsonRes(req, 400, { ok: false, error: refsErr.message || "Gagal menghitung jumlah anggota." });
      }

      const counts: Record<string, number> = {};
      (allMemberRefs || []).forEach((m: { org_id: string }) => {
        counts[m.org_id] = (counts[m.org_id] || 0) + 1;
      });
      const directory = (allOrgs || []).map((o: Record<string, unknown>) => ({
        ...o,
        member_count: counts[String(o.id)] || 0,
      }));

      if (!myMembership) {
        const { data: myPending } = await supabaseAdmin
          .from("organization_applicants")
          .select("id, org_id, status, created_at")
          .eq("firebase_uid", uid)
          .eq("status", "pending");

        return jsonRes(req, 200, {
          ok: true,
          my_membership: null,
          my_org: null,
          members: [],
          applicants: [],
          alerts: [],
          wars: [],
          regions: [],
          my_pending_applications: myPending || [],
          directory,
        });
      }

      const myOrgId = String(myMembership.org_id);
      const canManageApplicants = myMembership.role === "leader" || myMembership.role === "officer";

      const [
        { data: myOrg },
        { data: rawMembers },
        { data: alerts },
        { data: wars },
        { data: regions },
        applicantsRes,
      ] = await Promise.all([
        supabaseAdmin
          .from("organizations")
          .select("id, name, org_type, recruitment, banner_url, gold_balance, country_code, country_name, leader_firebase_uid, created_at, updated_at")
          .eq("id", myOrgId)
          .single(),
        supabaseAdmin
          .from("organization_members")
          .select("firebase_uid, org_id, role, display_name, avatar_url, country_code, country_name, joined_at")
          .eq("org_id", myOrgId)
          .order("joined_at", { ascending: true }),
        supabaseAdmin
          .from("organization_alerts")
          .select("id, org_id, event_type, message, actor_name, target_name, created_at")
          .eq("org_id", myOrgId)
          .order("created_at", { ascending: false })
          .limit(60),
        supabaseAdmin
          .from("organization_wars")
          .select("id, org_id, opener_org_name, target_region_id, target_region_name, status, attacker_country_code, attacker_country_name, defender_country_code, defender_country_name, started_by_name, cost_gold, fake_war_count, started_at, ends_at, ended_at, attacker_damage, defender_damage, winner_side, winner_country_code, winner_country_name, region_master_uid, region_master_name, is_fake_war, settled_at, created_at")
          .eq("org_id", myOrgId)
          .order("created_at", { ascending: false }),
        supabaseAdmin
          .from("organization_regions")
          .select("region_id, org_id, conquered_at")
          .eq("org_id", myOrgId)
          .order("conquered_at", { ascending: false }),
        canManageApplicants
          ? supabaseAdmin
              .from("organization_applicants")
              .select("id, org_id, firebase_uid, display_name, avatar_url, country_code, country_name, message, status, created_at")
              .eq("org_id", myOrgId)
              .eq("status", "pending")
              .order("created_at", { ascending: true })
          : Promise.resolve({ data: [], error: null }),
      ]);

      // Tutup otomatis perang aktif organisasi yang sudah melewati batas 24 jam
      let orgWars = wars || [];
      const expiredWar = orgWars.find(
        (w: Record<string, unknown>) =>
          w.status === "active" && w.ends_at && Date.parse(String(w.ends_at)) <= Date.now(),
      );
      if (expiredWar) {
        try {
          await supabaseAdmin.rpc("war_settle", { p_war_id: String(expiredWar.id) });
          const { data: refreshedWars } = await supabaseAdmin
            .from("organization_wars")
            .select("id, org_id, opener_org_name, target_region_id, target_region_name, status, attacker_country_code, attacker_country_name, defender_country_code, defender_country_name, started_by_name, cost_gold, fake_war_count, started_at, ends_at, ended_at, attacker_damage, defender_damage, winner_side, winner_country_code, winner_country_name, region_master_uid, region_master_name, is_fake_war, settled_at, created_at")
            .eq("org_id", myOrgId)
            .order("created_at", { ascending: false });
          if (refreshedWars) orgWars = refreshedWars;
        } catch {
          // Abaikan jika SQL Tahap 2 belum dijalankan
        }
      }

      // Ambil transaksi gold organisasi (tab Financial) jika tabel sudah tersedia
      let orgTxs: Record<string, unknown>[] = [];
      try {
        const { data: txRows } = await supabaseAdmin
          .from("organization_transactions")
          .select("id, org_id, tx_type, war_id, player_name, medal_tier, amount_gold, note, created_at")
          .eq("org_id", myOrgId)
          .order("created_at", { ascending: false })
          .limit(60);
        orgTxs = txRows || [];
      } catch {
        orgTxs = [];
      }

      // Ambil energy live tiap anggota dari public.player_economy (tanpa membocorkan saldo gold pribadi)
      const memberUids = (rawMembers || []).map((m: { firebase_uid: string }) => m.firebase_uid);
      const energyMap: Record<string, number> = {};
      if (memberUids.length > 0) {
        const { data: econRows } = await supabaseAdmin
          .from("player_economy")
          .select("firebase_uid, energy")
          .in("firebase_uid", memberUids);
        (econRows || []).forEach((r: { firebase_uid: string; energy: number }) => {
          energyMap[r.firebase_uid] = Number(r.energy ?? 0);
        });
      }

      const roleRank: Record<string, number> = { leader: 0, officer: 1, member: 2 };
      const members = (rawMembers || [])
        .map((m: Record<string, unknown>) => ({
          ...m,
          energy: energyMap[String(m.firebase_uid)] ?? 0,
        }))
        .sort((a: Record<string, unknown>, b: Record<string, unknown>) => {
          return (roleRank[String(a.role)] ?? 9) - (roleRank[String(b.role)] ?? 9);
        });

      // Perkaya data region dengan nama & negara dari public.region_masters
      const regionIds = (regions || []).map((r: { region_id: string }) => r.region_id);
      let enrichedRegions: Record<string, unknown>[] = [];
      if (regionIds.length > 0) {
        const { data: regDetails } = await supabaseAdmin
          .from("region_masters")
          .select("region_id, region_name, country_code, country_name, image_url, is_capital")
          .in("region_id", regionIds);
        const rmMap: Record<string, Record<string, unknown>> = {};
        (regDetails || []).forEach((rd: Record<string, unknown>) => {
          rmMap[String(rd.region_id)] = rd;
        });
        enrichedRegions = (regions || []).map((r: Record<string, unknown>) => ({
          ...r,
          ...(rmMap[String(r.region_id)] || {}),
        }));
      }

      return jsonRes(req, 200, {
        ok: true,
        my_membership: myMembership,
        my_org: myOrg || null,
        my_gold: Number(player.gold ?? 0),
        members,
        applicants: applicantsRes.data || [],
        alerts: alerts || [],
        wars: orgWars,
        transactions: orgTxs,
        regions: enrichedRegions,
        my_pending_applications: [],
        directory,
      });
    }

    if (action === "org_create") {
      const name = typeof body.name === "string" ? body.name.trim() : "";
      const orgType = typeof body.orgType === "string" ? body.orgType.trim().toLowerCase() : "";
      const recruitment = typeof body.recruitment === "string" ? body.recruitment.trim().toLowerCase() : "open";
      const displayName = typeof body.displayName === "string" ? body.displayName.trim().slice(0, 64) : "Player";
      const avatarUrl = typeof body.avatarUrl === "string" ? body.avatarUrl.trim().slice(0, 500) : "";
      const countryCode = typeof body.countryCode === "string" ? body.countryCode.trim().toUpperCase() : "ID";
      const countryName = typeof body.countryName === "string" ? body.countryName.trim().slice(0, 64) : "Indonesia";
      if (name.length < 3 || name.length > 64) {
        return jsonRes(req, 400, { ok: false, error: "Nama organisasi harus 3 sampai 64 karakter." });
      }
      if (orgType !== "war_damage" && orgType !== "productivity") {
        return jsonRes(req, 400, { ok: false, error: "Tipe organisasi tidak valid." });
      }
      if (recruitment !== "open" && recruitment !== "closed") {
        return jsonRes(req, 400, { ok: false, error: "Status rekrutmen tidak valid." });
      }
      const { data: result, error: rpcErr } = await supabaseAdmin.rpc("org_create", {
        p_firebase_uid: uid,
        p_name: name,
        p_org_type: orgType,
        p_recruitment: recruitment,
        p_display_name: displayName || "Player",
        p_avatar_url: avatarUrl && /^https?:\/\//i.test(avatarUrl) ? avatarUrl : null,
        p_country_code: /^[A-Z]{2,3}$/.test(countryCode) ? countryCode : "ID",
        p_country_name: countryName || "Indonesia",
      });
      if (rpcErr) return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Gagal membuat organisasi." });
      return jsonRes(req, 200, { ok: true, result });
    }

    if (action === "org_apply") {
      const orgId = typeof body.orgId === "string" ? body.orgId.trim().toLowerCase() : "";
      const displayName = typeof body.displayName === "string" ? body.displayName.trim().slice(0, 64) : "Player";
      const avatarUrl = typeof body.avatarUrl === "string" ? body.avatarUrl.trim().slice(0, 500) : "";
      const countryCode = typeof body.countryCode === "string" ? body.countryCode.trim().toUpperCase() : "ID";
      const countryName = typeof body.countryName === "string" ? body.countryName.trim().slice(0, 64) : "Indonesia";
      const message = typeof body.message === "string" ? body.message.trim().slice(0, 200) : "";
      if (!orgId || !/^[a-z0-9_-]{3,80}$/.test(orgId)) {
        return jsonRes(req, 400, { ok: false, error: "ID organisasi tidak valid." });
      }
      const { data: result, error: rpcErr } = await supabaseAdmin.rpc("org_apply", {
        p_firebase_uid: uid,
        p_org_id: orgId,
        p_display_name: displayName || "Player",
        p_avatar_url: avatarUrl && /^https?:\/\//i.test(avatarUrl) ? avatarUrl : null,
        p_country_code: /^[A-Z]{2,3}$/.test(countryCode) ? countryCode : "ID",
        p_country_name: countryName || "Indonesia",
        p_message: message,
      });
      if (rpcErr) return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Gagal mengirim lamaran." });
      return jsonRes(req, 200, { ok: true, result });
    }

    if (action === "org_decide_applicant") {
      const applicantId = typeof body.applicantId === "string" ? body.applicantId.trim() : "";
      const decision = typeof body.decision === "string" ? body.decision.trim().toLowerCase() : "";
      if (!applicantId || (decision !== "accept" && decision !== "reject")) {
        return jsonRes(req, 400, { ok: false, error: "Data keputusan lamaran tidak valid." });
      }
      const { data: result, error: rpcErr } = await supabaseAdmin.rpc("org_decide_applicant", {
        p_actor_uid: uid,
        p_applicant_id: applicantId,
        p_decision: decision,
      });
      if (rpcErr) return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Gagal memproses lamaran." });
      return jsonRes(req, 200, { ok: true, result });
    }

    if (action === "org_change_role") {
      const targetUid = typeof body.targetUid === "string" ? body.targetUid.trim() : "";
      const newRole = typeof body.newRole === "string" ? body.newRole.trim().toLowerCase() : "";
      if (!targetUid || !/^[a-zA-Z0-9_-]{1,128}$/.test(targetUid)) {
        return jsonRes(req, 400, { ok: false, error: "Target anggota tidak valid." });
      }
      if (newRole !== "leader" && newRole !== "officer" && newRole !== "member") {
        return jsonRes(req, 400, { ok: false, error: "Pangkat tidak valid." });
      }
      const { data: result, error: rpcErr } = await supabaseAdmin.rpc("org_change_member_role", {
        p_actor_uid: uid,
        p_target_uid: targetUid,
        p_new_role: newRole,
      });
      if (rpcErr) return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Gagal mengubah pangkat anggota." });
      return jsonRes(req, 200, { ok: true, result });
    }

    if (action === "org_kick") {
      const targetUid = typeof body.targetUid === "string" ? body.targetUid.trim() : "";
      if (!targetUid || !/^[a-zA-Z0-9_-]{1,128}$/.test(targetUid)) {
        return jsonRes(req, 400, { ok: false, error: "Target anggota tidak valid." });
      }
      const { data: result, error: rpcErr } = await supabaseAdmin.rpc("org_kick_member", {
        p_actor_uid: uid,
        p_target_uid: targetUid,
      });
      if (rpcErr) return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Gagal mengeluarkan anggota." });
      return jsonRes(req, 200, { ok: true, result });
    }

    if (action === "org_leave") {
      const { data: result, error: rpcErr } = await supabaseAdmin.rpc("org_leave", {
        p_firebase_uid: uid,
      });
      if (rpcErr) return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Gagal keluar dari organisasi." });
      return jsonRes(req, 200, { ok: true, result });
    }

    if (action === "org_update_settings") {
      const name = typeof body.name === "string" ? body.name.trim() : "";
      const orgType = typeof body.orgType === "string" ? body.orgType.trim().toLowerCase() : "";
      const recruitment = typeof body.recruitment === "string" ? body.recruitment.trim().toLowerCase() : "";
      if (name.length < 3 || name.length > 64) {
        return jsonRes(req, 400, { ok: false, error: "Nama organisasi harus 3 sampai 64 karakter." });
      }
      if (orgType !== "war_damage" && orgType !== "productivity") {
        return jsonRes(req, 400, { ok: false, error: "Tipe organisasi tidak valid." });
      }
      if (recruitment !== "open" && recruitment !== "closed") {
        return jsonRes(req, 400, { ok: false, error: "Status rekrutmen tidak valid." });
      }
      const { data: result, error: rpcErr } = await supabaseAdmin.rpc("org_update_settings", {
        p_actor_uid: uid,
        p_name: name,
        p_org_type: orgType,
        p_recruitment: recruitment,
      });
      if (rpcErr) return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Gagal memperbarui pengaturan organisasi." });
      return jsonRes(req, 200, { ok: true, result });
    }

    // 3e) Mode Organisasi Tahap 2: Start War & Arena Perang
    if (action === "war_targets") {
      const { data: myMem } = await supabaseAdmin
        .from("organization_members")
        .select("firebase_uid, org_id, role")
        .eq("firebase_uid", uid)
        .maybeSingle();

      if (!myMem) {
        return jsonRes(req, 400, { ok: false, error: "Anda belum tergabung dalam organisasi." });
      }
      if (myMem.role !== "leader" && myMem.role !== "officer") {
        return jsonRes(req, 403, { ok: false, error: "Hanya Leader dan Officer yang dapat memulai perang." });
      }

      const [{ data: myOrg }, { data: leaderRow }, { data: allRegions }, { data: warSafeRows }, { data: activeWars }, { data: last5Wars }] =
        await Promise.all([
          supabaseAdmin.from("organizations").select("id, name, country_code, country_name").eq("id", myMem.org_id).single(),
          supabaseAdmin.from("organization_members").select("country_code, country_name").eq("org_id", myMem.org_id).eq("role", "leader").maybeSingle(),
          supabaseAdmin.from("region_masters").select("region_id, region_name, country_code, country_name, is_capital, image_url").eq("is_capital", false),
          supabaseAdmin.from("region_war_safe").select("region_id, active_until"),
          supabaseAdmin.from("organization_wars").select("id, org_id, target_region_id, status").eq("status", "active"),
          supabaseAdmin.from("organization_wars").select("is_fake_war, settled_at, ended_at, created_at").eq("org_id", myMem.org_id).in("status", ["won", "lost", "draw"]).order("settled_at", { ascending: false }).limit(5),
        ]);

      const attackerCode = String(leaderRow?.country_code || myOrg?.country_code || "ID").toUpperCase();
      const attackerName = String(leaderRow?.country_name || myOrg?.country_name || attackerCode);
      const nowMs = Date.now();
      const safeSet = new Set(
        (warSafeRows || [])
          .filter((ws: { active_until?: string | null }) => ws.active_until && Date.parse(ws.active_until) > nowMs)
          .map((ws: { region_id: string }) => ws.region_id),
      );
      const activeRegSet = new Set(
        (activeWars || [])
          .map((w: { target_region_id?: string | null }) => String(w.target_region_id || ""))
          .filter(Boolean),
      );
      const hasActiveOrgWar = (activeWars || []).some((w: { org_id: string }) => w.org_id === myMem.org_id);
      const fakeWarCount = (last5Wars || []).filter((w: { is_fake_war?: boolean }) => w.is_fake_war === true).length;
      const costGold = 7 + (7 * fakeWarCount);

      const eligibleRegions = (allRegions || []).filter((r: { region_id: string; country_code: string; is_capital: boolean }) => {
        if (r.is_capital) return false;
        if (String(r.country_code || "").toUpperCase() === attackerCode) return false;
        if (safeSet.has(r.region_id)) return false;
        if (activeRegSet.has(r.region_id)) return false;
        return true;
      });

      return jsonRes(req, 200, {
        ok: true,
        attacker_country_code: attackerCode,
        attacker_country_name: attackerName,
        my_gold: Number(player.gold ?? 0),
        cost_gold: costGold,
        fake_war_count: fakeWarCount,
        has_active_org_war: hasActiveOrgWar,
        regions: eligibleRegions,
      });
    }

    if (action === "war_start") {
      const targetRegionId = typeof body.targetRegionId === "string" ? body.targetRegionId.trim().toLowerCase() : "";
      const actorName = typeof body.actorName === "string" ? body.actorName.trim().slice(0, 64) : "Player";
      if (!targetRegionId || !/^[a-z0-9_-]{1,64}$/.test(targetRegionId)) {
        return jsonRes(req, 400, { ok: false, error: "Region target tidak valid." });
      }
      const { data: result, error: rpcErr } = await supabaseAdmin.rpc("war_start", {
        p_actor_uid: uid,
        p_target_region_id: targetRegionId,
        p_actor_name: actorName || "Player",
      });
      if (rpcErr) return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Gagal memulai perang." });
      return jsonRes(req, 200, { ok: true, result });
    }

    if (action === "war_state") {
      const warId = typeof body.warId === "string" ? body.warId.trim() : "";
      if (!warId || !/^[a-zA-Z0-9_-]{3,80}$/.test(warId)) {
        return jsonRes(req, 400, { ok: false, error: "ID perang tidak valid." });
      }

      let { data: warRow, error: wErr } = await supabaseAdmin
        .from("organization_wars")
        .select("id, org_id, opener_org_name, target_region_id, target_region_name, status, attacker_country_code, attacker_country_name, defender_country_code, defender_country_name, started_by_uid, started_by_name, cost_gold, fake_war_count, started_at, ends_at, ended_at, attacker_damage, defender_damage, winner_side, winner_country_code, winner_country_name, region_master_uid, region_master_name, is_fake_war, settled_at, created_at")
        .eq("id", warId)
        .maybeSingle();
      if (wErr || !warRow) {
        return jsonRes(req, 404, { ok: false, error: "Data perang tidak ditemukan." });
      }

      if (warRow.status === "active" && warRow.ends_at && Date.parse(String(warRow.ends_at)) <= Date.now()) {
        await supabaseAdmin.rpc("war_settle", { p_war_id: warId });
        const { data: refreshed } = await supabaseAdmin
          .from("organization_wars")
          .select("id, org_id, opener_org_name, target_region_id, target_region_name, status, attacker_country_code, attacker_country_name, defender_country_code, defender_country_name, started_by_uid, started_by_name, cost_gold, fake_war_count, started_at, ends_at, ended_at, attacker_damage, defender_damage, winner_side, winner_country_code, winner_country_name, region_master_uid, region_master_name, is_fake_war, settled_at, created_at")
          .eq("id", warId)
          .single();
        if (refreshed) warRow = refreshed;
      }

      const [{ data: participants }, { data: wfRow }, { data: myMem }, { data: milRank }] = await Promise.all([
        supabaseAdmin
          .from("war_player_stats")
          .select("war_id, firebase_uid, side, display_name, avatar_url, country_code, country_name, org_id, org_name, hits, total_damage, last_org_bonus, last_military_bonus, last_hit_at, medal_highest, medals_earned, gold_reward, gold_paid, org_gold_reward, settled")
          .eq("war_id", warId)
          .order("total_damage", { ascending: false }),
        supabaseAdmin.from("war_fund").select("balance_gold").eq("id", "global").maybeSingle(),
        supabaseAdmin.from("organization_members").select("org_id, role").eq("firebase_uid", uid).maybeSingle(),
        supabaseAdmin.rpc("war_calc_military_rank", { p_firebase_uid: uid }),
      ]);

      let orgMeta: { name?: string; org_type?: string } | null = null;
      if (myMem?.org_id) {
        const { data: orgRow } = await supabaseAdmin
          .from("organizations")
          .select("name, org_type")
          .eq("id", myMem.org_id)
          .maybeSingle();
        orgMeta = orgRow || null;
      }
      const orgBonus = orgMeta?.org_type === "war_damage" ? 1.05 : 1.0;

      return jsonRes(req, 200, {
        ok: true,
        war: warRow,
        participants: participants || [],
        war_fund_gold: Number(wfRow?.balance_gold ?? 0),
        player_preview: {
          energy: Number(player.energy ?? 0),
          gold: Number(player.gold ?? 0),
          energy_cost: 5,
          weapon_min: 20,
          weapon_max: 45,
          weapon_name: "Tangan Kosong (Infanteri Dasar)",
          org_id: myMem?.org_id || null,
          org_name: orgMeta?.name || null,
          org_type: orgMeta?.org_type || null,
          org_bonus: orgBonus,
          military_rank: String((milRank as { rank_name?: string } | null)?.rank_name || "Recruit"),
          military_bonus_pct: Number((milRank as { bonus_pct?: number } | null)?.bonus_pct ?? 0),
          military_bonus: Number((milRank as { multiplier?: number } | null)?.multiplier ?? 1),
        },
      });
    }

    if (action === "war_attack") {
      const warId = typeof body.warId === "string" ? body.warId.trim() : "";
      const displayName = typeof body.displayName === "string" ? body.displayName.trim().slice(0, 64) : "Player";
      const avatarUrl = typeof body.avatarUrl === "string" ? body.avatarUrl.trim().slice(0, 500) : "";
      const rawCountryCode = typeof body.countryCode === "string" ? body.countryCode.trim().toUpperCase() : "";
      const rawCountryName = typeof body.countryName === "string" ? body.countryName.trim().slice(0, 64) : "";

      if (!warId || !/^[a-zA-Z0-9_-]{3,80}$/.test(warId)) {
        return jsonRes(req, 400, { ok: false, error: "ID perang tidak valid." });
      }
      if (!/^[A-Z]{2,3}$/.test(rawCountryCode)) {
        return jsonRes(req, 400, { ok: false, error: "Kewarganegaraan pemain tidak valid." });
      }

      // Jika pemain terdaftar di organisasi, gunakan kewarganegaraan tersimpan di server
      const { data: myMem } = await supabaseAdmin
        .from("organization_members")
        .select("country_code, country_name, display_name, avatar_url")
        .eq("firebase_uid", uid)
        .maybeSingle();

      const countryCode = myMem?.country_code ? String(myMem.country_code).toUpperCase() : rawCountryCode;
      const countryName = myMem?.country_name || rawCountryName || countryCode;
      const finalName = displayName || myMem?.display_name || "Player";
      const finalAvatar = (avatarUrl && /^https?:\/\//i.test(avatarUrl) ? avatarUrl : (myMem?.avatar_url || null));

      const { data: result, error: rpcErr } = await supabaseAdmin.rpc("war_attack", {
        p_war_id: warId,
        p_firebase_uid: uid,
        p_display_name: finalName,
        p_avatar_url: finalAvatar,
        p_country_code: countryCode,
        p_country_name: countryName,
      });
      if (rpcErr) return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Serangan gagal diproses." });
      return jsonRes(req, 200, { ok: true, result });
    }

    // 4) Mode eksekusi Kerja Gathering (memanggil RPC work_shift via service_role)
    const workplaceId = typeof body.workplaceId === "string"
      ? body.workplaceId.trim()
      : (typeof body.workplace_id === "string" ? body.workplace_id.trim() : "");

    if (!workplaceId || !/^[a-zA-Z0-9_-]{1,128}$/.test(workplaceId)) {
      return jsonRes(req, 400, { ok: false, error: "workplaceId tidak valid." });
    }

    const rawResourceType = typeof body.resourceType === "string"
      ? body.resourceType.trim().toLowerCase()
      : (typeof body.resource_type === "string" ? body.resource_type.trim().toLowerCase() : "");

    if (rawResourceType && !/^[a-z0-9_]{1,40}$/.test(rawResourceType)) {
      return jsonRes(req, 400, { ok: false, error: "resourceType tidak valid." });
    }

    const rpcParams: Record<string, unknown> = {
      p_firebase_uid: uid,
      p_workplace_id: workplaceId,
    };
    if (rawResourceType) {
      rpcParams.p_resource_type = rawResourceType;
    }

    const { data: result, error: rpcErr } = await supabaseAdmin.rpc("work_shift", rpcParams);

    if (rpcErr) {
      return jsonRes(req, 400, { ok: false, error: rpcErr.message || "Transaksi kerja ditolak." });
    }

    return jsonRes(req, 200, { ok: true, result });
  } catch (err) {
    const msg = err instanceof Error ? err.message : "Terjadi kesalahan pada server.";
    return jsonRes(req, 500, { ok: false, error: msg });
  }
});
