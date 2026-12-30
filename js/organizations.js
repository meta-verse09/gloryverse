/**
 * Glory Verse — Organisasi Tahap 1 Client Helper
 *
 * - Memakai ulang SUPABASE_STATE_CONFIG dari player-state.js.
 * - Semua operasi tulis dan pembacaan energy anggota melewati Edge Function
 *   `smooth-service` dengan Firebase ID token (`x-firebase-token`).
 * - Saat pengunjung belum login, daftar organisasi tetap dibaca langsung dari
 *   Supabase REST API (tanpa data contoh/palsu).
 */

import { SUPABASE_STATE_CONFIG } from "./player-state.js";

export const DEFAULT_ORG_BANNER_URL = "/assets/org-banner-default.jpg";

export function getOrgBannerUrl(org) {
  const raw = String(org?.banner_url || "").trim();
  if (raw && (raw.startsWith("/assets/") || /^https?:\/\//i.test(raw))) {
    return raw;
  }
  return DEFAULT_ORG_BANNER_URL;
}

export function formatOrgType(orgType) {
  return orgType === "war_damage" ? "War Damage" : "Productivity";
}

export function formatRecruitment(recruitment) {
  return recruitment === "closed" ? "Closed" : "Open";
}

export function formatRoleLabel(role) {
  if (role === "leader") return "Leader";
  if (role === "officer") return "Officer";
  return "Member";
}

export function formatUtcDateTime(iso) {
  if (!iso) return "-";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "-";
  return d.toISOString().replace("T", " ").slice(0, 16) + " UTC";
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

export async function fetchPublicOrganizationsDirectory() {
  const [orgs, members] = await Promise.all([
    fetchPublic("organizations?select=id,name,org_type,recruitment,banner_url,gold_balance,country_code,country_name,created_at&order=created_at.desc"),
    fetchPublic("organization_members?select=org_id"),
  ]);
  const counts = {};
  if (Array.isArray(members)) {
    members.forEach((m) => {
      if (m && m.org_id) counts[m.org_id] = (counts[m.org_id] || 0) + 1;
    });
  }
  return (Array.isArray(orgs) ? orgs : []).map((o) => ({
    ...o,
    member_count: counts[o.id] || 0,
  }));
}

/**
 * Baca data publik organisasi lewat query terpisah ke Supabase REST API
 * (tanpa join relasi yang tidak ada dan tanpa menyentuh tabel workplaces).
 */
export async function fetchPublicOrgSnapshot(firebaseUid) {
  const [orgs, allMembers] = await Promise.all([
    fetchPublic("organizations?select=id,name,org_type,recruitment,banner_url,gold_balance,country_code,country_name,leader_firebase_uid,created_at,updated_at&order=created_at.desc"),
    fetchPublic("organization_members?select=firebase_uid,org_id,role,display_name,avatar_url,country_code,country_name,joined_at&order=joined_at.asc"),
  ]);

  const orgList = Array.isArray(orgs) ? orgs : [];
  const memberList = Array.isArray(allMembers) ? allMembers : [];
  const counts = {};
  memberList.forEach((m) => {
    if (m && m.org_id) counts[m.org_id] = (counts[m.org_id] || 0) + 1;
  });
  const directory = orgList.map((o) => ({
    ...o,
    member_count: counts[o.id] || 0,
  }));

  const myMembership = firebaseUid
    ? memberList.find((m) => m.firebase_uid === firebaseUid) || null
    : null;

  if (!myMembership) {
    return {
      ok: true,
      source: "rest",
      my_membership: null,
      my_org: null,
      members: [],
      applicants: [],
      alerts: [],
      wars: [],
      regions: [],
      my_pending_applications: [],
      directory,
    };
  }

  const orgId = myMembership.org_id;
  const myOrg = orgList.find((o) => o.id === orgId) || null;
  const roleRank = { leader: 0, officer: 1, member: 2 };
  const members = memberList
    .filter((m) => m.org_id === orgId)
    .map((m) => ({ ...m, energy: null }))
    .sort((a, b) => (roleRank[a.role] ?? 9) - (roleRank[b.role] ?? 9));

  const encOrg = encodeURIComponent(orgId);
  const [alerts, wars, rawRegions, transactions] = await Promise.all([
    fetchPublic(`organization_alerts?org_id=eq.${encOrg}&select=id,org_id,event_type,message,actor_name,target_name,created_at&order=created_at.desc&limit=60`).catch(() => []),
    fetchPublic(`organization_wars?org_id=eq.${encOrg}&select=id,org_id,opener_org_name,target_region_id,target_region_name,status,attacker_country_code,attacker_country_name,defender_country_code,defender_country_name,started_by_name,cost_gold,fake_war_count,started_at,ends_at,ended_at,attacker_damage,defender_damage,winner_side,winner_country_name,region_master_name,is_fake_war,settled_at,created_at&order=created_at.desc`).catch(() => []),
    fetchPublic(`organization_regions?org_id=eq.${encOrg}&select=region_id,org_id,conquered_at&order=conquered_at.desc`).catch(() => []),
    fetchPublic(`organization_transactions?org_id=eq.${encOrg}&select=id,org_id,tx_type,war_id,player_name,medal_tier,amount_gold,note,created_at&order=created_at.desc&limit=60`).catch(() => []),
  ]);

  let regions = Array.isArray(rawRegions) ? rawRegions : [];
  if (regions.length > 0) {
    const regionRows = await fetchPublic("region_masters?select=region_id,region_name,country_code,country_name,image_url,is_capital").catch(() => []);
    const rmMap = {};
    (Array.isArray(regionRows) ? regionRows : []).forEach((rd) => {
      if (rd && rd.region_id) rmMap[rd.region_id] = rd;
    });
    regions = regions.map((r) => ({ ...r, ...(rmMap[r.region_id] || {}) }));
  }

  return {
    ok: true,
    source: "rest",
    my_membership: myMembership,
    my_org: myOrg,
    members,
    applicants: [],
    alerts: Array.isArray(alerts) ? alerts : [],
    wars: Array.isArray(wars) ? wars : [],
    transactions: Array.isArray(transactions) ? transactions : [],
    regions,
    my_pending_applications: [],
    directory,
  };
}

async function callOrgEdge(firebaseUser, payload) {
  if (!firebaseUser) {
    throw new Error("Silakan login Google terlebih dahulu.");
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
    throw new Error(data?.error || `Permintaan organisasi ditolak (HTTP ${res.status}).`);
  }
  return data;
}

export async function fetchMyOrgState(firebaseUser) {
  return callOrgEdge(firebaseUser, { action: "org_state" });
}

export async function createOrganization(firebaseUser, { name, orgType, recruitment, profile }) {
  const data = await callOrgEdge(firebaseUser, {
    action: "org_create",
    name,
    orgType,
    recruitment,
    displayName: profile?.displayName || firebaseUser.displayName || "Player",
    avatarUrl: profile?.avatarUrl || firebaseUser.photoURL || "",
    countryCode: profile?.countryCode || "ID",
    countryName: profile?.countryName || "Indonesia",
  });
  return data.result;
}

export async function applyToOrganization(firebaseUser, { orgId, message, profile }) {
  const data = await callOrgEdge(firebaseUser, {
    action: "org_apply",
    orgId,
    message: message || "",
    displayName: profile?.displayName || firebaseUser.displayName || "Player",
    avatarUrl: profile?.avatarUrl || firebaseUser.photoURL || "",
    countryCode: profile?.countryCode || "ID",
    countryName: profile?.countryName || "Indonesia",
  });
  return data.result;
}

export async function decideOrganizationApplicant(firebaseUser, applicantId, decision) {
  const data = await callOrgEdge(firebaseUser, {
    action: "org_decide_applicant",
    applicantId,
    decision,
  });
  return data.result;
}

export async function changeOrganizationMemberRole(firebaseUser, targetUid, newRole) {
  const data = await callOrgEdge(firebaseUser, {
    action: "org_change_role",
    targetUid,
    newRole,
  });
  return data.result;
}

export async function kickOrganizationMember(firebaseUser, targetUid) {
  const data = await callOrgEdge(firebaseUser, {
    action: "org_kick",
    targetUid,
  });
  return data.result;
}

export async function leaveOrganization(firebaseUser) {
  const data = await callOrgEdge(firebaseUser, { action: "org_leave" });
  return data.result;
}

export async function updateOrganizationSettings(firebaseUser, { name, orgType, recruitment }) {
  const data = await callOrgEdge(firebaseUser, {
    action: "org_update_settings",
    name,
    orgType,
    recruitment,
  });
  return data.result;
}
