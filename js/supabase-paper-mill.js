/**
 * Glory Verse — Supabase Paper Mill (Hand Working, 2 Produk Terpisah) Client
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
 * Dua produk terpisah di satu company (comp_pm_test):
 *   - paper_mill_paper:        0.1 wood   -> 1 paper
 *   - paper_mill_cotton_paper: 1.0 cotton -> 1 cotton_paper
 */

import {
  SUPABASE_STATE_CONFIG,
  setCachedPlayerState,
} from "./player-state.js?v=2026-12-27-supabase-9";

export const PM_SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const PM_SUPABASE_IDS = Object.freeze({
  companyId: "comp_pm_test",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  products: Object.freeze({
    paper: Object.freeze({
      key: "paper",
      workplaceType: "paper_mill_paper",
      recipeId: "rec_paper_mill_paper",
      licenseId: "lic_comp_pm_test_paper",
      inputResource: "wood",
      outputResource: "paper",
      label: "Paper",
      inputLabel: "Wood",
      capitalWorkplaceId: "comp_pm_test_reg_id_capital_pm_paper_1",
      regularWorkplaceId: "comp_pm_test_reg_id_bandung_pm_paper_1",
    }),
    cottonPaper: Object.freeze({
      key: "cottonPaper",
      workplaceType: "paper_mill_cotton_paper",
      recipeId: "rec_paper_mill_cotton_paper",
      licenseId: "lic_comp_pm_test_cotton_paper",
      inputResource: "cotton",
      outputResource: "cotton_paper",
      label: "Cotton Paper",
      inputLabel: "Cotton",
      capitalWorkplaceId: "comp_pm_test_reg_id_capital_pm_cotton_paper_1",
      regularWorkplaceId: "comp_pm_test_reg_id_bandung_pm_cotton_paper_1",
    }),
  }),
});

