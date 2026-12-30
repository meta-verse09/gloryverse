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
