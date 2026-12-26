import test from 'node:test';
import assert from 'node:assert/strict';
import worker, {
  buildAiAssistantSystemPrompt,
  checkRateLimit,
  resetMemoryRateLimitsForTest,
  validateInteractionsPayload,
  validatePrescriptionPayload,
  verifyFirebaseIdToken,
} from '../src/index.js';

function toBase64Url(buf) {
  return Buffer.from(buf)
    .toString('base64')
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
}

test('rejects unauthenticated requests with 401', async () => {
  const req = new Request('https://example.com/ai-assistant', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ message: 'Hello' }),
  });
  const res = await worker.fetch(req, { FIREBASE_PROJECT_ID: 'pharma-ai-7595a' });
  assert.equal(res.status, 401);
});

test('verifies RS256 Firebase ID token against JWKS and enforces claims', async () => {
  const keyPair = await crypto.subtle.generateKey(
    {
      name: 'RSASSA-PKCS1-v1_5',
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: 'SHA-256',
    },
    true,
    ['sign', 'verify'],
  );
  const pubJwk = await crypto.subtle.exportKey('jwk', keyPair.publicKey);
  pubJwk.kid = 'test-kid-1';

  const now = Math.floor(Date.now() / 1000);
  const header = toBase64Url(JSON.stringify({ alg: 'RS256', kid: 'test-kid-1' }));
  const payload = toBase64Url(
    JSON.stringify({
      iss: 'https://securetoken.google.com/pharma-ai-7595a',
      aud: 'pharma-ai-7595a',
      sub: 'user-123',
      iat: now - 10,
      exp: now + 3600,
    }),
  );
  const sig = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    keyPair.privateKey,
    new TextEncoder().encode(`${header}.${payload}`),
  );
  const token = `${header}.${payload}.${toBase64Url(sig)}`;

  const verified = await verifyFirebaseIdToken(
    token,
    'pharma-ai-7595a',
    async () => [pubJwk],
  );
  assert.equal(verified.uid, 'user-123');

  await assert.rejects(() =>
    verifyFirebaseIdToken(token, 'wrong-project', async () => [pubJwk]),
  );
});

test('enforces per-user rate limit and returns 429 condition after limit', async () => {
  resetMemoryRateLimitsForTest();
  const env = { RATE_LIMIT_MAX: '2', RATE_LIMIT_WINDOW_MS: '60000' };
  const r1 = await checkRateLimit('uid-1', env, 100000);
  const r2 = await checkRateLimit('uid-1', env, 100001);
  const r3 = await checkRateLimit('uid-1', env, 100002);
  assert.equal(r1.allowed, true);
  assert.equal(r2.allowed, true);
  assert.equal(r3.allowed, false);
});

test('validates interaction and prescription JSON shapes', () => {
  const okInteractions = validateInteractionsPayload(
    {
      interactions: [
        {
          medicines: ['Warfarin', 'Aspirin'],
          severity: 'Severe',
          description: 'Increased risk of bleeding.',
          recommendation: 'Consult physician before combining.',
        },
      ],
    },
    'en',
  );
  assert.equal(okInteractions.interactions[0].severity, 'severe');

  const badInteractions = validateInteractionsPayload(
    { interactions: [{ medicines: ['A'], severity: 'unknown' }] },
    'en',
  );
  assert.equal(badInteractions, null);

  const rx = validatePrescriptionPayload(
    {
      rawText: 'Amoxicillin 500mg BID',
      items: [{ name: 'Amoxicillin', dosage: '500mg', frequency: 'BID' }],
    },
    'en',
  );
  assert.equal(rx.isDraft, true);
  assert.equal(rx.requiresPharmacistVerification, true);
  assert.equal(rx.medicines.length, 1);
});

test('AI system prompt includes psychiatric and self-harm safety instructions', () => {
  const arPrompt = buildAiAssistantSystemPrompt('ar');
  assert.match(arPrompt, /psychiatric/i);
  assert.match(arPrompt, /treating psychiatrist/i);
  assert.match(arPrompt, /self-harm/i);
  assert.match(arPrompt, /Respond clearly in Arabic/);
});
