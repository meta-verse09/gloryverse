/**
 * Glory Verse — Organisasi Tahap 2: Client Helper Perang & Arena
 *
 * - Memakai ulang SUPABASE_STATE_CONFIG dari player-state.js.
 * - Semua operasi tulis dan perhitungan damage/biaya/settlement berjalan
 *   di server (Edge Function smooth-service + RPC service_role).
 * - Saat pengunjung belum login, data arena publik tetap dibaca langsung
 *   dari Supabase REST API (tanpa data contoh/palsu).
 */

import { SUPABASE_STATE_CONFIG } from "./player-state.js";

// Referensi tabel medali dari war.html & rasio gold organisasi (gold ÷ 6) dari documentation.html
export const MEDAL_TIERS = [
  { tier: "Private",    damage: 20000,   gold: 6,  orgGold: 1.00 },
  { tier: "Corporal",   damage: 40000,   gold: 10, orgGold: 1.67 },
  { tier: "Sergeant",   damage: 90000,   gold: 13, orgGold: 2.17 },
  { tier: "Lieutenant", damage: 150000,  gold: 20, orgGold: 3.33 },
  { tier: "Captain",    damage: 300000,  gold: 36, orgGold: 6.00 },
  { tier: "Major",      damage: 600000,  gold: 45, orgGold: 7.50 },
  { tier: "Colonel",    damage: 1000000, gold: 68, orgGold: 11.33 },
  { tier: "General",    damage: 1500000, gold: 86, orgGold: 14.33 },
];

export const WAR_FAKE_THRESHOLD = 450000;
export const WAR_BASE_COST_GOLD = 7;

export function formatUtcDateTime(iso) {
  if (!iso) return "-";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "-";
  return d.toISOString().replace("T", " ").slice(0, 16) + " UTC";
}

export function formatCountdown(endsAtIso) {
  if (!endsAtIso) return "00:00:00";
  const diffMs = Math.max(0, Date.parse(endsAtIso) - Date.now());
  const totalSec = Math.floor(diffMs / 1000);
  const hh = String(Math.floor(totalSec / 3600)).padStart(2, "0");
  const mm = String(Math.floor((totalSec % 3600) / 60)).padStart(2, "0");
  const ss = String(totalSec % 60).padStart(2, "0");
  return `${hh}:${mm}:${ss}`;
}

export function formatWarStatusLabel(status) {
  if (status === "active") return "BERLANGSUNG";
  if (status === "won") return "MENANG";
  if (status === "lost") return "KALAH";
  if (status === "draw") return "SERI";
  if (status === "cancelled") return "DIBATALKAN";
  return String(status || "-").toUpperCase();
}

function restHeaders() {
  return {
    apikey: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchPublic(path) {
  const res = await fetch(`${SUPABASE_STATE_CONFIG.URL}/rest/v1/${path}`, {
    method: "GET",
    headers: restHeaders(),
  });
  if (!res.ok) {
    let detail = `HTTP ${res.status} ${res.statusText}`;
    try {
      const errJson = await res.json();
      if (errJson?.message) detail = `${detail} — ${errJson.message}`;
    } catch {}
    throw new Error(detail);
  }
  return res.json();
}

export async function fetchPublicWarState(warId) {
  const encId = encodeURIComponent(warId);
  const [warRows, participants, wfRows] = await Promise.all([
    fetchPublic(
      `organization_wars?id=eq.${encId}&select=id,org_id,opener_org_name,target_region_id,target_region_name,status,attacker_country_code,attacker_country_name,defender_country_code,defender_country_name,started_by_uid,started_by_name,cost_gold,fake_war_count,started_at,ends_at,ended_at,attacker_damage,defender_damage,winner_side,winner_country_code,winner_country_name,region_master_uid,region_master_name,is_fake_war,settled_at,created_at`,
    ),
    fetchPublic(
      `war_player_stats?war_id=eq.${encId}&select=war_id,firebase_uid,side,display_name,avatar_url,country_code,country_name,org_id,org_name,hits,total_damage,last_org_bonus,last_military_bonus,last_hit_at,medal_highest,medals_earned,gold_reward,gold_paid,org_gold_reward,settled&order=total_damage.desc`,
    ).catch(() => []),
    fetchPublic("war_fund?id=eq.global&select=balance_gold").catch(() => []),
  ]);

  const war = Array.isArray(warRows) && warRows.length > 0 ? warRows[0] : null;
  if (!war) {
    throw new Error("Data perang tidak ditemukan.");
  }
  return {
    ok: true,
    source: "rest",
    war,
    participants: Array.isArray(participants) ? participants : [],
    war_fund_gold: Array.isArray(wfRows) && wfRows[0] ? Number(wfRows[0].balance_gold || 0) : 0,
    player_preview: null,
  };
}

async function callWarEdge(firebaseUser, payload) {
  if (!firebaseUser) {
    throw new Error("Silakan login terlebih dahulu.");
  }
  const idToken = await firebaseUser.getIdToken();
  const res = await fetch(SUPABASE_STATE_CONFIG.EDGE_URL, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      apikey: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
      Authorization: `Bearer ${SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY}`,
      "x-firebase-token": idToken,
    },
    body: JSON.stringify(payload),
  });
  let data = null;
  try {
    data = await res.json();
  } catch {
    throw new Error(`Respons server tidak valid (HTTP ${res.status}).`);
  }
  if (!res.ok || !data || data.ok !== true) {
    throw new Error(data?.error || `Permintaan perang ditolak (HTTP ${res.status}).`);
  }
  return data;
}

export async function fetchWarTargets(firebaseUser) {
  return callWarEdge(firebaseUser, { action: "war_targets" });
}

export async function startWar(firebaseUser, { targetRegionId, actorName }) {
  const data = await callWarEdge(firebaseUser, {
    action: "war_start",
    targetRegionId,
    actorName,
  });
  return data.result;
}

export async function fetchWarState(firebaseUser, warId) {
  return callWarEdge(firebaseUser, { action: "war_state", warId });
}

export async function attackInWar(firebaseUser, { warId, profile }) {
  const data = await callWarEdge(firebaseUser, {
    action: "war_attack",
    warId,
    displayName: profile?.displayName || firebaseUser.displayName || "Player",
    avatarUrl: profile?.avatarUrl || firebaseUser.photoURL || "",
    countryCode: profile?.countryCode || "ID",
    countryName: profile?.countryName || "Indonesia",
  });
  return data.result;
}
