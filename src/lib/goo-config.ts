import { normalizeVillageKey } from '@/lib/farmer-profile-match';

export interface VillageProvinceRef {
  name?: string | null;
  province?: string | null;
}

const CANONICAL_PROVINCE_TO_GOO: Record<string, string> = {
  'Preah Vihear': 'SROV MITAPHEAP SANGKROS SATPREY SRAYANG KOH KER',
  'Stung Treng': 'KROM PHALIT SROUV TRAYONG PREAK MEAS CHORK CHEY',
  Ratanakiri: 'CHEYMONGKOL WILDLIFE FRIENDLY RICE',
  Mondolkiri: 'IBIS RICE SRAE PREAH SAMAKI',
};

export function normalizeCanonicalProvince(raw?: string | null): string | null {
  const clean = String(raw ?? '').trim().toLowerCase().replace(/\s+/g, ' ');
  if (!clean) return null;
  if (clean === 'preah vihear') return 'Preah Vihear';
  if (clean === 'stung treng') return 'Stung Treng';
  if (clean === 'ratanakiri' || clean === 'ratanakkiri') return 'Ratanakiri';
  if (clean === 'mondolkiri' || clean === 'mondulkiri') return 'Mondolkiri';
  return null;
}

export function getGooNameForProvince(province?: string | null): string {
  const canonical = normalizeCanonicalProvince(province);
  return canonical ? CANONICAL_PROVINCE_TO_GOO[canonical] || '' : '';
}

function getSingleProvinceFromAssigned(assignedProvinces?: string | null): string | null {
  const raw = String(assignedProvinces ?? '').trim();
  if (!raw || raw.toLowerCase() === 'na' || raw.toLowerCase() === 'all') return null;

  const uniqueProvinces = Array.from(
    new Set(
      raw
        .split(',')
        .map((part) => normalizeCanonicalProvince(part))
        .filter((p): p is string => Boolean(p))
    )
  );

  return uniqueProvinces.length === 1 ? uniqueProvinces[0] : null;
}

function findProvinceForVillageName(
  villageName?: string | null,
  villages: VillageProvinceRef[] = []
): string | null {
  const key = normalizeVillageKey(villageName);
  if (!key) return null;

  // Check if the string itself is a province name (e.g. transport loadingLocation = "Preah Vihear")
  const directProvince = normalizeCanonicalProvince(villageName);
  if (directProvince) return directProvince;

  const match = villages.find((v) => normalizeVillageKey(v.name) === key);
  if (match?.province) {
    return normalizeCanonicalProvince(match.province);
  }
  return null;
}

export interface ResolveGooParams {
  villageNames?: Array<string | null | undefined>;
  villages?: VillageProvinceRef[];
  creatorAssignedProvinces?: string | null;
  currentUserAssignedProvinces?: string | null;
}

/**
 * Resolves the Group of Operators (GoO) name automatically from:
 * 1. The record's village(s) mapped against the master Village province list
 * 2. The record creator's single assigned province
 * 3. The logged-in user's single assigned province
 */
export function resolveGooName({
  villageNames = [],
  villages = [],
  creatorAssignedProvinces,
  currentUserAssignedProvinces,
}: ResolveGooParams): string {
  // 1. Resolve from record village(s)
  for (const vName of villageNames) {
    const prov = findProvinceForVillageName(vName, villages);
    if (prov) {
      return CANONICAL_PROVINCE_TO_GOO[prov] || '';
    }
  }

  // 2. Resolve from record creator's single assigned province
  const creatorProvince = getSingleProvinceFromAssigned(creatorAssignedProvinces);
  if (creatorProvince) {
    return CANONICAL_PROVINCE_TO_GOO[creatorProvince] || '';
  }

  // 3. Fallback to current logged-in user's single assigned province
  const userProvince = getSingleProvinceFromAssigned(currentUserAssignedProvinces);
  if (userProvince) {
    return CANONICAL_PROVINCE_TO_GOO[userProvince] || '';
  }

  return '';
}
