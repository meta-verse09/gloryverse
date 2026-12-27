/**
 * Glory Verse — Supabase Laboratory (Engineering, 2 Produk) Production Client
 *
 * Hanya memakai URL publik dan publishable key Supabase (TIDAK ADA service_role key).
 * Pembacaan publik (production_recipes, companies, production_licenses, company_inventory, workplaces)
 * lewat REST API dengan policy SELECT-only.
 * Pembacaan player_economy dilakukan lewat js/player-state.js (satu sumber bersama).
 * Eksekusi tombol Kerja selalu melewati Edge Function `smooth-service` (action: "produce") dengan:
 *   - apikey: publishable key Supabase
 *   - Authorization: Bearer <publishable key Supabase>
 *   - x-firebase-token: <Firebase ID token pemain>
 *
 * Menggunakan RPC production_shift existing tanpa perubahan (2 bahan/produk, semua rasio <= 2):
 *   - laboratory_herbal_extract:    herbs 0.5, chemical_compounds 0.1 -> 1 herbal_extract
 *   - laboratory_vegetable_extract: vegetables 0.5, chemical_compounds 0.1 -> 1 vegetable_extract
 *   - Electricity 0.6 & Water 0.9 di documentation.html hanya referensi.
 */

import {
  SUPABASE_STATE_CONFIG,
  setCachedPlayerState,
} from "./player-state.js?v=2026-12-27-supabase-32";

export const LAB_SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const LAB_INPUT_RESOURCES = Object.freeze(["herbs", "vegetables", "chemical_compounds"]);

export const LAB_SUPABASE_IDS = Object.freeze({
  companyId: "comp_lab_test",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  products: Object.freeze({
    herbal: Object.freeze({
      key: "herbal",
      workplaceType: "laboratory_herbal_extract",
      recipeId: "rec_laboratory_herbal_extract",
      licenseId: "lic_comp_lab_test_herbal_extract",
      outputResource: "herbal_extract",
      primaryInput: "herbs",
      primaryLabel: "Herbs",
      label: "Herbal Extract",
      defaultRatios: Object.freeze({ herbs: 0.5, chemical_compounds: 0.1 }),
      capitalWorkplaceId: "comp_lab_test_reg_id_capital_herbal_extract_1",
      regularWorkplaceId: "comp_lab_test_reg_id_bandung_herbal_extract_1",
    }),
    vegetable: Object.freeze({
      key: "vegetable",
      workplaceType: "laboratory_vegetable_extract",
      recipeId: "rec_laboratory_vegetable_extract",
      licenseId: "lic_comp_lab_test_vegetable_extract",
      outputResource: "vegetable_extract",
      primaryInput: "vegetables",
      primaryLabel: "Vegetables",
      label: "Vegetable Extract",
      defaultRatios: Object.freeze({ vegetables: 0.5, chemical_compounds: 0.1 }),
      capitalWorkplaceId: "comp_lab_test_reg_id_capital_vegetable_extract_1",
      regularWorkplaceId: "comp_lab_test_reg_id_bandung_vegetable_extract_1",
    }),
  }),
});

