import test from 'node:test';
import assert from 'node:assert/strict';
import {
  handleRequest,
  isProviderConfigured,
  resetStateForTest,
  buildCandidateProviders,
  sanitizeExtractedText,
} from '../src/index.js';

function createMockKv() {
  const store = new Map();
  return {
    async get(key) {
      return store.has(key) ? store.get(key) : null;
    },
    async put(key, value) {
      store.set(key, String(value));
    },
  };
}

function createEnv(overrides = {}) {
  return {
    FIREBASE_PROJECT_ID: 'pharma-ai-7595a',
    GEMINI_API_KEY: 'test-gemini-key',
    GEMINI_MODEL: 'gemini-3-flash-preview',
    CF_TEXT_MODEL: '@cf/meta/llama-3.3-70b-instruct-fp8-fast',
    CF_VISION_MODEL: '@cf/meta/llama-3.2-11b-vision-instruct',
    GROQ_API_KEY: 'test-groq-key',
    GROQ_MODEL: 'openai/gpt-oss-120b',
    OPENCODE_API_KEY: 'test-oc-key',
    OPENCODE_MODEL: '',
    AI: { run: async () => ({ response: 'cf ok' }) },
    RATE_LIMIT_KV: createMockKv(),
    RATE_LIMIT_MAX: '30',
    RATE_LIMIT_WINDOW_MS: '3600000',
    COOLDOWN_RATE_LIMIT_SEC: '600',
    COOLDOWN_ERROR_SEC: '120',
    MAX_OUTPUT_TOKENS: '1024',
    ...overrides,
  };
}

function postJson(path, body, token = 'valid-token') {
  const headers = { 'Content-Type': 'application/json' };
  if (token) headers.Authorization = `Bearer ${token}`;
  return new Request(`https://pharma-ai-api.test${path}`, {
    method: 'POST',
    headers,
    body: JSON.stringify(body),
  });
}

const okAuth = async () => ({ uid: 'user-1', email: 'qa@example.com' });

test('1. Provider 1 (gemini) 429 -> fails over to provider 2 (cloudflare) & sets 10m cooldown', async () => {
  resetStateForTest();
  const calls = [];
  let nowMs = 1_700_000_000_000;
  const env = createEnv();

  const deps = {
    verifyToken: okAuth,
    now: () => nowMs,
    logger: () => {},
    adapters: {
      gemini: async () => {
        calls.push('gemini');
        const err = new Error('Quota exceeded');
        err.statusCode = 429;
        throw err;
      },
      cloudflare: async () => {
        calls.push('cloudflare');
        return { text: 'Answer from Cloudflare', model: env.CF_TEXT_MODEL };
      },
    },
  };

  const resp = await handleRequest(
    postJson('/ai-assistant', { message: 'What is Panadol?', language: 'en' }),
    env,
    deps,
  );
  assert.equal(resp.status, 200);
  const data = await resp.json();
  assert.equal(data.provider, 'cloudflare');
  assert.equal(data.reply, 'Answer from Cloudflare');
  assert.equal(data.failoverUsed, true);
  assert.deepEqual(calls, ['gemini', 'cloudflare']);
  // Single rate-limit increment (30 -> 29 remaining, NOT 28)
  assert.equal(resp.headers.get('X-RateLimit-Remaining'), '29');
});

test('2. Providers 1 + 2 fail -> answers from provider 3 (groq)', async () => {
  resetStateForTest();
  const calls = [];
  const env = createEnv();

  const deps = {
    verifyToken: okAuth,
    logger: () => {},
    adapters: {
      gemini: async () => {
        calls.push('gemini');
        const err = new Error('429');
        err.statusCode = 429;
        throw err;
      },
      cloudflare: async () => {
        calls.push('cloudflare');
        const err = new Error('503');
        err.statusCode = 503;
        throw err;
      },
      groq: async () => {
        calls.push('groq');
        return { text: 'Answer from Groq', model: env.GROQ_MODEL };
      },
    },
  };

  const resp = await handleRequest(
    postJson('/ai-assistant', { message: 'Side effects of Brufen?', language: 'en' }),
    env,
    deps,
  );
  assert.equal(resp.status, 200);
  const data = await resp.json();
  assert.equal(data.provider, 'groq');
  assert.equal(data.model, 'openai/gpt-oss-120b');
  assert.equal(data.failoverUsed, true);
  assert.deepEqual(calls, ['gemini', 'cloudflare', 'groq']);
});

