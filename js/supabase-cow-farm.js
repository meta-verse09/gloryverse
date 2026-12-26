/**
 * Glory Verse — Supabase Cow Farm (Hand Working, Dual Output) Client
 *
 * Hanya memakai URL publik dan publishable key Supabase (TIDAK ADA service_role key).
 * Pembacaan publik (production_recipes, companies, production_licenses, company_inventory, workplaces)
 * lewat REST API dengan policy SELECT-only.
 * Pembacaan player_economy dilakukan lewat js/player-state.js (satu sumber bersama).
 * Eksekusi tombol Kerja selalu melewati Edge Function `smooth-service` (action: "produce") dengan:
 *   - apikey: publishable key Supabase
 *   - Authorization: Bearer <publishable key Supabase>
 *   - x-firebase-token: <Firebase ID token pemain>
 */

import {
  SUPABASE_STATE_CONFIG,
  setCachedPlayerState,
} from "./player-state.js?v=2026-12-27-supabase-4";

export const CF_SUPABASE_CONFIG = Object.freeze({
  URL: SUPABASE_STATE_CONFIG.URL,
  PUBLISHABLE_KEY: SUPABASE_STATE_CONFIG.PUBLISHABLE_KEY,
  EDGE_WORK_SHIFT_URL: SUPABASE_STATE_CONFIG.EDGE_URL,
});

