/**
 * Glory Verse — Supabase Clothes Factory (Writing and Aesthetics) Production Client
 *
 * Hanya memakai URL publik dan publishable key Supabase (TIDAK ADA service_role key).
 * Pembacaan publik lewat REST API dengan policy SELECT-only.
 * Eksekusi tombol Kerja selalu melewati Edge Function `smooth-service` (action: "produce").
 *
 * Menggunakan RPC production_shift existing tanpa perubahan:
 *   - clothes_factory: fabrics 0.25 -> 1 clothes
 *     (ref docs: Electricity 0.4, Water 0.4, 1.0 jam kerja, lisensi docs 200;
 *      grup lain memakai Leather & Polyester sesuai documentation.html)
 */

import {
  SUPABASE_STATE_CONFIG,
  setCachedPlayerState,
} from "./player-state.js?v=2026-12-28-supabase-39";

export const CF_SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const CF_SUPABASE_IDS = Object.freeze({
  companyId: "comp_cf_test",
  ownerName: "Pemerintah Nusantara",
  ownerCountryCode: "ID",
  ownerCountryName: "Indonesia",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  workplaceType: "clothes_factory",
  recipeId: "rec_clothes_factory",
  licenseId: "lic_comp_cf_clothes",
  outputResource: "clothes",
  in1: "fabrics",
  defaultRatios: Object.freeze({ fabrics: 0.25 }),
});

function restHeaders() {
  return {
    apikey: CF_SUPABASE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchTable(path) {
  const res = await fetch(`${CF_SUPABASE_CONFIG.URL}/rest/v1/${path}`, {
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

export function resolveClothesRegionId(regionName) {
  const norm = String(regionName || "").trim().toLowerCase();
  if (norm === "bandung" || norm === "reg_id_bandung") return CF_SUPABASE_IDS.regularRegionId;
  if (norm === "jakarta" || norm === "capital" || norm === "reg_id_capital") return CF_SUPABASE_IDS.capitalRegionId;
  return null;
}

export async function loadClothesSupabaseData() {
  const [compRows, wpRows, licRows, recRows, invRows] = await Promise.all([
    fetchTable(`companies?id=eq.${encodeURIComponent(CF_SUPABASE_IDS.companyId)}&select=id,name,balance_gold,active,updated_at`),
    fetchTable(`workplaces?company_id=eq.${encodeURIComponent(CF_SUPABASE_IDS.companyId)}&resource_type=eq.${encodeURIComponent(CF_SUPABASE_IDS.outputResource)}&select=id,company_id,region_id,resource_type,wage_per_hour,base_output,shift_hours,active`),
    fetchTable(`production_licenses?id=eq.${encodeURIComponent(CF_SUPABASE_IDS.licenseId)}&select=id,company_id,resource_type,quota_total,quota_remaining,active`),
    fetchTable(`production_recipes?id=eq.${encodeURIComponent(CF_SUPABASE_IDS.recipeId)}&select=id,workplace_type,input_resource,input_ratio,input2_resource,input2_ratio,output_resource,output_ratio`),
    fetchTable(`company_inventory?company_id=eq.${encodeURIComponent(CF_SUPABASE_IDS.companyId)}&select=company_id,resource_type,amount`),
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
        inputResource: recRows[0].input_resource || CF_SUPABASE_IDS.in1,
        inputRatio: Number(recRows[0].input_ratio ?? CF_SUPABASE_IDS.defaultRatios.fabrics),
        outputResource: recRows[0].output_resource || CF_SUPABASE_IDS.outputResource,
        outputRatio: Number(recRows[0].output_ratio ?? 1),
      }
    : {
        id: CF_SUPABASE_IDS.recipeId,
        workplaceType: CF_SUPABASE_IDS.workplaceType,
        inputResource: CF_SUPABASE_IDS.in1,
        inputRatio: CF_SUPABASE_IDS.defaultRatios.fabrics,
        outputResource: CF_SUPABASE_IDS.outputResource,
        outputRatio: 1,
      };

  const inventory = { fabrics: 0, leather: 0, polyester: 0, clothes: 0 };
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

export async function executeClothesWorkShift(firebaseUser, workplaceId) {
  if (!firebaseUser) {
    throw new Error("Silakan login Google terlebih dahulu.");
  }
  if (!workplaceId) {
    throw new Error("Cabang/workplace Clothes Factory tidak valid untuk wilayah ini.");
  }

  const idToken = await firebaseUser.getIdToken();
  const res = await fetch(CF_SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      apikey: CF_SUPABASE_CONFIG.PUBLISHABLE_KEY,
      Authorization: `Bearer ${CF_SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
      "x-firebase-token": idToken,
    },
    body: JSON.stringify({
      action: "produce",
      workplace_id: workplaceId,
      workplace_type: CF_SUPABASE_IDS.workplaceType,
    }),
  });

  let payload = null;
  try {
    payload = await res.json();
  } catch {
    payload = null;
  }

  if (!res.ok || !payload || payload.ok === false) {
    const errMsg = payload?.error || payload?.message || `HTTP ${res.status} saat menjalankan shift Clothes Factory.`;
    throw new Error(errMsg);
  }

  if (payload.state) {
    setCachedPlayerState(payload.state, firebaseUser.uid || null);
  }

  return payload;
}
