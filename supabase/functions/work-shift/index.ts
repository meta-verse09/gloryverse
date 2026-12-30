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