test('3. All providers fail -> friendly localized EN and AR errors (no raw status codes)', async () => {
  resetStateForTest();
  const env = createEnv();
  const failAdapter = async () => {
    const err = new Error('Upstream raw secret error 429');
    err.statusCode = 503;
    throw err;
  };
  const deps = {
    verifyToken: okAuth,
    logger: () => {},
    adapters: { gemini: failAdapter, cloudflare: failAdapter, groq: failAdapter },
  };

  const respEn = await handleRequest(
    postJson('/ai-assistant', { message: 'Hello', language: 'en' }),
    env,
    deps,
  );
  assert.equal(respEn.status, 503);
  const dataEn = await respEn.json();
  assert.equal(dataEn.code, 'ALL_PROVIDERS_UNAVAILABLE');
  assert.equal(/429|secret|raw/i.test(dataEn.error), false);

  const respAr = await handleRequest(
    postJson('/ai-assistant', { message: 'مرحبا', language: 'ar' }),
    env,
    deps,
  );
  assert.equal(respAr.status, 503);
  const dataAr = await respAr.json();
  assert.equal(dataAr.code, 'ALL_PROVIDERS_UNAVAILABLE');
  assert.match(dataAr.error, /[\u0600-\u06FF]/);
  assert.equal(/429|secret|raw/i.test(dataAr.error), false);
});

test('4. Cooldown skip while active + automatic recovery after 10 min', async () => {
  resetStateForTest();
  let nowMs = 1_700_000_000_000;
  const calls = [];
  const env = createEnv();

  let geminiShouldFail = true;
  const deps = {
    verifyToken: okAuth,
    now: () => nowMs,
    logger: () => {},
    adapters: {
      gemini: async () => {
        calls.push('gemini');
        if (geminiShouldFail) {
          const err = new Error('Rate limit');
          err.statusCode = 429;
          throw err;
        }
        return { text: 'Gemini recovered!', model: env.GEMINI_MODEL };
      },
      cloudflare: async () => {
        calls.push('cloudflare');
        return { text: 'CF reply', model: env.CF_TEXT_MODEL };
      },
    },
  };

  // Call 1: Gemini fails 429 -> CF answers -> Gemini cooled down for 600s
  await handleRequest(postJson('/ai-assistant', { message: 'Q1', language: 'en' }), env, deps);
  assert.deepEqual(calls, ['gemini', 'cloudflare']);

  // Call 2 (60s later): Gemini MUST be skipped
  calls.length = 0;
  nowMs += 60_000;
  const r2 = await handleRequest(postJson('/ai-assistant', { message: 'Q2', language: 'en' }), env, deps);
  assert.equal((await r2.json()).provider, 'cloudflare');
  assert.deepEqual(calls, ['cloudflare']);

  // Call 3 (after 601s total): Gemini recovered & tried first
  calls.length = 0;
  geminiShouldFail = false;
  nowMs += 550_000;
  const r3 = await handleRequest(postJson('/ai-assistant', { message: 'Q3', language: 'en' }), env, deps);
  const d3 = await r3.json();
  assert.equal(d3.provider, 'gemini');
  assert.equal(d3.reply, 'Gemini recovered!');
  assert.deepEqual(calls, ['gemini']);
});

test('5. Invalid interaction JSON from provider 1 fails over to provider 2', async () => {
  resetStateForTest();
  const env = createEnv();
  const calls = [];
  const deps = {
    verifyToken: okAuth,
    logger: () => {},
    adapters: {
      gemini: async () => {
        calls.push('gemini');
        return { text: 'not valid json at all', model: env.GEMINI_MODEL };
      },
      cloudflare: async () => {
        calls.push('cloudflare');
        return {
          text: JSON.stringify({
            interactions: [
              {
                medicines: ['Warfarin', 'Aspirin'],
                severity: 'severe',
                description: 'Increased bleeding risk.',
                recommendation: 'Consult a doctor immediately.',
              },
            ],
          }),
          model: env.CF_TEXT_MODEL,
        };
      },
    },
  };

  const resp = await handleRequest(
    postJson('/check-interactions', {
      medicines: ['Warfarin', 'Aspirin'],
      language: 'en',
    }),
    env,
    deps,
  );
  assert.equal(resp.status, 200);
  const data = await resp.json();
  assert.equal(data.provider, 'cloudflare');
  assert.equal(data.interactions[0].severity, 'severe');
  assert.deepEqual(calls, ['gemini', 'cloudflare']);
});

test('6. Unauthenticated request still returns 401', async () => {
  resetStateForTest();
  const resp = await handleRequest(
    postJson('/ai-assistant', { message: 'hi' }, null),
    createEnv(),
    { logger: () => {} },
  );
  assert.equal(resp.status, 401);
});

