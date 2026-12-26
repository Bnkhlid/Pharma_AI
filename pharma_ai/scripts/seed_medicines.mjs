import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { CORE_MEDICINES } from './medicines_egypt_data.mjs';
import { EXTRA_MEDICINES } from './medicines_egypt_extra.mjs';

const EGYPT_MEDICINES = [...CORE_MEDICINES, ...EXTRA_MEDICINES];

const hasArabicRegex = /[\u0600-\u06FF]/;
for (const m of EGYPT_MEDICINES) {
  const fields = [...(m.warningsAr || []), ...(m.contraindicationsAr || []), ...(m.sideEffectsAr || []), m.storageAr || ''];
  if (fields.some((s) => !hasArabicRegex.test(s) || String(s).includes('تنبيه دوائي:'))) {
    throw new Error(`Invalid Arabic safety translation on ${m.slug}`);
  }
  m.dataSourceAr ??= 'مرجع سريري للأدوية المتداولة في مصر (ملخص عام WHO / FDA / SmPC - للمعلومات فقط)';
}

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT_DIR = path.resolve(__dirname, '..');

function loadFirebaseWebConfig() {
  const optionsPath = path.join(ROOT_DIR, 'lib', 'firebase_options.dart');
  const content = fs.readFileSync(optionsPath, 'utf8');
  const webBlockMatch = content.match(
    /static const FirebaseOptions web = FirebaseOptions\(([\s\S]*?)\);/,
  );
  if (!webBlockMatch) {
    throw new Error('Could not parse FirebaseOptions.web from lib/firebase_options.dart');
  }
  const block = webBlockMatch[1];
  const apiKey = block.match(/apiKey:\s*'([^']+)'/)?.[1];
  const projectId = block.match(/projectId:\s*'([^']+)'/)?.[1];
  if (!apiKey || !projectId) {
    throw new Error('Missing apiKey or projectId in FirebaseOptions.web');
  }
  return { apiKey, projectId };
}

function toFirestoreValue(val) {
  if (val === null || val === undefined) {
    return { nullValue: null };
  }
  if (typeof val === 'boolean') {
    return { booleanValue: val };
  }
  if (typeof val === 'number') {
    return Number.isInteger(val)
      ? { integerValue: String(val) }
      : { doubleValue: val };
  }
  if (val instanceof Date) {
    return { timestampValue: val.toISOString() };
  }
  if (Array.isArray(val)) {
    return {
      arrayValue: {
        values: val.map((item) => toFirestoreValue(item)),
      },
    };
  }
  if (typeof val === 'object') {
    const fields = {};
    for (const [k, v] of Object.entries(val)) {
      if (v !== undefined) {
        fields[k] = toFirestoreValue(v);
      }
    }
    return { mapValue: { fields } };
  }
  return { stringValue: String(val) };
}

function fromFirestoreString(field) {
  return field?.stringValue ?? '';
}

async function signInWithEmailPassword(apiKey, email, password) {
  const res = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${encodeURIComponent(apiKey)}`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email,
        password,
        returnSecureToken: true,
      }),
    },
  );
  const data = await res.json();
  if (!res.ok) {
    const msg = data?.error?.message ?? `HTTP ${res.status}`;
    throw new Error(`Firebase signInWithPassword failed: ${msg}`);
  }
  return {
    idToken: data.idToken,
    uid: data.localId,
    email: data.email,
  };
}

async function listAllMedicines(projectId, idToken) {
  const docs = [];
  let pageToken = '';
  const baseUrl = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/medicines`;
  do {
    const url = pageToken
      ? `${baseUrl}?pageSize=300&pageToken=${encodeURIComponent(pageToken)}`
      : `${baseUrl}?pageSize=300`;
    const res = await fetch(url, {
      headers: { Authorization: `Bearer ${idToken}` },
    });
    const data = await res.json();
    if (!res.ok) {
      throw new Error(
        `Failed listing medicines: ${res.status} ${JSON.stringify(data)}`,
      );
    }
    if (Array.isArray(data.documents)) {
      docs.push(...data.documents);
    }
    pageToken = data.nextPageToken ?? '';
  } while (pageToken);
  return docs;
}

