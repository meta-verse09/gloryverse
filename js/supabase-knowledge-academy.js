/**
 * Glory Verse — Supabase Knowledge Academy (Writing and Aesthetics) Production Client
 *
 * Hanya memakai URL publik dan publishable key Supabase (TIDAK ADA service_role key).
 * Pembacaan publik lewat REST API dengan policy SELECT-only.
 * Eksekusi tombol Kerja selalu melewati Edge Function `smooth-service` (action: "produce").
 *
 * Menggunakan RPC production_shift existing tanpa perubahan:
 *   - knowledge_academy (Learning Book): cotton_paper 0.5 + paper 1.2 -> 1 books
 *     (ref docs: Ink 0.5, Electricity 1.0, Water 0.3, 4.0 jam kerja, lisensi docs 100 uses;
 *      produk lain: Efficiency Book & Work Ethics Course sesuai documentation.html)
 */

import {
  SUPABASE_STATE_CONFIG,
  setCachedPlayerState,
} from "./player-state.js?v=2026-12-28-supabase-39";

export const KA_SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const KA_SUPABASE_IDS = Object.freeze({
  companyId: "comp_ka_test",
  ownerName: "Pemerintah Nusantara",
  ownerCountryCode: "ID",
  ownerCountryName: "Indonesia",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  workplaceType: "knowledge_academy",
  recipeId: "rec_knowledge_academy",
  licenseId: "lic_comp_ka_books",
  outputResource: "books",
  in1: "cotton_paper",
  in2: "paper",
  defaultRatios: Object.freeze({ cotton_paper: 0.5, paper: 1.2 }),
});