test('7. Vision routing strictly allows Gemini and Cloudflare only (never Groq or OpenCode)', () => {
  const env = createEnv({ OPENCODE_MODEL: 'deepseek-v4.1-flash-free' });
  assert.deepEqual(
    buildCandidateProviders('auto', true, env, { requireVision: true }),
    ['gemini', 'cloudflare'],
  );
});

test('10. Stage-1 quality gate fails over on refusal/truncated JSON & Stage-2 structures text only', async () => {
  resetStateForTest();
  const env = createEnv();
  const calls = [];
  const deps = {
    verifyToken: okAuth,
    logger: () => {},
    adapters: {
      gemini: async (spec) => {
        calls.push(spec.imagePart ? 'gemini-vision' : 'gemini-text');
        if (spec.imagePart) {
          // Bad Stage-1 refusal boilerplate -> quality gate MUST fail over!
          return {
            text: "I'm happy to help, but I don't have the capability to extract text from a prescription image.",
            model: env.GEMINI_MODEL,
          };
        }
        // Stage 2 text-only structuring succeeds (no image sent!)
        return {
          text: JSON.stringify({
            rawText: 'Augmentin 1g قرص مرتين يوميًا',
            notes: 'Take after meals',
            items: [
              {
                name: 'Augmentin',
                strength: '1g',
                form: 'قرص',
                dosage: '1g قرص',
                frequency: 'مرتين يوميًا',
              },
            ],
          }),
          model: env.GEMINI_MODEL,
        };
      },
      cloudflare: async (spec) => {
        calls.push(spec.imagePart ? 'cf-vision' : 'cf-text');
        // Stage 1 returns clean plain text (no JSON items yet)
        return {
          text: 'Augmentin 1g قرص مرتين يوميًا',
          model: env.CF_VISION_MODEL,
        };
      },
    },
  };

  const resp = await handleRequest(
    postJson('/analyze-prescription', {
      imageBase64: 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
      mimeType: 'image/png',
      language: 'ar',
    }),
    env,
    deps,
  );
  assert.equal(resp.status, 200);
  const data = await resp.json();
  assert.equal(data.provider, 'cloudflare');
  assert.equal(data.stage2Used, true);
  assert.equal(data.structuringProvider, 'gemini');
  assert.equal(data.items[0].name, 'Augmentin');
  assert.equal(data.rawText.includes('"rawText"'), false);
  assert.deepEqual(calls, ['gemini-vision', 'cf-vision', 'gemini-text']);

  // Sanitizer strips truncated JSON syntax cleanly
  const sanitized = sanitizeExtractedText('```json\n{"rawText": "Panadol 500 mg\\nTwice daily');
  assert.equal(sanitized.includes('"rawText"'), false);
  assert.match(sanitized, /Panadol 500 mg/);
});

test('8. OpenCode privacy guard blocks Big Pickle, stealth, alpha, and empty models', () => {
  assert.equal(
    isProviderConfigured('opencode', createEnv({ OPENCODE_MODEL: '' })),
    false,
  );
  assert.equal(
    isProviderConfigured('opencode', createEnv({ OPENCODE_MODEL: 'big-pickle' })),
    false,
  );
  assert.equal(
    isProviderConfigured('opencode', createEnv({ OPENCODE_MODEL: 'tidepool-alpha' })),
    false,
  );
  assert.equal(
    isProviderConfigured('opencode', createEnv({ OPENCODE_MODEL: 'flint-free' })),
    false,
  );
  assert.equal(
    isProviderConfigured('opencode', createEnv({ OPENCODE_MODEL: 'stealth-v1' })),
    false,
  );
});

test('9. Pinned provider respects allowFallback flag', async () => {
  resetStateForTest();
  const env = createEnv();
  const deps = {
    verifyToken: okAuth,
    logger: () => {},
    adapters: {
      groq: async () => {
        const err = new Error('down');
        err.statusCode = 503;
        throw err;
      },
      gemini: async () => ({ text: 'Fallback gemini', model: env.GEMINI_MODEL }),
    },
  };

  // With allowFallback: false -> must NOT fall back to gemini
  const rNoFb = await handleRequest(
    postJson('/ai-assistant', {
      message: 'test',
      preferredProvider: 'groq',
      allowFallback: false,
    }),
    env,
    deps,
  );
  assert.equal(rNoFb.status, 503);

  // Fresh env & state, test allowFallback: true -> falls back to gemini
  resetStateForTest();
  const rWithFb = await handleRequest(
    postJson('/ai-assistant', {
      message: 'test',
      preferredProvider: 'groq',
      allowFallback: true,
    }),
    createEnv(),
    deps,
  );
  assert.equal(rWithFb.status, 200);
  const d = await rWithFb.json();
  assert.equal(d.provider, 'gemini');
  assert.equal(d.failoverUsed, true);
});