function isQaTestMedicine(doc, seededSlugSet) {
  const docId = doc.name.split('/').pop();
  const medName = fromFirestoreString(doc.fields?.name).toLowerCase();
  const brandName = fromFirestoreString(doc.fields?.brandName).toLowerCase();
  const isKnownQaName =
    /\bqa\b/.test(medName) ||
    /\bqa\b/.test(brandName) ||
    medName.includes('qa test') ||
    brandName.includes('qa test') ||
    medName === 'augmentin qa' ||
    medName === 'amoxil qa test';
  if (isKnownQaName && !seededSlugSet.has(docId)) {
    return true;
  }
  return false;
}

async function deleteMedicineDoc(projectId, idToken, docId) {
  const url = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/medicines/${encodeURIComponent(docId)}`;
  const res = await fetch(url, {
    method: 'DELETE',
    headers: { Authorization: `Bearer ${idToken}` },
  });
  if (!res.ok) {
    const body = await res.text();
    throw new Error(`Failed deleting ${docId}: ${res.status} ${body}`);
  }
}

function canonicalizeFirestoreValue(val) {
  if (!val || typeof val !== 'object') return val;
  if (val.arrayValue) {
    return {
      arrayValue: {
        values: (val.arrayValue.values || []).map(canonicalizeFirestoreValue),
      },
    };
  }
  if (val.mapValue) {
    const out = {};
    const fields = val.mapValue.fields || {};
    for (const k of Object.keys(fields).sort()) {
      out[k] = canonicalizeFirestoreValue(fields[k]);
    }
    return { mapValue: { fields: out } };
  }
  return val;
}

function stableComparableFields(docFields) {
  const copy = {};
  for (const k of Object.keys(docFields || {}).sort()) {
    if (k === 'updatedAt' || k === 'createdBy') continue;
    copy[k] = canonicalizeFirestoreValue(docFields[k]);
  }
  return JSON.stringify(copy);
}

function buildMedicineFields(uid, med) {
  const { slug, ...rest } = med;
  const payload = {
    ...rest,
    description: rest.uses,
    createdBy: uid,
    updatedAt: new Date(),
  };
  const fields = {};
  for (const [key, val] of Object.entries(payload)) {
    fields[key] = toFirestoreValue(val);
  }
  return fields;
}

async function commitMedicineBatch(projectId, idToken, uid, meds) {
  const url = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents:commit`;
  const writes = meds.map((med) => ({
    update: {
      name: `projects/${projectId}/databases/(default)/documents/medicines/${med.slug}`,
      fields: buildMedicineFields(uid, med),
    },
  }));
  const res = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${idToken}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ writes }),
  });
  if (!res.ok) {
    const body = await res.text();
    throw new Error(`Failed batch committing medicines: ${res.status} ${body}`);
  }
}