export const CF_SUPABASE_IDS = Object.freeze({
  companyId: "comp_cf_test",
  workplaceType: "cow_farm",
  capitalRegionId: "reg_id_capital",
  regularRegionId: "reg_id_bandung",
  capitalWorkplaceId: "comp_cf_test_reg_id_capital_cow_farm_1",
  regularWorkplaceId: "comp_cf_test_reg_id_bandung_cow_farm_1",
  licenseId: "lic_comp_cf_test_raw_milk",
  recipeId: "rec_cow_farm_raw_milk",
  inputResource: "corn_flour",
  outputResource: "raw_milk",
  output2Resource: "leather",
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

/**
 * Baca data publik Cow Farm dari Supabase (anon SELECT).
 * Stok bahan (corn_flour), inventaris utama (raw_milk), dan inventaris kedua (leather)
 * dibaca dari company_inventory, resep dari production_recipes, dan kuota dari production_licenses.
 */
export async function loadSupabasePublicCowFarmState() {
  const readErrors = [];
  const safeFetch = async (label, path) => {
    try {
      return await fetchTable(path);
    } catch (err) {
      readErrors.push({ path: label, message: err instanceof Error ? err.message : String(err) });
      return [];
    }
  };

  const [recipes, companies, licenses, inventories, workplaces] = await Promise.all([
    safeFetch(
      "production_recipes",
      `production_recipes?workplace_type=eq.${CF_SUPABASE_IDS.workplaceType}&output_resource=eq.${CF_SUPABASE_IDS.outputResource}&select=*`
    ),
    safeFetch("companies", `companies?id=eq.${CF_SUPABASE_IDS.companyId}&select=*`),
    safeFetch(
      "production_licenses",
      `production_licenses?company_id=eq.${CF_SUPABASE_IDS.companyId}&resource_type=eq.${CF_SUPABASE_IDS.outputResource}&select=*`
    ),
    safeFetch(
      "company_inventory",
      `company_inventory?company_id=eq.${CF_SUPABASE_IDS.companyId}&resource_type=in.(${CF_SUPABASE_IDS.inputResource},${CF_SUPABASE_IDS.outputResource},${CF_SUPABASE_IDS.output2Resource})&select=*`
    ),
    safeFetch(
      "workplaces",
      `workplaces?company_id=eq.${CF_SUPABASE_IDS.companyId}&resource_type=eq.${CF_SUPABASE_IDS.outputResource}&select=*`
    ),
  ]);

  const byRegion = (arr, regionId) => arr.find((r) => r.region_id === regionId) || null;
  const recipe = recipes[0] || null;
  const company = companies[0] || null;
  const license = licenses[0] || null;
  const inputInv = inventories.find((r) => r.resource_type === CF_SUPABASE_IDS.inputResource) || null;
  const outputInv = inventories.find((r) => r.resource_type === CF_SUPABASE_IDS.outputResource) || null;
  const output2Inv = inventories.find((r) => r.resource_type === CF_SUPABASE_IDS.output2Resource) || null;
  const capWp = byRegion(workplaces, CF_SUPABASE_IDS.capitalRegionId);
  const regWp = byRegion(workplaces, CF_SUPABASE_IDS.regularRegionId);

  const seeded = !!(recipe && company && license && capWp);

  return {
    seeded,
    readErrors,
    recipe: recipe
      ? {
          id: recipe.id,
          workplaceType: recipe.workplace_type,
          inputResource: recipe.input_resource,
          inputRatio: Number(recipe.input_ratio ?? 1),
          outputResource: recipe.output_resource,
          outputRatio: Number(recipe.output_ratio ?? 1),
          output2Resource: recipe.output2_resource || CF_SUPABASE_IDS.output2Resource,
          output2Ratio: recipe.output2_ratio !== null && recipe.output2_ratio !== undefined
            ? Number(recipe.output2_ratio)
            : 0.2,
        }
      : null,
    company: company
      ? {
          id: company.id,
          name: company.name,
          balanceGold: Number(company.balance_gold ?? 0),
          active: company.active === true,
        }
      : null,
    license: license
      ? {
          id: license.id,
          companyId: license.company_id,
          resourceType: license.resource_type,
          quotaTotal: Number(license.quota_total ?? 500),
          quotaRemaining: Number(license.quota_remaining ?? 0),
          active: license.active === true,
        }
      : null,
    inputInventory: inputInv
      ? {
          companyId: inputInv.company_id,
          resourceType: inputInv.resource_type,
          quantity: Number(inputInv.amount ?? 0),
        }
      : null,
    outputInventory: outputInv
      ? {
          companyId: outputInv.company_id,
          resourceType: outputInv.resource_type,
          quantity: Number(outputInv.amount ?? 0),
        }
      : null,
    output2Inventory: output2Inv
      ? {
          companyId: output2Inv.company_id,
          resourceType: output2Inv.resource_type,
          quantity: Number(output2Inv.amount ?? 0),
        }
      : null,
    regions: {
      capital: {
        region: { id: CF_SUPABASE_IDS.capitalRegionId, name: "Jakarta (Capital)", isCapital: true },
        workplace: capWp
          ? {
              id: capWp.id,
              companyId: capWp.company_id,
              regionId: capWp.region_id,
              resourceType: capWp.resource_type,
              baseOutput: Number(capWp.base_output ?? 10),
              hourlyWageGold: Number(capWp.wage_per_hour ?? 0),
              shiftHours: Number(capWp.shift_hours ?? 4),
              active: capWp.active === true,
            }
          : null,
      },
      region: {
        region: { id: CF_SUPABASE_IDS.regularRegionId, name: "Bandung (Region Biasa)", isCapital: false },
        workplace: regWp
          ? {
              id: regWp.id,
              companyId: regWp.company_id,
              regionId: regWp.region_id,
              resourceType: regWp.resource_type,
              baseOutput: Number(regWp.base_output ?? 10),
              hourlyWageGold: Number(regWp.wage_per_hour ?? 0),
              shiftHours: Number(regWp.shift_hours ?? 4),
              active: regWp.active === true,
            }
          : null,
      },
    },
  };
}

/**
 * Jalankan transaksi produksi atomik Cow Farm melalui Edge Function smooth-service (RPC production_shift).
 */
export async function executeSupabaseCowFarmProductionShift(firebaseUser, workplaceId, initialProfile) {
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
    res = await fetch(CF_SUPABASE_CONFIG.EDGE_WORK_SHIFT_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: CF_SUPABASE_CONFIG.PUBLISHABLE_KEY,
        Authorization: `Bearer ${CF_SUPABASE_CONFIG.PUBLISHABLE_KEY}`,
        "x-firebase-token": idToken,
      },
      body: JSON.stringify({
        action: "produce",
        workplaceId,
        workplaceType: CF_SUPABASE_IDS.workplaceType,
        workplace_type: CF_SUPABASE_IDS.workplaceType,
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
    inputRatio: Number(r.input_ratio ?? 1),
    outputRatio: Number(r.output_ratio ?? 1),
    output2Resource: r.output2_resource || null,
    output2Ratio: r.output2_ratio !== null && r.output2_ratio !== undefined ? Number(r.output2_ratio) : 0,
    output2Amount: Number(r.hasil_output2 ?? 0),
    output2InventoryAfter: r.inventaris_output2_sesudah !== null && r.inventaris_output2_sesudah !== undefined
      ? Number(r.inventaris_output2_sesudah)
      : null,
    prodPct: Number(r.prod),
    formulaOutput: Number(r.formula_output),
    actualOutput: Number(r.hasil),
    inputUsed: Number(r.bahan_terpakai ?? r.hasil),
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