test('11. Privacy gate: Auto NEVER promotes Groq ahead of Gemini/Cloudflare while GROQ_ZDR_CONFIRMED is false', async () => {
  resetStateForTest();
  const env = createEnv({ GROQ_ZDR_CONFIRMED: 'false' });
  const calls = [];
  let t = 1000;
  const deps = {
    verifyToken: okAuth,
    logger: () => {},
    now: () => t,
    adapters: {
      gemini: async () => {
        calls.push('gemini');
        t += 1500;
        return { text: 'Gemini reply', model: env.GEMINI_MODEL };
      },
      cloudflare: async () => {
        calls.push('cloudflare');
        t += 600;
        return { text: 'CF reply', model: env.CF_TEXT_MODEL };
      },
      groq: async () => {
        calls.push('groq');
        t += 50; // Even if Groq is 30x faster!
        return { text: 'Groq reply', model: env.GROQ_MODEL };
      },
    },
  };

  // Seed Groq pinned latency (50ms)
  await handleRequest(
    postJson('/ai-assistant', { message: 'seed groq', preferredProvider: 'groq' }),
    env,
    deps,
  );
  calls.length = 0;

  // Next Auto request MUST still call Gemini first, NOT Groq
  const resp = await handleRequest(
    postJson('/ai-assistant', { message: 'patient question', preferredProvider: 'auto' }),
    env,
    deps,
  );
  assert.equal(resp.status, 200);
  const data = await resp.json();
  assert.equal(data.provider, 'gemini');
  assert.deepEqual(calls, ['gemini']);
});

test('12. Total deadline budget: vision & text stop cleanly instead of stacking 21s+ timeouts', async () => {
  resetStateForTest();
  const env = createEnv({
    PROVIDER_TIMEOUT_MS: '4500',
    TEXT_TOTAL_BUDGET_MS: '9500',
  });
  let fakeNow = 10000;
  const attempted = [];
  const deps = {
    verifyToken: okAuth,
    logger: () => {},
    now: () => fakeNow,
    adapters: {
      gemini: async () => {
        attempted.push('gemini');
        fakeNow += 4500;
        const err = new Error('timeout');
        err.statusCode = 504;
        err.code = 'TIMEOUT';
        throw err;
      },
      cloudflare: async () => {
        attempted.push('cloudflare');
        fakeNow += 4500;
        const err = new Error('timeout');
        err.statusCode = 504;
        err.code = 'TIMEOUT';
        throw err;
      },
      groq: async () => {
        attempted.push('groq');
        return { text: 'Should not start with only 500ms left', model: env.GROQ_MODEL };
      },
    },
  };

  const resp = await handleRequest(
    postJson('/ai-assistant', { message: 'slow test', language: 'en' }),
    env,
    deps,
  );
  assert.equal(resp.status, 503);
  // After Gemini (4.5s) + Cloudflare (4.5s) = 9.0s, only 0.5s remains (< 1.2s min), so Groq is skipped!
  assert.deepEqual(attempted, ['gemini', 'cloudflare']);
});