async function verifyPharmacistRole(projectId, idToken, uid) {
  const url = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/users/${encodeURIComponent(uid)}`;
  const res = await fetch(url, {
    headers: { Authorization: `Bearer ${idToken}` },
  });
  const data = await res.json();
  if (!res.ok) {
    throw new Error(`Could not read user profile (${uid}): ${res.status}`);
  }
  const role = fromFirestoreString(data.fields?.role);
  if (role !== 'pharmacist') {
    throw new Error(`Account ${uid} has role="${role}", expected "pharmacist"`);
  }
  return role;
}

async function main() {
  const email = process.env.PHARMA_SEED_EMAIL?.trim();
  const password = process.env.PHARMA_SEED_PASSWORD;
  if (!email || !password) {
    console.error(
      'ERROR: Set PHARMA_SEED_EMAIL and PHARMA_SEED_PASSWORD environment variables before running.',
    );
    process.exit(1);
  }

  // Validate deterministic unique slugs & required schema fields
  const seenSlugs = new Set();
  for (const m of EGYPT_MEDICINES) {
    if (!m.slug || !/^[a-z0-9-]+$/.test(m.slug)) {
      throw new Error(`Invalid slug "${m.slug}" for ${m.name}`);
    }
    if (seenSlugs.has(m.slug)) {
      throw new Error(`Duplicate slug "${m.slug}"`);
    }
    if (
      typeof m.prescriptionRequired !== 'boolean' ||
      !Array.isArray(m.dosageForms) ||
      m.dosageForms.length === 0 ||
      !Array.isArray(m.commonStrengths) ||
      m.commonStrengths.length === 0 ||
      !m.dataSource ||
      !m.lastReviewed ||
      !m.storageInstructions ||
      !m.warningsAr?.length ||
      !m.contraindicationsAr?.length ||
      !m.sideEffectsAr?.length ||
      !m.storageAr ||
      !m.dataSourceAr
    ) {
      throw new Error(`Incomplete clinical/schema fields for ${m.slug}`);
    }
    if (m.category === 'Psychiatry' && m.prescriptionRequired !== true) {
      throw new Error(`Psychiatry item ${m.slug} must have prescriptionRequired=true`);
    }
    seenSlugs.add(m.slug);
  }

  const { apiKey, projectId } = loadFirebaseWebConfig();
  console.log(`Project: ${projectId}`);
  const auth = await signInWithEmailPassword(apiKey, email, password);
  const role = await verifyPharmacistRole(projectId, auth.idToken, auth.uid);
  console.log(`Signed in as ${auth.email} (uid=${auth.uid}, role=${role})`);

  // Check existing documents and delete QA test artifacts
  const existingDocs = await listAllMedicines(projectId, auth.idToken);
  console.log(`Existing medicines before seed: ${existingDocs.length}`);

  const forceSeed = process.argv.includes('--force');
  const existingById = new Map();
  let deletedQaCount = 0;
  for (const doc of existingDocs) {
    const docId = doc.name.split('/').pop();
    existingById.set(docId, doc);
    const docName = fromFirestoreString(doc.fields?.name);
    if (isQaTestMedicine(doc, seenSlugs)) {
      await deleteMedicineDoc(projectId, auth.idToken, docId);
      deletedQaCount++;
      console.log(`Deleted QA test medicine: id=${docId} name="${docName}"`);
    }
  }

  // Only write medicines whose content/version differs (0 writes when catalog is current).
  const toUpsert = forceSeed
    ? EGYPT_MEDICINES
    : EGYPT_MEDICINES.filter((med) => {
        const existing = existingById.get(med.slug);
        if (!existing) return true;
        const candidateFields = buildMedicineFields(auth.uid, med);
        return (
          stableComparableFields(candidateFields) !==
          stableComparableFields(existing.fields)
        );
      });

  console.log(
    `Catalog diff: ${toUpsert.length} to update, ${EGYPT_MEDICINES.length - toUpsert.length} unchanged skipped (force=${forceSeed})`,
  );

  let upserted = 0;
  const batchSize = 200;
  for (let i = 0; i < toUpsert.length; i += batchSize) {
    const slice = toUpsert.slice(i, i + batchSize);
    await commitMedicineBatch(projectId, auth.idToken, auth.uid, slice);
    upserted += slice.length;
  }
  console.log(`Committed deterministic catalog entries: ${upserted}`);

  // Verify final live state
  const finalDocs = await listAllMedicines(projectId, auth.idToken);
  const countsByCategory = {};
  for (const doc of finalDocs) {
    const cat = fromFirestoreString(doc.fields?.category) || 'Uncategorized';
    countsByCategory[cat] = (countsByCategory[cat] ?? 0) + 1;
  }

  console.log(`Deleted QA test docs: ${deletedQaCount}`);
  console.log(`Total medicines in Firestore after seed: ${finalDocs.length}`);
  console.log('Category breakdown:', JSON.stringify(countsByCategory));
}

main().catch((err) => {
  console.error('SEED_ERROR:', err?.message ?? err);
  process.exit(1);
});