function restHeaders() {
  return {
    apikey: PM_SUPABASE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchTable(path) {
  const res = await fetch(`${PM_SUPABASE_CONFIG.URL}/rest/v1/${path}`, {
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

function mapRecipe(rec, defaults) {
  if (!rec) return null;
  return {
    id: rec.id,
    workplaceType: rec.workplace_type,
    inputResource: rec.input_resource,
    inputRatio: Number(rec.input_ratio ?? defaults.inputRatio),
    input2Resource: rec.input2_resource || null,
    input2Ratio: rec.input2_ratio !== null && rec.input2_ratio !== undefined
      ? Number(rec.input2_ratio)
      : 0,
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
 * Baca data publik Paper Mill dari Supabase (anon SELECT).
 * Membaca stok wood & cotton, inventaris paper & cotton_paper,
 * kedua resep, kedua kuota licence, saldo company, dan 4 workplace.
 */
export async function loadSupabasePublicPaperMillState() {
  const readErrors = [];
  const safeFetch = async (label, path) => {
    try {
      return await fetchTable(path);
    } catch (err) {
      readErrors.push({ path: label, message: err instanceof Error ? err.message : String(err) });
      return [];
    }
  };

  const pCfg = PM_SUPABASE_IDS.products.paper;
  const cpCfg = PM_SUPABASE_IDS.products.cottonPaper;

  const [recipes, companies, licenses, inventories, workplaces] = await Promise.all([
    safeFetch(
      "production_recipes",
      `production_recipes?workplace_type=in.(${pCfg.workplaceType},${cpCfg.workplaceType})&select=*`
    ),
    safeFetch("companies", `companies?id=eq.${PM_SUPABASE_IDS.companyId}&select=*`),
    safeFetch(
      "production_licenses",
      `production_licenses?company_id=eq.${PM_SUPABASE_IDS.companyId}&resource_type=in.(${pCfg.outputResource},${cpCfg.outputResource})&select=*`
    ),
    safeFetch(
      "company_inventory",
      `company_inventory?company_id=eq.${PM_SUPABASE_IDS.companyId}&resource_type=in.(${pCfg.inputResource},${cpCfg.inputResource},${pCfg.outputResource},${cpCfg.outputResource})&select=*`
    ),
    safeFetch(
      "workplaces",
      `workplaces?company_id=eq.${PM_SUPABASE_IDS.companyId}&resource_type=in.(${pCfg.outputResource},${cpCfg.outputResource})&select=*`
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

  const paperRecipe = mapRecipe(
    recipes.find((r) => r.workplace_type === pCfg.workplaceType && r.output_resource === pCfg.outputResource),
    { inputRatio: 0.1 }
  );
  const cottonPaperRecipe = mapRecipe(
    recipes.find((r) => r.workplace_type === cpCfg.workplaceType && r.output_resource === cpCfg.outputResource),
    { inputRatio: 1 }
  );
  const paperLicense = mapLicense(licenses.find((l) => l.resource_type === pCfg.outputResource));
  const cottonPaperLicense = mapLicense(licenses.find((l) => l.resource_type === cpCfg.outputResource));

  const paperCapWp = findWp(pCfg.outputResource, PM_SUPABASE_IDS.capitalRegionId);
  const paperRegWp = findWp(pCfg.outputResource, PM_SUPABASE_IDS.regularRegionId);
  const cpCapWp = findWp(cpCfg.outputResource, PM_SUPABASE_IDS.capitalRegionId);
  const cpRegWp = findWp(cpCfg.outputResource, PM_SUPABASE_IDS.regularRegionId);

  const seeded = !!(company && paperRecipe && cottonPaperRecipe && paperLicense && cottonPaperLicense && paperCapWp && cpCapWp);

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
    inventories: {
      wood: findInv(pCfg.inputResource),
      cotton: findInv(cpCfg.inputResource),
      paper: findInv(pCfg.outputResource),
      cotton_paper: findInv(cpCfg.outputResource),
    },
    products: {
      paper: {
        key: "paper",
        label: pCfg.label,
        inputLabel: pCfg.inputLabel,
        inputResource: pCfg.inputResource,
        workplaceType: pCfg.workplaceType,
        outputResource: pCfg.outputResource,
        recipe: paperRecipe,
        license: paperLicense,
        regions: {
          capital: {
            region: { id: PM_SUPABASE_IDS.capitalRegionId, name: "Jakarta (Capital)", isCapital: true },
            workplace: paperCapWp,
          },
          region: {
            region: { id: PM_SUPABASE_IDS.regularRegionId, name: "Bandung (Region Biasa)", isCapital: false },
            workplace: paperRegWp,
          },
        },
      },
      cottonPaper: {
        key: "cottonPaper",
        label: cpCfg.label,
        inputLabel: cpCfg.inputLabel,
        inputResource: cpCfg.inputResource,
        workplaceType: cpCfg.workplaceType,
        outputResource: cpCfg.outputResource,
        recipe: cottonPaperRecipe,
        license: cottonPaperLicense,
        regions: {
          capital: {
            region: { id: PM_SUPABASE_IDS.capitalRegionId, name: "Jakarta (Capital)", isCapital: true },
            workplace: cpCapWp,
          },
          region: {
            region: { id: PM_SUPABASE_IDS.regularRegionId, name: "Bandung (Region Biasa)", isCapital: false },
            workplace: cpRegWp,
          },
        },
      },
    },
  };
}

/**
 * Jalankan transaksi produksi atomik Paper Mill melalui Edge Function smooth-service.
 * Memanggil RPC production_shift dengan workplaceType sesuai produk (paper_mill_paper / paper_mill_cotton_paper).
 */
export async function executeSupabasePaperMillProductionShift(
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
    res = await fetch(PM_SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: PM_SUPABASE_CONFIG.PUBLISHABLE_KEY,
        Authorization: `Bearer ${PM_SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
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
  const mapped = {
    shiftId: r.shift_id,
    shiftSlot: Number(r.slot),
    utcDate: r.utc_date,
    workplaceId: r.workplace_id,
    workplaceType: r.workplace_type,
    regionId: r.region_id,
    inputResource: r.input_resource,
    outputResource: r.output_resource,
    inputRatio: Number(r.input_ratio ?? 0),
    outputRatio: Number(r.output_ratio ?? 1),
    prodPct: Number(r.prod),
    formulaOutput: Number(r.formula_output),
    actualOutput: Number(r.hasil),
    inputUsed: Number(r.bahan_terpakai ?? 0),
    inputRemainingAfter: Number(r.sisa_bahan ?? r.stok_sesudah),
    wagePaidGold: Number(r.upah),
    stockBefore: Number(r.stok_sebelum),
    stockAfter: Number(r.stok_sesudah),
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