function restHeaders() {
  return {
    apikey: LAB_SUPABASE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchTable(path) {
  const res = await fetch(`${LAB_SUPABASE_CONFIG.URL}/rest/v1/${path}`, {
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

function mapWorkplace(wp) {
  if (!wp) return null;
  return {
    id: wp.id,
    companyId: wp.company_id,
    regionId: wp.region_id,
    resourceType: wp.resource_type,
    baseOutput: Number(wp.base_output ?? 10),
    hourlyWageGold: Number(wp.wage_per_hour ?? 0),
    shiftHours: Number(wp.shift_hours ?? 4),
    active: wp.active === true,
  };
}

function mapRecipe(rec, defaultRatios) {
  if (!rec) return null;
  const inputs = [];
  const pushIn = (res, ratio) => {
    if (res && ratio !== null && ratio !== undefined && Number(ratio) > 0) {
      inputs.push({ resource: res, ratio: Number(ratio) });
    }
  };
  pushIn(rec.input_resource, rec.input_ratio);
  pushIn(rec.input2_resource, rec.input2_ratio);

  const ratios = { ...defaultRatios };
  inputs.forEach((it) => { ratios[it.resource] = it.ratio; });

  return {
    id: rec.id,
    workplaceType: rec.workplace_type,
    inputResource: rec.input_resource,
    inputRatio: Number(rec.input_ratio ?? 0),
    input2Resource: rec.input2_resource || null,
    input2Ratio: rec.input2_ratio !== null && rec.input2_ratio !== undefined ? Number(rec.input2_ratio) : 0,
    inputs,
    ratios,
    outputResource: rec.output_resource,
    outputRatio: Number(rec.output_ratio ?? 1),
  };
}

function mapLicense(lic) {
  if (!lic) return null;
  return {
    id: lic.id,
    companyId: lic.company_id,
    resourceType: lic.resource_type,
    quotaTotal: Number(lic.quota_total ?? 500),
    quotaRemaining: Number(lic.quota_remaining ?? 0),
    active: lic.active === true,
  };
}

/**
 * Baca data publik Laboratory dari Supabase (anon SELECT).
 * Membaca stok 3 bahan (herbs, vegetables, chemical_compounds), inventaris 2 produk, 2 resep, 2 licence, saldo company, dan 4 workplace.
 */
export async function loadSupabasePublicLaboratoryState() {
  const readErrors = [];
  const safeFetch = async (label, path) => {
    try {
      return await fetchTable(path);
    } catch (err) {
      readErrors.push({ path: label, message: err instanceof Error ? err.message : String(err) });
      return [];
    }
  };

  const cfgs = Object.values(LAB_SUPABASE_IDS.products);
  const wpTypes = cfgs.map((c) => c.workplaceType).join(",");
  const outputs = cfgs.map((c) => c.outputResource).join(",");
  const allRes = [...LAB_INPUT_RESOURCES, ...cfgs.map((c) => c.outputResource)].join(",");

  const [recipes, companies, licenses, inventories, workplaces] = await Promise.all([
    safeFetch("production_recipes", `production_recipes?workplace_type=in.(${wpTypes})&select=*`),
    safeFetch("companies", `companies?id=eq.${LAB_SUPABASE_IDS.companyId}&select=*`),
    safeFetch(
      "production_licenses",
      `production_licenses?company_id=eq.${LAB_SUPABASE_IDS.companyId}&resource_type=in.(${outputs})&select=*`
    ),
    safeFetch(
      "company_inventory",
      `company_inventory?company_id=eq.${LAB_SUPABASE_IDS.companyId}&resource_type=in.(${allRes})&select=*`
    ),
    safeFetch(
      "workplaces",
      `workplaces?company_id=eq.${LAB_SUPABASE_IDS.companyId}&resource_type=in.(${outputs})&select=*`
    ),
  ]);

  const company = companies[0] || null;
  const findInv = (resType) => {
    const row = inventories.find((r) => r.resource_type === resType);
    return row
      ? { companyId: row.company_id, resourceType: row.resource_type, quantity: Number(row.amount ?? 0) }
      : null;
  };
  const findWp = (resType, regionId) =>
    mapWorkplace(workplaces.find((w) => w.resource_type === resType && w.region_id === regionId) || null);

  const products = {};
  cfgs.forEach((cfg) => {
    const recipe = mapRecipe(
      recipes.find((r) => r.workplace_type === cfg.workplaceType && r.output_resource === cfg.outputResource),
      cfg.defaultRatios
    );
    const license = mapLicense(licenses.find((l) => l.resource_type === cfg.outputResource));
    products[cfg.key] = {
      key: cfg.key,
      label: cfg.label,
      workplaceType: cfg.workplaceType,
      outputResource: cfg.outputResource,
      recipe,
      license,
      regions: {
        capital: {
          region: { id: LAB_SUPABASE_IDS.capitalRegionId, name: "Jakarta (Capital)", isCapital: true },
          workplace: findWp(cfg.outputResource, LAB_SUPABASE_IDS.capitalRegionId),
        },
        region: {
          region: { id: LAB_SUPABASE_IDS.regularRegionId, name: "Bandung (Region Biasa)", isCapital: false },
          workplace: findWp(cfg.outputResource, LAB_SUPABASE_IDS.regularRegionId),
        },
      },
    };
  });

  const invMap = {};
  for (const res of [...LAB_INPUT_RESOURCES, ...cfgs.map((c) => c.outputResource)]) {
    invMap[res] = findInv(res);
  }

  const seeded = !!(
    company &&
    cfgs.every((c) => products[c.key].recipe && products[c.key].license && products[c.key].regions.capital.workplace)
  );

  return {
    seeded,
    readErrors,
    company: company
      ? {
          id: company.id,
          name: company.name,
          balanceGold: Number(company.balance_gold ?? 0),
          active: company.active === true,
        }
      : null,
    inventories: invMap,
    products,
  };
}

/**
 * Jalankan transaksi produksi atomik Laboratory melalui Edge Function smooth-service.
 * Memanggil RPC production_shift existing tanpa perubahan (2 bahan per produk).
 */
export async function executeSupabaseLaboratoryProductionShift(
  firebaseUser,
  workplaceId,
  workplaceType,
  initialProfile
) {
  if (!firebaseUser) {
    throw new Error("Silakan login Google terlebih dahulu.");
  }

  const initial = initialProfile
    ? {
        energy: Number(initialProfile.energy ?? 100),
        gold: Number(initialProfile.gold ?? 10),
        economic_score: Number(initialProfile.economic_score ?? 0),
        gathering_skill: Number(initialProfile.gathering_skill ?? 0),
      }
    : undefined;

  const idToken = await firebaseUser.getIdToken();
  let res;
  try {
    res = await fetch(LAB_SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: LAB_SUPABASE_CONFIG.PUBLISHABLE_KEY,
        Authorization: `Bearer ${LAB_SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
        "x-firebase-token": idToken,
      },
      body: JSON.stringify({
        action: "produce",
        workplaceId,
        workplaceType,
        workplace_type: workplaceType,
        initial,
      }),
    });
  } catch {
    throw new Error(
      "Edge Function smooth-service di Supabase belum bisa dihubungi (pastikan sudah di-deploy dan CORS aktif)."
    );
  }

  let data = null;
  try {
    data = await res.json();
  } catch {
    throw new Error(`Respons Edge Function tidak valid (HTTP ${res.status}).`);
  }

  if (!res.ok || !data || data.ok !== true) {
    throw new Error(data?.error || `Permintaan produksi ditolak oleh Supabase (HTTP ${res.status}).`);
  }

  const r = data.result;
  const inputsSummary = [];
  const pushRes = (resource, used, remaining) => {
    if (resource && remaining !== null && remaining !== undefined) {
      inputsSummary.push({ resource, used: Number(used ?? 0), remaining: Number(remaining) });
    }
  };
  pushRes(r.input_resource, r.bahan_terpakai, r.sisa_bahan ?? r.stok_sesudah);
  pushRes(r.input2_resource, r.bahan2_terpakai, r.sisa_bahan2);

  const mapped = {
    shiftId: r.shift_id,
    shiftSlot: Number(r.slot),
    utcDate: r.utc_date,
    workplaceId: r.workplace_id,
    workplaceType: r.workplace_type,
    regionId: r.region_id,
    outputResource: r.output_resource,
    outputRatio: Number(r.output_ratio ?? 1),
    prodPct: Number(r.prod),
    formulaOutput: Number(r.formula_output),
    actualOutput: Number(r.hasil),
    inputsSummary,
    wagePaidGold: Number(r.upah),
    quotaBefore: Number(r.kuota_sebelum),
    quotaAfter: Number(r.kuota_sesudah),
    companyBalanceAfter: Number(r.saldo_company_sesudah),
    outputInventoryAfter: Number(r.inventaris_sesudah),
    userAfter: {
      energy: Number(r.energy_sesudah),
      gold: Number(r.gold_sesudah),
      economic_score: Number(r.economic_score_sesudah),
      hand_working_skill: Number(r.hand_working_skill_sesudah ?? 0),
      shifts_worked_today: Number(r.slot),
      last_shift_utc_date: r.utc_date,
      last_shift_id: r.shift_id,
    },
  };

  setCachedPlayerState(
    {
      utcDate: mapped.utcDate,
      player: {
        energy: mapped.userAfter.energy,
        gold: mapped.userAfter.gold,
        economic_score: mapped.userAfter.economic_score,
      },
      shiftsWorkedToday: mapped.shiftSlot,
    },
    firebaseUser.uid
  );

  return mapped;
}
