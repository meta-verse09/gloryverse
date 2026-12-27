/**
 * Glory Verse — Supabase Glass Factory (Hand Working, 2 Produk Terpisah) Client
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
 * Dua produk terpisah di satu company (comp_gf_test):
 *   - glass_factory_window: 0.4 sand + 1.2 wood -> 1 house_window
 *   - glass_factory_panel:  0.2 sand            -> 1 glass_panel
 */

import {
  SUPABASE_STATE_CONFIG,
  setCachedPlayerState,
} from "./player-state.js?v=2026-12-27-supabase-8";

export const GF_SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const GF_SUPABASE_IDS = Object.freeze({
  companyId: "comp_gf_test",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  inputResource: "sand",
  input2Resource: "wood",
  products: Object.freeze({
    window: Object.freeze({
      key: "window",
      workplaceType: "glass_factory_window",
      recipeId: "rec_glass_factory_window",
      licenseId: "lic_comp_gf_test_house_window",
      outputResource: "house_window",
      label: "House Window",
      capitalWorkplaceId: "comp_gf_test_reg_id_capital_gf_window_1",
      regularWorkplaceId: "comp_gf_test_reg_id_bandung_gf_window_1",
    }),
    panel: Object.freeze({
      key: "panel",
      workplaceType: "glass_factory_panel",
      recipeId: "rec_glass_factory_panel",
      licenseId: "lic_comp_gf_test_glass_panel",
      outputResource: "glass_panel",
      label: "Glass Panel",
      capitalWorkplaceId: "comp_gf_test_reg_id_capital_gf_panel_1",
      regularWorkplaceId: "comp_gf_test_reg_id_bandung_gf_panel_1",
    }),
  }),
});

function restHeaders() {
  return {
    apikey: GF_SUPABASE_CONFIG.PUBLISHABLE_KEY,
    Accept: "application/json",
  };
}

async function fetchTable(path) {
  const res = await fetch(`${GF_SUPABASE_CONFIG.URL}/rest/v1/${path}`, {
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
 * Baca data publik Glass Factory dari Supabase (anon SELECT).
 * Membaca stok sand, wood, inventaris house_window & glass_panel,
 * kedua resep, kedua kuota licence, saldo company, dan 4 workplace.
 */
export async function loadSupabasePublicGlassFactoryState() {
  const readErrors = [];
  const safeFetch = async (label, path) => {
    try {
      return await fetchTable(path);
    } catch (err) {
      readErrors.push({ path: label, message: err instanceof Error ? err.message : String(err) });
      return [];
    }
  };

  const wCfg = GF_SUPABASE_IDS.products.window;
  const pCfg = GF_SUPABASE_IDS.products.panel;

  const [recipes, companies, licenses, inventories, workplaces] = await Promise.all([
    safeFetch(
      "production_recipes",
      `production_recipes?workplace_type=in.(${wCfg.workplaceType},${pCfg.workplaceType})&select=*`
    ),
    safeFetch("companies", `companies?id=eq.${GF_SUPABASE_IDS.companyId}&select=*`),
    safeFetch(
      "production_licenses",
      `production_licenses?company_id=eq.${GF_SUPABASE_IDS.companyId}&resource_type=in.(${wCfg.outputResource},${pCfg.outputResource})&select=*`
    ),
    safeFetch(
      "company_inventory",
      `company_inventory?company_id=eq.${GF_SUPABASE_IDS.companyId}&resource_type=in.(${GF_SUPABASE_IDS.inputResource},${GF_SUPABASE_IDS.input2Resource},${wCfg.outputResource},${pCfg.outputResource})&select=*`
    ),
    safeFetch(
      "workplaces",
      `workplaces?company_id=eq.${GF_SUPABASE_IDS.companyId}&resource_type=in.(${wCfg.outputResource},${pCfg.outputResource})&select=*`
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

  const windowRecipe = mapRecipe(
    recipes.find((r) => r.workplace_type === wCfg.workplaceType && r.output_resource === wCfg.outputResource),
    { inputRatio: 0.4 }
  );
  const panelRecipe = mapRecipe(
    recipes.find((r) => r.workplace_type === pCfg.workplaceType && r.output_resource === pCfg.outputResource),
    { inputRatio: 0.2 }
  );
  const windowLicense = mapLicense(licenses.find((l) => l.resource_type === wCfg.outputResource));
  const panelLicense = mapLicense(licenses.find((l) => l.resource_type === pCfg.outputResource));

  const windowCapWp = findWp(wCfg.outputResource, GF_SUPABASE_IDS.capitalRegionId);
  const windowRegWp = findWp(wCfg.outputResource, GF_SUPABASE_IDS.regularRegionId);
  const panelCapWp = findWp(pCfg.outputResource, GF_SUPABASE_IDS.capitalRegionId);
  const panelRegWp = findWp(pCfg.outputResource, GF_SUPABASE_IDS.regularRegionId);

  const seeded = !!(company && windowRecipe && panelRecipe && windowLicense && panelLicense && windowCapWp && panelCapWp);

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
      sand: findInv(GF_SUPABASE_IDS.inputResource),
      wood: findInv(GF_SUPABASE_IDS.input2Resource),
      house_window: findInv(wCfg.outputResource),
      glass_panel: findInv(pCfg.outputResource),
    },
    products: {
      window: {
        key: "window",
        label: wCfg.label,
        workplaceType: wCfg.workplaceType,
        outputResource: wCfg.outputResource,
        recipe: windowRecipe,
        license: windowLicense,
        regions: {
          capital: {
            region: { id: GF_SUPABASE_IDS.capitalRegionId, name: "Jakarta (Capital)", isCapital: true },
            workplace: windowCapWp,
          },
          region: {
            region: { id: GF_SUPABASE_IDS.regularRegionId, name: "Bandung (Region Biasa)", isCapital: false },
            workplace: windowRegWp,
          },
        },
      },
      panel: {
        key: "panel",
        label: pCfg.label,
        workplaceType: pCfg.workplaceType,
        outputResource: pCfg.outputResource,
        recipe: panelRecipe,
        license: panelLicense,
        regions: {
          capital: {
            region: { id: GF_SUPABASE_IDS.capitalRegionId, name: "Jakarta (Capital)", isCapital: true },
            workplace: panelCapWp,
          },
          region: {
            region: { id: GF_SUPABASE_IDS.regularRegionId, name: "Bandung (Region Biasa)", isCapital: false },
            workplace: panelRegWp,
          },
        },
      },
    },
  };
}

/**
 * Jalankan transaksi produksi atomik Glass Factory melalui Edge Function smooth-service.
 * Memanggil RPC production_shift dengan workplaceType sesuai produk (glass_factory_window / glass_factory_panel).
 */
export async function executeSupabaseGlassFactoryProductionShift(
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
    res = await fetch(GF_SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: GF_SUPABASE_CONFIG.PUBLISHABLE_KEY,
        Authorization: `Bearer ${GF_SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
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
    input2Resource: r.input2_resource || null,
    input2Ratio: r.input2_ratio !== null && r.input2_ratio !== undefined ? Number(r.input2_ratio) : 0,
    input2Used: Number(r.bahan2_terpakai ?? 0),
    input2RemainingAfter: r.sisa_bahan2 !== null && r.sisa_bahan2 !== undefined ? Number(r.sisa_bahan2) : null,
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