function restHeaders() {
  return {
    apikey: KA_SUPABASE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchTable(path) {
  const res = await fetch(`${KA_SUPABASE_CONFIG.URL}/rest/v1/${path}`, {
    method: "GET",
    headers: restHeaders(),
  });
  if (!res.ok) {
    let detail = `${res.status} ${res.statusText}`;
    try {
      const errJson = await res.json();
      if (errJson?.message) detail = errJson.message;
    } catch {}
    throw new Error(`Gagal membaca Supabase ${path.split("?")[0]}: ${detail}`);
  }
  return res.json();
}

export function resolveAcademyRegionId(regionName) {
  const norm = String(regionName || "").trim().toLowerCase();
  if (norm === "bandung" || norm === "reg_id_bandung") return KA_SUPABASE_IDS.regularRegionId;
  if (norm === "jakarta" || norm === "capital" || norm === "reg_id_capital") return KA_SUPABASE_IDS.capitalRegionId;
  return null;
}

export async function loadAcademySupabaseData() {
  const [compRows, wpRows, licRows, recRows, invRows] = await Promise.all([
    fetchTable(`companies?id=eq.${encodeURIComponent(KA_SUPABASE_IDS.companyId)}&select=id,name,balance_gold,active,updated_at`),
    fetchTable(`workplaces?company_id=eq.${encodeURIComponent(KA_SUPABASE_IDS.companyId)}&resource_type=eq.${encodeURIComponent(KA_SUPABASE_IDS.outputResource)}&select=id,company_id,region_id,resource_type,wage_per_hour,base_output,shift_hours,active`),
    fetchTable(`production_licenses?id=eq.${encodeURIComponent(KA_SUPABASE_IDS.licenseId)}&select=id,company_id,resource_type,quota_total,quota_remaining,active`),
    fetchTable(`production_recipes?id=eq.${encodeURIComponent(KA_SUPABASE_IDS.recipeId)}&select=id,workplace_type,input_resource,input_ratio,input2_resource,input2_ratio,output_resource,output_ratio`),
    fetchTable(`company_inventory?company_id=eq.${encodeURIComponent(KA_SUPABASE_IDS.companyId)}&select=company_id,resource_type,amount`),
  ]);

  const company = compRows && compRows[0]
    ? {
        id: compRows[0].id,
        name: compRows[0].name,
        balanceGold: Number(compRows[0].balance_gold ?? 0),
        active: compRows[0].active === true,
        updatedAt: compRows[0].updated_at || null,
      }
    : null;

  const workplaces = (wpRows || []).map((wp) => ({
    id: wp.id,
    companyId: wp.company_id,
    regionId: wp.region_id,
    resourceType: wp.resource_type,
    baseOutput: Number(wp.base_output ?? 10),
    hourlyWageGold: Number(wp.wage_per_hour ?? 0),
    shiftHours: Number(wp.shift_hours ?? 4),
    active: wp.active === true,
  }));

  const license = licRows && licRows[0]
    ? {
        id: licRows[0].id,
        companyId: licRows[0].company_id,
        resourceType: licRows[0].resource_type,
        quotaTotal: Number(licRows[0].quota_total ?? 500),
        quotaRemaining: Number(licRows[0].quota_remaining ?? 0),
        active: licRows[0].active === true,
      }
    : null;

  const recipe = recRows && recRows[0]
    ? {
        id: recRows[0].id,
        workplaceType: recRows[0].workplace_type,
        inputResource: recRows[0].input_resource || KA_SUPABASE_IDS.in1,
        inputRatio: Number(recRows[0].input_ratio ?? KA_SUPABASE_IDS.defaultRatios.cotton_paper),
        input2Resource: recRows[0].input2_resource || KA_SUPABASE_IDS.in2,
        input2Ratio: Number(recRows[0].input2_ratio ?? KA_SUPABASE_IDS.defaultRatios.paper),
        outputResource: recRows[0].output_resource || KA_SUPABASE_IDS.outputResource,
        outputRatio: Number(recRows[0].output_ratio ?? 1),
      }
    : {
        id: KA_SUPABASE_IDS.recipeId,
        workplaceType: KA_SUPABASE_IDS.workplaceType,
        inputResource: KA_SUPABASE_IDS.in1,
        inputRatio: KA_SUPABASE_IDS.defaultRatios.cotton_paper,
        input2Resource: KA_SUPABASE_IDS.in2,
        input2Ratio: KA_SUPABASE_IDS.defaultRatios.paper,
        outputResource: KA_SUPABASE_IDS.outputResource,
        outputRatio: 1,
      };

  const inventory = { cotton_paper: 0, paper: 0, ink: 0, books: 0 };
  (invRows || []).forEach((row) => {
    inventory[row.resource_type] = Number(row.amount ?? 0);
  });

  const seeded = Boolean(company && workplaces.length > 0 && license);

  return {
    seeded,
    company,
    workplaces,
    license,
    recipe,
    inventory,
  };
}

export async function executeAcademyWorkShift(firebaseUser, workplaceId) {
  if (!firebaseUser) {
    throw new Error("Silakan login Google terlebih dahulu.");
  }
  if (!workplaceId) {
    throw new Error("Cabang/workplace Knowledge Academy tidak valid untuk wilayah ini.");
  }

  const idToken = await firebaseUser.getIdToken();
  const res = await fetch(KA_SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      apikey: KA_SUPABASE_CONFIG.PUBLISHABLE_KEY,
      Authorization: `Bearer ${KA_SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
      "x-firebase-token": idToken,
    },
    body: JSON.stringify({
      action: "produce",
      workplace_id: workplaceId,
      workplace_type: KA_SUPABASE_IDS.workplaceType,
    }),
  });

  let payload = null;
  try {
    payload = await res.json();
  } catch {
    payload = null;
  }

  if (!res.ok || !payload || payload.ok === false) {
    const errMsg = payload?.error || payload?.message || `HTTP ${res.status} saat menjalankan shift Knowledge Academy.`;
    throw new Error(errMsg);
  }

  if (payload.state) {
    setCachedPlayerState(payload.state, firebaseUser.uid || null);
  }

  return payload;
}