test('13. Vision model-specific routing supports all allowlisted models & blocks unapproved overrides', async () => {
  resetStateForTest();
  const env = createEnv({ GROQ_VISION_MODEL: 'qwen/qwen3.8-27b' });

  // When GROQ_VISION_MODEL is configured, Auto puts Gemini -> Cloudflare -> Groq last-resort
  assert.deepEqual(
    buildCandidateProviders('auto', true, env, { requireVision: true }),
    ['gemini', 'cloudflare', 'groq'],
  );

  // Explicit Cloudflare model override runs first, then falls back cleanly
  assert.deepEqual(
    buildCandidateProviders(
      'cloudflare:@cf/mistralai/mistral-small-3.1-24b-instruct',
      true,
      env,
      { requireVision: true },
    ),
    [
      'cloudflare:@cf/mistralai/mistral-small-3.1-24b-instruct',
      'gemini',
      'cloudflare',
      'groq',
    ],
  );

  // Default Cloudflare model override avoids duplicate 'cloudflare' entry
  assert.deepEqual(
    buildCandidateProviders(
      'cloudflare:@cf/meta/llama-3.2-11b-vision-instruct',
      true,
      env,
      { requireVision: true },
    ),
    ['cloudflare:@cf/meta/llama-3.2-11b-vision-instruct', 'gemini', 'groq'],
  );

  // Text-only Groq model & OpenCode blocked model are rejected for vision
  assert.equal(
    isProviderConfigured('groq:openai/gpt-oss-120b', env, { requireVision: true }),
    false,
  );
  assert.equal(
    isProviderConfigured('opencode:big-pickle', env, { requireVision: true }),
    false,
  );

  // Verify Cloudflare payload schemas per model family
  const seenCalls = [];
  const cfEnv = createEnv({
    GROQ_VISION_MODEL: 'qwen/qwen3.8-27b',
    AI: {
      run: async (model, payload) => {
        seenCalls.push({ model, payload });
        if (model.includes('moondream')) {
          return {
            answer: JSON.stringify({
              rawText: 'Panadol 500 mg tablet',
              items: [{ name: 'Panadol', dosage: '500 mg tablet', frequency: '' }],
            }),
          };
        }
        return {
          response: JSON.stringify({
            rawText: 'Augmentin 1g tablet',
            items: [{ name: 'Augmentin', dosage: '1g tablet', frequency: '' }],
          }),
        };
      },
    },
  });

  const imgBody = {
    imageBase64: 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    mimeType: 'image/png',
    language: 'en',
  };

  const rMistral = await handleRequest(
    postJson('/analyze-prescription', {
      ...imgBody,
      preferredProvider: 'cloudflare:@cf/mistralai/mistral-small-3.1-24b-instruct',
    }),
    cfEnv,
    { verifyToken: okAuth, logger: () => {} },
  );
  assert.equal(rMistral.status, 200);
  const dMistral = await rMistral.json();
  assert.equal(dMistral.provider, 'cloudflare');
  assert.equal(dMistral.model, '@cf/mistralai/mistral-small-3.1-24b-instruct');
  assert.equal(Array.isArray(seenCalls[0].payload.messages), true);

  const rScout = await handleRequest(
    postJson('/analyze-prescription', {
      ...imgBody,
      preferredProvider: 'cloudflare:@cf/meta/llama-4-scout-17b-16e-instruct',
    }),
    cfEnv,
    { verifyToken: okAuth, logger: () => {} },
  );
  assert.equal(rScout.status, 200);
  const dScout = await rScout.json();
  assert.equal(dScout.model, '@cf/meta/llama-4-scout-17b-16e-instruct');
  assert.equal(Array.isArray(seenCalls[1].payload.messages), true);

  const rMoon = await handleRequest(
    postJson('/analyze-prescription', {
      ...imgBody,
      preferredProvider: 'cloudflare:@cf/moondream/moondream3.1-9B-A2B',
    }),
    cfEnv,
    { verifyToken: okAuth, logger: () => {} },
  );
  assert.equal(rMoon.status, 200);
  const dMoon = await rMoon.json();
  assert.equal(dMoon.model, '@cf/moondream/moondream3.1-9B-A2B');
  assert.equal(seenCalls[2].payload.task, 'query');
  assert.equal(typeof seenCalls[2].payload.image, 'string');

  // Verify Groq vision calls qwen/qwen3.8-27b (never openai/gpt-oss-120b) without response_format
  let groqBody = null;
  const rGroq = await handleRequest(
    postJson('/analyze-prescription', {
      ...imgBody,
      preferredProvider: 'groq:qwen/qwen3.8-27b',
    }),
    cfEnv,
    {
      verifyToken: okAuth,
      logger: () => {},
      fetch: async (_url, opts) => {
        groqBody = JSON.parse(opts.body);
        return new Response(
          JSON.stringify({
            choices: [
              {
                message: {
                  content: JSON.stringify({
                    rawText: 'Taltz 80 mg',
                    items: [{ name: 'Taltz', dosage: '80 mg', frequency: '' }],
                  }),
                },
              },
            ],
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } },
        );
      },
    },
  );
  assert.equal(rGroq.status, 200);
  const dGroq = await rGroq.json();
  assert.equal(dGroq.provider, 'groq');
  assert.equal(dGroq.model, 'qwen/qwen3.8-27b');
  assert.equal(groqBody.model, 'qwen/qwen3.8-27b');
  assert.equal(groqBody.response_format, undefined);

  // Verify <think> blocks from thinking vision models are stripped cleanly
  assert.equal(
    sanitizeExtractedText('<think>reading text...</think>Taltz 80 mg injection'),
    'Taltz 80 mg injection',
  );
});
