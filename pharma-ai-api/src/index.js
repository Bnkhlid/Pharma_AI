const GOOGLE_JWKS_URL =
  'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com';

const ALLOWED_IMAGE_MIME_TYPES = new Set([
  'image/jpeg',
  'image/jpg',
  'image/png',
  'image/webp',
]);

const VALID_SEVERITIES = new Set(['mild', 'moderate', 'severe']);
const BLOCKED_OPENCODE_MODEL_RE =
  /(big[-_ ]?pickle|pickle|stealth|alpha|tidepool|seaglass|flint)/i;

export const PROVIDER_ORDER = ['gemini', 'cloudflare', 'groq', 'opencode'];

export const VISION_MODEL_ALLOWLIST = {
  gemini: ['gemini-3-flash-preview', 'gemini-2.5-flash'],
  cloudflare: [
    '@cf/meta/llama-3.2-11b-vision-instruct',
    '@cf/mistralai/mistral-small-3.1-24b-instruct',
    '@cf/meta/llama-4-scout-17b-16e-instruct',
    '@cf/moondream/moondream3.1-9B-A2B',
  ],
  groq: ['qwen/qwen3.8-27b'],
};

function parseProviderTarget(specStr) {
  const raw = typeof specStr === 'string' ? specStr.trim() : '';
  if (!raw) return { key: '', provider: '', modelOverride: null };
  const sepIdx = raw.indexOf(':');
  if (sepIdx <= 0) {
    return { key: raw.toLowerCase(), provider: raw.toLowerCase(), modelOverride: null };
  }
  const provider = raw.slice(0, sepIdx).trim().toLowerCase();
  const modelOverride = raw.slice(sepIdx + 1).trim();
  return {
    key: `${provider}:${modelOverride}`,
    provider,
    modelOverride: modelOverride || null,
  };
}

export function isAllowedVisionModel(provider, model) {
  if (!provider || !model) return false;
  const list = VISION_MODEL_ALLOWLIST[provider];
  return Array.isArray(list) && list.includes(model);
}

function isAllowedVisionPreference(rawPreferred) {
  const pref = typeof rawPreferred === 'string' ? rawPreferred.trim() : '';
  if (!pref || pref.toLowerCase() === 'auto') return 'auto';
  const target = parseProviderTarget(pref);
  if (!target.modelOverride) {
    return target.provider === 'gemini' ||
      target.provider === 'cloudflare' ||
      target.provider === 'groq'
      ? target.provider
      : 'auto';
  }
  return isAllowedVisionModel(target.provider, target.modelOverride)
    ? target.key
    : 'auto';
}

// In-memory fallback rate limiter, cooldowns, latency EMA & JWKS cache per Worker isolate
const memoryRateLimits = new Map();
const memoryCooldowns = new Map();
const providerLatencyEma = new Map();
let cachedJwks = null;
let cachedJwksExpiresAt = 0;

function recordProviderLatency(provider, latencyMs) {
  if (!Number.isFinite(latencyMs) || latencyMs < 0) return;
  const prev = providerLatencyEma.get(provider);
  const next = prev == null ? latencyMs : Math.round(prev * 0.65 + latencyMs * 0.35);
  providerLatencyEma.set(provider, next);
}

export function getProviderLatencyEma(provider) {
  return providerLatencyEma.get(provider) ?? null;
}

function corsHeaders(extra = {}) {
  return {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization',
    'Access-Control-Expose-Headers': 'Retry-After, X-RateLimit-Remaining',
    ...extra,
  };
}

function jsonResponse(data, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      ...corsHeaders(extraHeaders),
    },
  });
}

function base64UrlToUint8Array(base64Url) {
  const padded = base64Url
    .replace(/-/g, '+')
    .replace(/_/g, '/')
    .padEnd(Math.ceil(base64Url.length / 4) * 4, '=');
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function base64ToUint8Array(base64) {
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function decodeJwtPart(part) {
  const bytes = base64UrlToUint8Array(part);
  return JSON.parse(new TextDecoder().decode(bytes));
}

async function getGoogleJwks(forceRefresh = false) {
  const now = Date.now();
  if (!forceRefresh && cachedJwks && now < cachedJwksExpiresAt) {
    return cachedJwks;
  }
  const resp = await fetch(GOOGLE_JWKS_URL, {
    signal: AbortSignal.timeout(8000),
  });
  if (!resp.ok) {
    throw new Error('Failed to fetch Google JWKS');
  }
  const cacheControl = resp.headers.get('cache-control') || '';
  const maxAgeMatch = cacheControl.match(/max-age=(\d+)/i);
  const ttlMs = maxAgeMatch ? Number(maxAgeMatch[1]) * 1000 : 300000;
  const body = await resp.json();
  cachedJwks = body.keys || [];
  cachedJwksExpiresAt = now + Math.max(60000, ttlMs);
  return cachedJwks;
}

export async function verifyFirebaseIdToken(
  token,
  projectId,
  jwksLoader = getGoogleJwks,
) {
  if (!token || typeof token !== 'string') {
    throw new Error('Missing token');
  }
  const parts = token.split('.');
  if (parts.length !== 3) {
    throw new Error('Invalid JWT format');
  }
  const [headerB64, payloadB64, signatureB64] = parts;
  const header = decodeJwtPart(headerB64);
  const payload = decodeJwtPart(payloadB64);

  if (header.alg !== 'RS256' || !header.kid) {
    throw new Error('Invalid JWT header');
  }

  const nowSec = Math.floor(Date.now() / 1000);
  const expectedIssuer = `https://securetoken.google.com/${projectId}`;
  if (payload.iss !== expectedIssuer) {
    throw new Error('Invalid issuer');
  }
  if (payload.aud !== projectId) {
    throw new Error('Invalid audience');
  }
  if (typeof payload.sub !== 'string' || payload.sub.length === 0) {
    throw new Error('Invalid subject');
  }
  if (typeof payload.exp !== 'number' || payload.exp <= nowSec) {
    throw new Error('Token expired');
  }
  if (typeof payload.iat !== 'number' || payload.iat > nowSec + 60) {
    throw new Error('Invalid issued-at claim');
  }

  let keys = await jwksLoader(false);
  let jwk = keys.find((k) => k.kid === header.kid);
  if (!jwk) {
    keys = await jwksLoader(true);
    jwk = keys.find((k) => k.kid === header.kid);
  }
  if (!jwk) {
    throw new Error('Matching JWK not found');
  }

  const cryptoKey = await crypto.subtle.importKey(
    'jwk',
    jwk,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['verify'],
  );

  const signingInput = new TextEncoder().encode(`${headerB64}.${payloadB64}`);
  const signatureBytes = base64UrlToUint8Array(signatureB64);
  const valid = await crypto.subtle.verify(
    'RSASSA-PKCS1-v1_5',
    cryptoKey,
    signatureBytes,
    signingInput,
  );
  if (!valid) {
    throw new Error('Invalid JWT signature');
  }

  return { uid: payload.sub, email: payload.email || null };
}

export async function checkRateLimit(uid, env, nowMs = Date.now()) {
  const maxRequests = Math.max(1, Number(env.RATE_LIMIT_MAX || 30));
  const windowMs = Math.max(1000, Number(env.RATE_LIMIT_WINDOW_MS || 3600000));
  const windowBucket = Math.floor(nowMs / windowMs);
  const resetAtMs = (windowBucket + 1) * windowMs;
  const retryAfterSeconds = Math.max(1, Math.ceil((resetAtMs - nowMs) / 1000));

  const memKey = `${uid}:${windowBucket}`;
  const memEntry = memoryRateLimits.get(memKey) || { count: 0, resetAtMs };

  let kvCount = 0;
  const kvKey = `rl:${uid}:${windowBucket}`;
  if (env.RATE_LIMIT_KV) {
    const currentRaw = await env.RATE_LIMIT_KV.get(kvKey);
    kvCount = currentRaw ? Number(currentRaw) : 0;
  }

  const current = Math.max(memEntry.count, kvCount);
  if (current >= maxRequests) {
    return { allowed: false, remaining: 0, retryAfterSeconds };
  }

  const next = current + 1;
  memEntry.count = next;
  memoryRateLimits.set(memKey, memEntry);

  if (env.RATE_LIMIT_KV) {
    await env.RATE_LIMIT_KV.put(kvKey, String(next), {
      expirationTtl: Math.max(60, Math.ceil(windowMs / 1000) + 60),
    });
  }

  if (memoryRateLimits.size > 500) {
    for (const [k, v] of memoryRateLimits.entries()) {
      if (v.resetAtMs <= nowMs) memoryRateLimits.delete(k);
    }
  }

  return {
    allowed: true,
    remaining: Math.max(0, maxRequests - next),
    retryAfterSeconds,
  };
}

export function resetStateForTest() {
  memoryRateLimits.clear();
  memoryCooldowns.clear();
  providerLatencyEma.clear();
}

export function resetMemoryRateLimitsForTest() {
  resetStateForTest();
}

// ---------------- Provider Cooldowns ----------------

export async function isProviderCoolingDown(provider, env, nowMs = Date.now()) {
  const memUntil = memoryCooldowns.get(provider) || 0;
  if (memUntil > nowMs) return true;
  if (memUntil > 0 && memUntil <= nowMs) {
    memoryCooldowns.delete(provider);
  }
  if (env?.RATE_LIMIT_KV) {
    const raw = await env.RATE_LIMIT_KV.get(`cooldown:${provider}`);
    if (raw) {
      const untilMs = Number(raw);
      if (Number.isFinite(untilMs) && untilMs > nowMs) {
        memoryCooldowns.set(provider, untilMs);
        return true;
      }
    }
  }
  return false;
}

export async function setProviderCooldown(
  provider,
  seconds,
  env,
  nowMs = Date.now(),
) {
  const ttlSec = Math.max(10, Math.min(3600, Math.round(seconds)));
  const untilMs = nowMs + ttlSec * 1000;
  memoryCooldowns.set(provider, untilMs);
  if (env?.RATE_LIMIT_KV) {
    await env.RATE_LIMIT_KV.put(`cooldown:${provider}`, String(untilMs), {
      expirationTtl: Math.max(60, ttlSec),
    });
  }
  return ttlSec;
}

function parseRetryAfterSec(headerValue, fallbackSec) {
  if (!headerValue) return fallbackSec;
  const asNum = Number(headerValue);
  if (Number.isFinite(asNum) && asNum > 0) {
    return Math.max(10, Math.min(3600, Math.round(asNum)));
  }
  const asDate = Date.parse(headerValue);
  if (Number.isFinite(asDate)) {
    const diff = Math.ceil((asDate - Date.now()) / 1000);
    if (diff > 0) return Math.max(10, Math.min(3600, diff));
  }
  return fallbackSec;
}

// ---------------- Provider Eligibility ----------------

function isSafeOpenCodeModel(model) {
  if (!model || typeof model !== 'string' || !model.trim()) return false;
  return !BLOCKED_OPENCODE_MODEL_RE.test(model);
}

export function isProviderConfigured(providerSpec, env, { requireVision = false } = {}) {
  const { provider, modelOverride } = parseProviderTarget(providerSpec);
  if (requireVision && modelOverride && !isAllowedVisionModel(provider, modelOverride)) {
    return false;
  }
  switch (provider) {
    case 'gemini':
      return Boolean(env?.GEMINI_API_KEY);
    case 'cloudflare':
      return Boolean(env?.AI && typeof env.AI.run === 'function');
    case 'groq':
      if (!requireVision) {
        return Boolean(env?.GROQ_API_KEY);
      }
      // Text-only openai/gpt-oss-120b must NEVER receive prescription images;
      // require an explicitly configured allowlisted multimodal Groq model.
      const visionModel = modelOverride || String(env?.GROQ_VISION_MODEL || '').trim();
      return Boolean(
        env?.GROQ_API_KEY &&
          visionModel &&
          isAllowedVisionModel('groq', visionModel),
      );
    case 'opencode':
      // OpenCode stays dormant and excluded from vision routing;
      // it rejects external Worker calls (native-client-only free tier).
      return (
        !requireVision &&
        Boolean(env?.OPENCODE_API_KEY) &&
        isSafeOpenCodeModel(env?.OPENCODE_MODEL)
      );
    default:
      return false;
  }
}

function defaultModelForVisionProvider(provider, env) {
  if (provider === 'gemini') return env?.GEMINI_MODEL || 'gemini-3-flash-preview';
  if (provider === 'cloudflare') {
    return env?.CF_VISION_MODEL || '@cf/meta/llama-3.2-11b-vision-instruct';
  }
  if (provider === 'groq') return String(env?.GROQ_VISION_MODEL || '').trim();
  return '';
}

export function buildCandidateProviders(
  preferredProvider,
  allowFallback,
  env,
  { requireVision = false } = {},
) {
  const rawPref = typeof preferredProvider === 'string' ? preferredProvider.trim() : 'auto';
  const target = parseProviderTarget(rawPref);
  const isAuto = !rawPref || rawPref.toLowerCase() === 'auto';

  let order = [...PROVIDER_ORDER];
  if (!isAuto && target.provider && PROVIDER_ORDER.includes(target.provider)) {
    if (allowFallback === false) {
      order = [target.key];
    } else if (requireVision && target.modelOverride) {
      const rest = PROVIDER_ORDER.filter((p) => {
        if (p !== target.provider) return true;
        return defaultModelForVisionProvider(p, env) !== target.modelOverride;
      });
      order = [target.key, ...rest];
    } else {
      order = [target.key, ...order.filter((p) => p !== target.provider)];
    }
  } else if (!requireVision && isAuto) {
    const groqZdrConfirmed = String(env?.GROQ_ZDR_CONFIRMED || 'false').toLowerCase() === 'true';
    // Privacy gate: keep Groq strictly last-resort until owner confirms Zero Data Retention.
    // Latency EMA ordering applies only among primary providers (Gemini & Cloudflare),
    // plus Groq only if GROQ_ZDR_CONFIRMED === 'true'.
    const primaryPool = groqZdrConfirmed
      ? ['gemini', 'cloudflare', 'groq']
      : ['gemini', 'cloudflare'];
    const tailPool = groqZdrConfirmed ? ['opencode'] : ['groq', 'opencode'];

    const measuredPrimary = primaryPool.filter((p) => providerLatencyEma.has(p));
    let sortedPrimary = [...primaryPool];
    if (measuredPrimary.length >= 2) {
      sortedPrimary.sort((a, b) => {
        const la = providerLatencyEma.get(a);
        const lb = providerLatencyEma.get(b);
        if (la != null && lb != null) return la - lb;
        if (la != null) return -1;
        if (lb != null) return 1;
        return primaryPool.indexOf(a) - primaryPool.indexOf(b);
      });
    }
    order = [...sortedPrimary, ...tailPool];
  } else if (requireVision && isAuto) {
    // Vision Auto keeps Gemini -> Cloudflare primary and Groq Vision strictly last-resort
    // while GROQ_ZDR_CONFIRMED is false (and skips Groq completely if GROQ_VISION_MODEL is unset).
    order = ['gemini', 'cloudflare', 'groq'];
  }
  return order.filter((p) => isProviderConfigured(p, env, { requireVision }));
}

// ---------------- JSON Extraction Helper ----------------

export function extractJsonObject(rawText) {
  if (typeof rawText !== 'string') return null;
  const trimmed = rawText.trim();
  if (!trimmed) return null;

  try {
    return JSON.parse(trimmed);
  } catch {
    // Strip markdown code fences or locate first {...} block
  }

  const fenceMatch = trimmed.match(/```(?:json)?\s*([\s\S]*?)```/i);
  if (fenceMatch) {
    try {
      return JSON.parse(fenceMatch[1].trim());
    } catch {
      // continue
    }
  }

  const firstBrace = trimmed.indexOf('{');
  const lastBrace = trimmed.lastIndexOf('}');
  if (firstBrace >= 0 && lastBrace > firstBrace) {
    try {
      return JSON.parse(trimmed.slice(firstBrace, lastBrace + 1));
    } catch {
      return null;
    }
  }
  return null;
}

// ---------------- Individual Provider Adapters ----------------

function createProviderError(status, message, retryAfterSec = null, code = 'PROVIDER_ERROR') {
  const err = new Error(message);
  err.statusCode = status;
  err.retryAfterSec = retryAfterSec;
  err.code = code;
  return err;
}

function normalizeMessagesToOpenAi(systemPrompt, history, userPrompt, imagePart = null) {
  const messages = [];
  if (systemPrompt) {
    messages.push({ role: 'system', content: systemPrompt });
  }
  for (const h of history || []) {
    if (!h || typeof h.content !== 'string' || !h.content.trim()) continue;
    messages.push({
      role: h.isUser ? 'user' : 'assistant',
      content: h.content.trim(),
    });
  }
  if (imagePart) {
    const mime = imagePart.mimeType === 'image/jpg' ? 'image/jpeg' : imagePart.mimeType;
    messages.push({
      role: 'user',
      content: [
        { type: 'text', text: userPrompt },
        {
          type: 'image_url',
          image_url: { url: `data:${mime};base64,${imagePart.data}` },
        },
      ],
    });
  } else {
    messages.push({ role: 'user', content: userPrompt });
  }
  return messages;
}

function normalizeMessagesToGemini(history, userPrompt, imagePart = null) {
  const contents = [];
  for (const h of history || []) {
    if (!h || typeof h.content !== 'string' || !h.content.trim()) continue;
    contents.push({
      role: h.isUser ? 'user' : 'model',
      parts: [{ text: h.content.trim() }],
    });
  }
  const userParts = [{ text: userPrompt }];
  if (imagePart) {
    userParts.push({
      inlineData: {
        mimeType: imagePart.mimeType === 'image/jpg' ? 'image/jpeg' : imagePart.mimeType,
        data: imagePart.data,
      },
    });
  }
  contents.push({ role: 'user', parts: userParts });
  return contents;
}

async function callGeminiProvider(
  env,
  spec,
  timeoutMs,
  maxOutputTokens,
  fetchFn = fetch,
  modelOverride = null,
) {
  const primary = env.GEMINI_MODEL || 'gemini-3-flash-preview';
  const modelCandidates = modelOverride
    ? [modelOverride]
    : spec.imagePart
      ? Array.from(new Set([primary, 'gemini-2.5-flash']))
      : [primary];

  const payload = {
    contents: normalizeMessagesToGemini(spec.history, spec.userPrompt, spec.imagePart),
    generationConfig: {
      temperature: spec.temperature ?? 0.3,
      maxOutputTokens,
    },
  };
  if (spec.systemPrompt) {
    payload.systemInstruction = { parts: [{ text: spec.systemPrompt }] };
  }
  if (spec.jsonSchema) {
    payload.generationConfig.responseMimeType = 'application/json';
    payload.generationConfig.responseSchema = spec.jsonSchema;
  }

  let lastErr = null;
  for (const model of modelCandidates) {
    const reqPayload = model.includes('2.5-flash') || model.includes('3-flash')
      ? {
          ...payload,
          generationConfig: {
            ...payload.generationConfig,
            thinkingConfig: { thinkingBudget: 0 },
          },
        }
      : payload;

    const url = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(
      model,
    )}:generateContent?key=${encodeURIComponent(env.GEMINI_API_KEY)}`;

    let resp;
    try {
      resp = await fetchFn(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(reqPayload),
        signal: AbortSignal.timeout(
          spec.imagePart
            ? Math.min(timeoutMs, Number(env.GEMINI_VISION_TIMEOUT_MS || 5500))
            : timeoutMs,
        ),
      });
    } catch {
      lastErr = createProviderError(504, 'Gemini request timed out', null, 'TIMEOUT');
      continue;
    }

    if (!resp.ok) {
      const retryAfter =
        resp.status === 429
          ? parseRetryAfterSec(resp.headers?.get?.('retry-after'), null)
          : null;
      lastErr = createProviderError(
        resp.status,
        `Gemini HTTP ${resp.status}`,
        retryAfter,
        resp.status === 429 ? 'RATE_LIMIT' : 'HTTP_ERROR',
      );
      if (resp.status === 404 || resp.status === 429 || resp.status >= 500) {
        continue;
      }
      throw lastErr;
    }

    const json = await resp.json();
    const text =
      json?.candidates?.[0]?.content?.parts
        ?.map((p) => p.text || '')
        .join('')
        .trim() || '';
    if (!text) {
      lastErr = createProviderError(502, 'Gemini empty response', null, 'EMPTY');
      continue;
    }
    return { text, model };
  }
  throw lastErr || createProviderError(502, 'Gemini unavailable', null, 'HTTP_ERROR');
}

async function callCloudflareProvider(
  env,
  spec,
  timeoutMs,
  maxOutputTokens,
  modelOverride = null,
) {
  const isVision = Boolean(spec.imagePart);
  const model =
    modelOverride ||
    (isVision
      ? env.CF_VISION_MODEL || '@cf/meta/llama-3.2-11b-vision-instruct'
      : env.CF_TEXT_MODEL || '@cf/meta/llama-3.3-70b-instruct-fp8-fast');

  const cfVisionPrompt =
    'Read and transcribe all visible handwritten or printed text in this image verbatim, including any medicine names, dosages, strengths, and frequencies. Output ONLY valid JSON: {"rawText":"...","items":[{"name":"...","dosage":"...","frequency":"..."}]}. List only text that is clearly visible; do not invent unreadable items.';

  const buildVisionPayload = () => {
    const mime =
      spec.imagePart.mimeType === 'image/jpg'
        ? 'image/jpeg'
        : spec.imagePart.mimeType;
    const dataUri = `data:${mime};base64,${spec.imagePart.data}`;
    if (model.includes('moondream')) {
      return {
        task: 'query',
        image: dataUri,
        question: cfVisionPrompt,
        max_tokens: maxOutputTokens,
        temperature: spec.temperature ?? 0.1,
        reasoning: false,
      };
    }
    if (model.includes('llama-4') || model.includes('mistral-small-3.1')) {
      return {
        messages: [
          {
            role: 'user',
            content: [
              { type: 'text', text: cfVisionPrompt },
              { type: 'image_url', image_url: { url: dataUri } },
            ],
          },
        ],
        max_tokens: maxOutputTokens,
        temperature: spec.temperature ?? 0.1,
      };
    }
    return {
      prompt: cfVisionPrompt,
      image: Array.from(base64ToUint8Array(spec.imagePart.data)),
      max_tokens: maxOutputTokens,
      temperature: spec.temperature ?? 0.1,
    };
  };

  const runPromise = isVision
    ? env.AI.run(model, buildVisionPayload())
    : env.AI.run(model, {
        messages: normalizeMessagesToOpenAi(
          spec.systemPrompt,
          spec.history,
          spec.userPrompt,
        ),
        max_tokens: maxOutputTokens,
        temperature: spec.temperature ?? 0.3,
      });

  let timeoutHandle;
  const timeoutPromise = new Promise((_, reject) => {
    timeoutHandle = setTimeout(() => {
      reject(createProviderError(504, 'Workers AI timed out', null, 'TIMEOUT'));
    }, timeoutMs);
  });

  let result;
  try {
    result = await Promise.race([runPromise, timeoutPromise]);
  } catch (err) {
    if (err?.statusCode) throw err;
    const msg = String(err?.message || '');
    // User explicitly approved accepting the one-time Meta Llama Vision Community License.
    if (isVision && msg.includes('5016') && /agree/i.test(msg)) {
      console.log(JSON.stringify({ event: 'cf_ai_license_agree', model }));
      try {
        await env.AI.run(model, { prompt: 'agree' });
      } catch (agreeErr) {
        console.log(JSON.stringify({ event: 'cf_ai_agree_response', detail: String(agreeErr?.message || '').slice(0, 160) }));
      }
      try {
        result = await env.AI.run(model, buildVisionPayload());
      } catch (retryErr) {
        const retryMsg = String(retryErr?.message || '');
        console.log(JSON.stringify({ event: 'cf_ai_retry_error', model, detail: retryMsg.slice(0, 160) }));
        throw createProviderError(502, 'Workers AI error after license', null, 'PROVIDER_ERROR');
      }
    } else {
      console.log(JSON.stringify({ event: 'cf_ai_error', model, detail: msg.slice(0, 160) }));
      const isQuota = /429|quota|neuron|limit/i.test(msg);
      throw createProviderError(
        isQuota ? 429 : 502,
        isQuota ? 'Workers AI quota reached' : 'Workers AI error',
        null,
        isQuota ? 'RATE_LIMIT' : 'PROVIDER_ERROR',
      );
    }
  } finally {
    clearTimeout(timeoutHandle);
  }

  const text = String(
    result?.response ??
      result?.answer ??
      result?.result?.response ??
      result?.result?.answer ??
      result?.choices?.[0]?.message?.content ??
      '',
  ).trim();
  if (!text) {
    throw createProviderError(502, 'Workers AI empty response', null, 'EMPTY');
  }
  return { text, model };
}

async function callOpenAiCompatibleProvider({
  providerName,
  endpoint,
  apiKey,
  model,
  spec,
  timeoutMs,
  maxOutputTokens,
  fetchFn = fetch,
}) {
  const payload = {
    model,
    messages: normalizeMessagesToOpenAi(
      spec.systemPrompt,
      spec.history,
      spec.userPrompt,
      spec.imagePart,
    ),
    temperature: spec.temperature ?? 0.3,
    max_tokens: maxOutputTokens,
  };
  if (spec.expectJson && !spec.imagePart) {
    payload.response_format = { type: 'json_object' };
  }

  let resp;
  try {
    resp = await fetchFn(endpoint, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${apiKey}`,
      },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch {
    throw createProviderError(504, `${providerName} request timed out`, null, 'TIMEOUT');
  }

  if (!resp.ok) {
    const retryAfter =
      resp.status === 429
        ? parseRetryAfterSec(resp.headers?.get?.('retry-after'), null)
        : null;
    throw createProviderError(
      resp.status,
      `${providerName} HTTP ${resp.status}`,
      retryAfter,
      resp.status === 429 ? 'RATE_LIMIT' : 'HTTP_ERROR',
    );
  }

  const json = await resp.json();
  const text = String(json?.choices?.[0]?.message?.content || '').trim();
  if (!text) {
    throw createProviderError(502, `${providerName} empty response`, null, 'EMPTY');
  }
  return { text, model };
}

async function invokeProvider(providerSpec, env, spec, timeoutMs, maxOutputTokens, deps) {
  const { key, provider, modelOverride } = parseProviderTarget(providerSpec);
  if (deps?.adapters?.[key]) {
    return deps.adapters[key](spec, env);
  }
  if (deps?.adapters?.[provider]) {
    return deps.adapters[provider](spec, env);
  }
  const fetchFn = deps?.fetch || fetch;
  switch (provider) {
    case 'gemini':
      return callGeminiProvider(env, spec, timeoutMs, maxOutputTokens, fetchFn, modelOverride);
    case 'cloudflare':
      return callCloudflareProvider(env, spec, timeoutMs, maxOutputTokens, modelOverride);
    case 'groq': {
      const model = spec.imagePart
        ? modelOverride || String(env.GROQ_VISION_MODEL || '').trim()
        : env.GROQ_MODEL || 'openai/gpt-oss-120b';
      if (spec.imagePart && (!model || !isAllowedVisionModel('groq', model))) {
        throw createProviderError(
          400,
          'Groq vision model is not configured',
          null,
          'NO_VISION_MODEL',
        );
      }
      return callOpenAiCompatibleProvider({
        providerName: 'Groq',
        endpoint: 'https://api.groq.com/openai/v1/chat/completions',
        apiKey: env.GROQ_API_KEY,
        model,
        spec,
        timeoutMs,
        maxOutputTokens,
        fetchFn,
      });
    }
    case 'opencode':
      return callOpenAiCompatibleProvider({
        providerName: 'OpenCode',
        endpoint:
          env.OPENCODE_BASE_URL || 'https://opencode.ai/zen/v1/chat/completions',
        apiKey: env.OPENCODE_API_KEY,
        model: env.OPENCODE_MODEL,
        spec,
        timeoutMs,
        maxOutputTokens,
        fetchFn,
      });
    default:
      throw createProviderError(400, 'Unknown provider', null, 'UNKNOWN_PROVIDER');
  }
}

// ---------------- Shared Failover Runner ----------------

export function localizedUnavailableMessage(language, { visionOnly = false } = {}) {
  if (visionOnly) {
    return language === 'ar'
      ? 'خدمة قراءة الوصفات الطبية غير متاحة مؤقتًا الآن. يرجى إعادة المحاولة بعد قليل أو إدخال البيانات يدويًا.'
      : 'Prescription scanning is temporarily unavailable right now. Please retry shortly or enter details manually.';
  }
  return language === 'ar'
    ? 'خدمات الذكاء الاصطناعي غير متاحة مؤقتًا حاليًا. يرجى المحاولة مرة أخرى بعد قليل.'
    : 'AI services are temporarily unavailable right now. Please try again shortly.';
}

export async function runProviderChain({
  env,
  feature,
  language,
  spec,
  preferredProvider = 'auto',
  allowFallback = true,
  requireVision = false,
  validateOutput = null,
  deps = {},
}) {
  const nowFn = deps.now || Date.now;
  const baseTimeoutMs = Math.max(2000, Number(env.PROVIDER_TIMEOUT_MS || 4500));
  const totalBudgetMs = requireVision
    ? Math.max(6000, Number(env.VISION_TOTAL_BUDGET_MS || 14000))
    : Math.max(4000, Number(env.TEXT_TOTAL_BUDGET_MS || 9500));
  const visionPerProviderMs = Math.max(4000, Number(env.VISION_TIMEOUT_MS || 8500));
  const geminiVisionCapMs = Math.max(2500, Number(env.GEMINI_VISION_TIMEOUT_MS || 5500));
  const chainStartMs = nowFn();
  const rateLimitCooldownSec = Math.max(
    10,
    Number(env.COOLDOWN_RATE_LIMIT_SEC || 600),
  );
  const errorCooldownSec = Math.max(10, Number(env.COOLDOWN_ERROR_SEC || 120));
  const visionTimeoutCooldownSec = Math.max(
    30,
    Number(env.COOLDOWN_VISION_TIMEOUT_SEC || 300),
  );
  const defaultMaxTokens = feature === 'check_interactions'
    ? Number(env.MAX_INTERACTION_TOKENS || 768)
    : feature === 'analyze_prescription_stage1'
      ? Number(env.MAX_VISION_TOKENS || 512)
      : feature === 'analyze_prescription_stage2'
        ? Number(env.MAX_STAGE2_TOKENS || 450)
        : Number(env.MAX_OUTPUT_TOKENS || 768);
  const maxOutputTokens = Math.max(128, Math.min(2048, defaultMaxTokens));
  const logger = deps.logger || ((entry) => console.log(JSON.stringify(entry)));

  const candidates = buildCandidateProviders(preferredProvider, allowFallback, env, {
    requireVision,
  });

  if (candidates.length === 0) {
    const err = new Error(
      localizedUnavailableMessage(language, { visionOnly: requireVision }),
    );
    err.statusCode = 503;
    err.code = requireVision ? 'NO_VISION_PROVIDER' : 'ALL_PROVIDERS_UNAVAILABLE';
    throw err;
  }

  let attempts = 0;
  for (const candidateSpec of candidates) {
    const target = parseProviderTarget(candidateSpec);
    const providerKey = target.key;
    const providerName = target.provider;
    const nowMs = nowFn();
    const elapsedTotalMs = Math.max(0, nowMs - chainStartMs);
    const remainingBudgetMs = totalBudgetMs - elapsedTotalMs;
    if (attempts > 0 && remainingBudgetMs < 1200) {
      logger({
        event: 'ai_attempt',
        feature,
        provider: providerKey,
        status: 'BUDGET_EXHAUSTED',
        latencyMs: 0,
      });
      break;
    }

    const cooling = await isProviderCoolingDown(providerKey, env, nowMs);
    if (cooling) {
      logger({
        event: 'ai_attempt',
        feature,
        provider: providerKey,
        status: 'COOLDOWN_SKIP',
        latencyMs: 0,
      });
      continue;
    }

    const perProviderCap = requireVision
      ? (providerName === 'gemini' ? geminiVisionCapMs : visionPerProviderMs)
      : baseTimeoutMs;
    const attemptTimeoutMs = Math.max(1200, Math.min(perProviderCap, remainingBudgetMs));

    attempts += 1;
    const startMs = nowFn();
    try {
      const result = await invokeProvider(
        providerKey,
        env,
        spec,
        attemptTimeoutMs,
        maxOutputTokens,
        deps,
      );
      const latencyMs = Math.max(0, nowFn() - startMs);
      recordProviderLatency(providerName, latencyMs);

      if (validateOutput) {
        const validated = validateOutput(result.text);
        if (!validated) {
          logger({
            event: 'ai_attempt',
            feature,
            provider: providerName,
            model: result.model,
            status: 'INVALID_JSON',
            latencyMs,
          });
          continue;
        }
        logger({
          event: 'ai_attempt',
          feature,
          provider: providerName,
          model: result.model,
          status: 200,
          latencyMs,
        });
        return {
          data: validated,
          provider: providerName,
          model: result.model,
          latencyMs,
          attempts,
          failoverUsed: attempts > 1,
        };
      }

      logger({
        event: 'ai_attempt',
        feature,
        provider: providerName,
        model: result.model,
        status: 200,
        latencyMs,
      });
      return {
        text: result.text,
        provider: providerName,
        model: result.model,
        latencyMs,
        attempts,
        failoverUsed: attempts > 1,
      };
    } catch (err) {
      const latencyMs = Math.max(0, nowFn() - startMs);
      const status = Number(err?.statusCode || 502);
      const isQuotaOrRate =
        status === 429 ||
        err?.code === 'RATE_LIMIT' ||
        /429|quota|rate limit/i.test(String(err?.message || ''));

      if (isQuotaOrRate) {
        const cooldownSec = err?.retryAfterSec || rateLimitCooldownSec;
        await setProviderCooldown(providerKey, cooldownSec, env, nowFn());
      } else if (status === 401 || status === 403 || status >= 500 || status === 504 || err?.code === 'TIMEOUT') {
        const isVisionTimeout = requireVision && (status === 504 || err?.code === 'TIMEOUT');
        await setProviderCooldown(
          providerKey,
          status === 401 || status === 403
            ? rateLimitCooldownSec
            : isVisionTimeout
              ? visionTimeoutCooldownSec
              : errorCooldownSec,
          env,
          nowFn(),
        );
      }

      logger({
        event: 'ai_attempt',
        feature,
        provider: providerName,
        status,
        code: err?.code || 'ERROR',
        latencyMs,
      });
    }
  }

  const finalErr = new Error(
    localizedUnavailableMessage(language, { visionOnly: requireVision }),
  );
  finalErr.statusCode = 503;
  finalErr.code = requireVision
    ? 'NO_VISION_PROVIDER'
    : 'ALL_PROVIDERS_UNAVAILABLE';
  throw finalErr;
}

// ---------------- Safety Copy & Validators ----------------

function safetyDisclaimer(lang) {
  return lang === 'ar'
    ? 'نتائج الذكاء الاصطناعي للمعلومات فقط ولا تُعد تشخيصًا طبيًا. استشر الصيدلي أو الطبيب المختص دائمًا.'
    : 'AI results are for informational purposes only and do not constitute a medical diagnosis. Always consult a licensed pharmacist or physician.';
}

export function validateInteractionsPayload(parsed, lang) {
  if (!parsed || typeof parsed !== 'object' || !Array.isArray(parsed.interactions)) {
    return null;
  }
  const normalized = [];
  for (const item of parsed.interactions) {
    if (!item || typeof item !== 'object') return null;
    const medicines = Array.isArray(item.medicines)
      ? item.medicines.map((m) => String(m).trim()).filter(Boolean)
      : [];
    const severity = String(item.severity || '').toLowerCase().trim();
    const description = String(item.description || '').trim();
    const recommendation = String(item.recommendation || '').trim();
    if (
      medicines.length === 0 ||
      !VALID_SEVERITIES.has(severity) ||
      !description ||
      !recommendation
    ) {
      return null;
    }
    const toStrList = (val) =>
      Array.isArray(val)
        ? val.map((x) => String(x).trim()).filter(Boolean)
        : [];
    normalized.push({
      medicines,
      severity,
      description,
      sideEffectsMedA: toStrList(item.sideEffectsMedA),
      sideEffectsMedB: toStrList(item.sideEffectsMedB),
      combinedSideEffects: toStrList(item.combinedSideEffects),
      warnings: toStrList(item.warnings),
      recommendation,
      whenToSeekHelp: String(item.whenToSeekHelp || '').trim(),
    });
  }
  return {
    interactions: normalized,
    disclaimer: safetyDisclaimer(lang),
  };
}

const REFUSAL_BOILERPLATE_RE =
  /(i don'?t have the capability|cannot perform ocr|unable to (read|extract|view|process) (this |the )?(image|prescription)|as an ai|i am an ai language model|large language model,?\s*i)/i;

export function sanitizeExtractedText(raw) {
  if (typeof raw !== 'string') return '';
  let text = raw
    .replace(/<think>[\s\S]*?<\/think>/gi, '')
    .replace(/```(?:json)?/gi, '')
    .replace(/```/g, '')
    .trim();
  if (!text) return '';

  // Try extracting string field even from truncated JSON like {"rawText":"...\n
  const keyMatch = text.match(
    /"(?:rawText|extractedText|text|transcription)"\s*:\s*"((?:\\.|[^"\\])*)/i,
  );
  if (keyMatch && keyMatch[1]) {
    text = keyMatch[1]
      .replace(/\\n/g, '\n')
      .replace(/\\r/g, '')
      .replace(/\\t/g, ' ')
      .replace(/\\"/g, '"')
      .replace(/\\\\/g, '\\')
      .trim();
  }

  // Strip leftover JSON structural tokens if text still looks like raw JSON payload
  if (/^\s*[\[{]/.test(text) || /"(?:rawText|items|medicines|notes|dosage|frequency)"\s*:/i.test(text)) {
    text = text
      .replace(/"(?:rawText|extractedText|text|items|medicines|notes|dosage|frequency|strength|form)"\s*:/gi, '')
      .replace(/[{}\[\]]/g, ' ')
      .replace(/\\n/g, '\n')
      .replace(/\\"/g, '"')
      .replace(/^\s*,+\s*|\s*,+\s*$/gm, '')
      .replace(/[ \t]{2,}/g, ' ')
      .trim();
  }

  return text;
}

export function isRefusalOrJunkText(text) {
  if (!text || typeof text !== 'string') return true;
  const cleaned = text.trim();
  if (cleaned.length < 3) return true;
  if (REFUSAL_BOILERPLATE_RE.test(cleaned)) return true;
  // Reject strings that contain only punctuation/braces/quotes
  if (!/[a-zA-Z\u0600-\u06FF0-9]/.test(cleaned)) return true;
  return false;
}

function parseMedicinesFromPlainText(rawText) {
  if (!rawText || typeof rawText !== 'string') return [];
  const lines = rawText
    .split(/\r?\n/)
    .map((l) => l.replace(/^[\s\-•*0-9.)]+/, '').trim())
    .filter((l) => l.length >= 3 && l.length <= 120);
  const rxHint =
    /(\d+\s*(mg|g|mcg|ml|iu|%|مجم|ملغ|جم|مل|وحدة)|\b(tab(let)?s?|cap(sule)?s?|syrup|cream|ointment|drops?|spray|inj(ection)?|sachet|once|twice|daily|bid|tid|qid|od|prn)\b|(أقراص|قرص|كبسولة|كبسولات|شراب|كريم|مرهم|نقط|بخاخ|حقن|أمبول|كيس|مرة يوميًا|مرتين يوميًا|ثلاث مرات|قبل الأكل|بعد الأكل|عند اللزوم))/i;
  const parsed = [];
  for (const line of lines) {
    if (rxHint.test(line)) {
      const strengthMatch = line.match(
        /(\d+(?:\.\d+)?\s*(?:mg|g|mcg|ml|iu|%|مجم|ملغ|جم|مل|وحدة))/i,
      );
      const formMatch = line.match(
        /(\b(?:tablet|tab|capsule|cap|syrup|cream|ointment|drops?|spray|injection|inj|sachet)s?\b|أقراص|قرص|كبسولة|كبسولات|شراب|كريم|مرهم|نقط|بخاخ|حقن|أمبول|كيس)/i,
      );
      parsed.push({
        name: line,
        strength: strengthMatch?.[1] || '',
        form: formMatch?.[1] || '',
        dosage: [strengthMatch?.[1], formMatch?.[1]].filter(Boolean).join(' '),
        frequency: '',
      });
    }
  }
  return parsed.slice(0, 12);
}

export function validatePrescriptionPayload(parsed, lang, { plainTextFallback = false } = {}) {
  if (!parsed || typeof parsed !== 'object') {
    return null;
  }
  const rawItems = Array.isArray(parsed.items) ? parsed.items : [];
  const items = [];
  for (const item of rawItems) {
    if (typeof item === 'string') {
      const s = sanitizeExtractedText(item);
      if (s && !isRefusalOrJunkText(s)) {
        items.push({ name: s, strength: '', form: '', dosage: '', frequency: '' });
      }
      continue;
    }
    if (!item || typeof item !== 'object') continue;
    const name = sanitizeExtractedText(String(item.name || item.medicine || ''));
    const strength = String(item.strength || '').trim();
    const form = String(item.form || item.dosageForm || '').trim();
    const dosage = String(item.dosage || [strength, form].filter(Boolean).join(' ')).trim();
    const frequency = String(item.frequency || '').trim();
    if (!name || isRefusalOrJunkText(name)) continue;
    items.push({ name, strength, form, dosage, frequency });
  }
  const rawText = sanitizeExtractedText(
    String(parsed.rawText || parsed.extractedText || parsed.text || ''),
  );
  const notes = sanitizeExtractedText(String(parsed.notes || ''));

  if (isRefusalOrJunkText(rawText) && items.length === 0) return null;

  const finalItems = items.length > 0 ? items : parseMedicinesFromPlainText(rawText);
  if (isRefusalOrJunkText(rawText) && finalItems.length === 0) return null;

  const medicines = finalItems.map((i) =>
    [i.name, i.dosage, i.frequency].filter(Boolean).join(' • '),
  );
  return {
    isDraft: true,
    verifiedByPharmacist: false,
    requiresPharmacistVerification: true,
    plainTextFallback: plainTextFallback || (items.length === 0 && finalItems.length > 0),
    rawText,
    notes,
    items: finalItems,
    medicines,
    warning:
      lang === 'ar'
        ? 'قراءة غير مؤكدة بالذكاء الاصطناعي — قد تحتوي على أخطاء وليست وصفة طبية مؤكدة أو نصيحة طبية.'
        : 'Unverified AI reading — may contain reading errors and is not a confirmed prescription or medical advice.',
  };
}

export function buildAiAssistantSystemPrompt(language) {
  return [
    'You are Pharma AI, a helpful clinical pharmacist assistant.',
    'Provide general medication information only. This is NOT a medical diagnosis.',
    'Always advise consulting a licensed pharmacist or doctor before starting, stopping, or changing any treatment.',
    'STRICTLY refuse to prescribe medications or recommend starting, stopping, switching, tapering, or changing any dose.',
    'For psychiatric and neurological medicines (such as antidepressants, antipsychotics, mood stabilizers, and anxiolytics), NEVER recommend starting, stopping, switching, or changing doses; warn against stopping abruptly; and always encourage follow-up with the treating psychiatrist.',
    'If a user expresses self-harm intent, suicidal thoughts, or immediate distress, respond supportively with empathy and urge immediate contact with local emergency services, a trusted family member, a crisis helpline, or their psychiatrist.',
    language === 'ar'
      ? 'Respond clearly in Arabic.'
      : 'Respond clearly in English.',
  ].join(' ');
}

// ---------------- Endpoint Handlers ----------------

async function handleAiAssistant(body, env, deps) {
  const message = typeof body?.message === 'string' ? body.message.trim() : '';
  const language = body?.language === 'ar' ? 'ar' : 'en';
  const history = Array.isArray(body?.history) ? body.history.slice(-10) : [];
  const preferredProvider =
    typeof body?.preferredProvider === 'string' ? body.preferredProvider : 'auto';
  const allowFallback = body?.allowFallback !== false;

  if (!message) {
    return jsonResponse({ error: 'message is required' }, 400);
  }

  const out = await runProviderChain({
    env,
    feature: 'ai_assistant',
    language,
    preferredProvider,
    allowFallback,
    spec: {
      systemPrompt: buildAiAssistantSystemPrompt(language),
      history,
      userPrompt: message,
      temperature: 0.3,
    },
    deps,
  });

  return jsonResponse({
    reply: out.text,
    disclaimer: safetyDisclaimer(language),
    language,
    provider: out.provider,
    model: out.model,
    latencyMs: out.latencyMs,
    failoverUsed: out.failoverUsed,
  });
}

async function handleCheckInteractions(body, env, deps) {
  const language = body?.language === 'ar' ? 'ar' : 'en';
  const medicines = Array.isArray(body?.medicines)
    ? body.medicines.map((m) => String(m).trim()).filter(Boolean)
    : [];
  const preferredProvider =
    typeof body?.preferredProvider === 'string' ? body.preferredProvider : 'auto';
  const allowFallback = body?.allowFallback !== false;

  if (medicines.length < 2) {
    return jsonResponse(
      { error: 'At least 2 medicine names are required' },
      400,
    );
  }

  const prompt = [
    `Analyze potential drug-drug interactions among: ${medicines.join(', ')}.`,
    'Return ONLY a valid JSON object with key "interactions" (an array of objects).',
    'Each object must have keys: "medicines" (array of strings), "severity" (strictly "mild", "moderate", or "severe"), "description" (what happens together), "sideEffectsMedA" (array of common side effects of medicine 1), "sideEffectsMedB" (array of common side effects of medicine 2), "combinedSideEffects" (array of combined/overlapping risks), "warnings" (array of key warnings), "recommendation" (what to do), and "whenToSeekHelp" (urgent warning signs).',
    'Keep psychiatry safety rules strict: never advise starting, stopping, or changing psychiatric doses abruptly.',
    language === 'ar'
      ? 'Write all text values in clear Arabic.'
      : 'Write all text values in clear English.',
  ].join(' ');

  const out = await runProviderChain({
    env,
    feature: 'check_interactions',
    language,
    preferredProvider,
    allowFallback,
    spec: {
      systemPrompt:
        'You are a clinical pharmacology assistant. Output ONLY valid JSON matching the requested schema. No markdown fences or extra commentary.',
      userPrompt: prompt,
      temperature: 0.1,
      expectJson: true,
      jsonSchema: {
        type: 'OBJECT',
        properties: {
          interactions: {
            type: 'ARRAY',
            items: {
              type: 'OBJECT',
              properties: {
                medicines: { type: 'ARRAY', items: { type: 'STRING' } },
                severity: {
                  type: 'STRING',
                  enum: ['mild', 'moderate', 'severe'],
                },
                description: { type: 'STRING' },
                recommendation: { type: 'STRING' },
              },
              required: [
                'medicines',
                'severity',
                'description',
                'recommendation',
              ],
            },
          },
        },
        required: ['interactions'],
      },
    },
    validateOutput: (rawText) => {
      const parsed = extractJsonObject(rawText);
      if (!parsed) return null;
      return validateInteractionsPayload(parsed, language);
    },
    deps,
  });

  return jsonResponse({
    ...out.data,
    provider: out.provider,
    model: out.model,
    latencyMs: out.latencyMs,
    failoverUsed: out.failoverUsed,
  });
}

async function handleAnalyzePrescription(body, env, deps) {
  const language = body?.language === 'ar' ? 'ar' : 'en';
  const imageBase64 =
    typeof body?.imageBase64 === 'string' ? body.imageBase64.trim() : '';
  const mimeType =
    typeof body?.mimeType === 'string' ? body.mimeType.toLowerCase().trim() : '';
  const preferredProvider =
    typeof body?.preferredProvider === 'string' ? body.preferredProvider : 'auto';
  const allowFallback = body?.allowFallback !== false;

  if (!imageBase64 || !ALLOWED_IMAGE_MIME_TYPES.has(mimeType)) {
    return jsonResponse(
      { error: 'Valid imageBase64 and mimeType (jpeg/png/webp) are required' },
      400,
    );
  }
  if (imageBase64.length > 8 * 1024 * 1024) {
    return jsonResponse({ error: 'Image payload exceeds limit' }, 413);
  }

  const logger = deps.logger || ((entry) => console.log(JSON.stringify(entry)));
  const rawPreferred =
    typeof body?.preferredProvider === 'string'
      ? body.preferredProvider.trim()
      : 'auto';
  // Stage 1 accepts Auto, allowlisted providers (Gemini/Cloudflare/Groq vision),
  // or allowlisted provider:model overrides only.
  const visionPreferred = isAllowedVisionPreference(rawPreferred);

  const stage1Prompt = [
    'Transcribe ALL readable handwritten or printed text from this image accurately.',
    'Do not invent unreadable text. Include any medicine names, strengths, dosage forms, dosing instructions, and notes exactly as visible.',
    'Return ONLY a valid JSON object with keys: "rawText" (string), "notes" (string), and "items" (array of objects with "name", "strength", "form", "dosage", "frequency").',
    language === 'ar'
      ? 'Keep drug names accurately as written and preserve Arabic instructions verbatim.'
      : 'Use clear English dosage, form, and frequency labels.',
  ].join(' ');

  // Stage 1: Vision transcription with strict quality gate (fail over on junk/refusal/unparseable/empty)
  const stage1 = await runProviderChain({
    env,
    feature: 'analyze_prescription_stage1',
    language,
    preferredProvider: visionPreferred,
    allowFallback,
    requireVision: true,
    spec: {
      systemPrompt:
        'You are a careful pharmacy text-transcription assistant. Output clean JSON only with no markdown fences.',
      userPrompt: stage1Prompt,
      imagePart: { mimeType, data: imageBase64 },
      temperature: 0.1,
      expectJson: true,
      jsonSchema: {
        type: 'OBJECT',
        properties: {
          rawText: { type: 'STRING' },
          notes: { type: 'STRING' },
          items: {
            type: 'ARRAY',
            items: {
              type: 'OBJECT',
              properties: {
                name: { type: 'STRING' },
                strength: { type: 'STRING' },
                form: { type: 'STRING' },
                dosage: { type: 'STRING' },
                frequency: { type: 'STRING' },
              },
              required: ['name'],
            },
          },
        },
        required: ['rawText', 'items'],
      },
    },
    validateOutput: (rawText) => {
      const parsed = extractJsonObject(rawText);
      if (parsed) {
        const clean = validatePrescriptionPayload(parsed, language);
        if (clean && !isRefusalOrJunkText(clean.rawText)) {
          return clean;
        }
        return null;
      }
      const sanitized = sanitizeExtractedText(rawText);
      if (isRefusalOrJunkText(sanitized)) return null;
      return validatePrescriptionPayload(
        { rawText: sanitized, notes: '', items: [] },
        language,
        { plainTextFallback: true },
      );
    },
    deps,
  });

  logger({
    event: 'prescription_stage1',
    provider: stage1.provider,
    model: stage1.model,
    qualityGate: 'PASS',
    itemsCount: stage1.data.items.length,
    latencyMs: stage1.latencyMs,
  });

  let finalData = stage1.data;
  let stage2Used = false;
  let structuringProvider = null;
  let structuringModel = null;

  // Stage 2: Text-only structuring (NEVER sends the image!) via text failover chain (Gemini -> CF -> Groq)
  // Run when Stage 1 returned plain text or found no structured medicines from readable text.
  if (
    finalData.rawText.length > 0 &&
    (finalData.items.length === 0 || finalData.plainTextFallback)
  ) {
    try {
      const stage2Prompt = [
        'Parse the following transcribed prescription text into structured JSON.',
        'Extract ALL medicine names (Arabic or English), strengths (e.g. 500 mg, 1 g, 500 مجم), dosage forms (tablet/capsule/syrup/قرص/شراب), frequencies (including Arabic instructions like مرتين يوميًا or بعد الأكل), and clinical notes.',
        'Do NOT invent medicines not present in the text.',
        'Return ONLY valid JSON: {"rawText":"...","notes":"...","items":[{"name":"...","strength":"...","form":"...","dosage":"...","frequency":"..."}]}.',
        '',
        'TRANSCRIBED TEXT:',
        finalData.rawText,
      ].join('\n');

      const stage2 = await runProviderChain({
        env,
        feature: 'analyze_prescription_stage2',
        language,
        preferredProvider: 'auto',
        allowFallback: true,
        requireVision: false,
        spec: {
          systemPrompt:
            'You are a clinical pharmacy text parser. Extract structured medicine fields from plain text only. Output valid JSON only.',
          userPrompt: stage2Prompt,
          temperature: 0.1,
          expectJson: true,
        },
        validateOutput: (rawText) => {
          const parsed = extractJsonObject(rawText);
          if (!parsed) return null;
          return validatePrescriptionPayload(parsed, language);
        },
        deps,
      });

      stage2Used = true;
      structuringProvider = stage2.provider;
      structuringModel = stage2.model;
      finalData = {
        ...stage2.data,
        rawText: stage2.data.rawText || finalData.rawText,
        notes: stage2.data.notes || finalData.notes,
        plainTextFallback: false,
      };
      logger({
        event: 'prescription_stage2',
        provider: stage2.provider,
        model: stage2.model,
        qualityGate: 'PASS',
        itemsCount: finalData.items.length,
        latencyMs: stage2.latencyMs,
      });
    } catch {
      logger({
        event: 'prescription_stage2',
        qualityGate: 'FALLBACK_REGEX',
      });
    }
  }

  return jsonResponse({
    ...finalData,
    provider: stage1.provider,
    model: stage1.model,
    latencyMs: stage1.latencyMs,
    failoverUsed: stage1.failoverUsed,
    stage2Used,
    structuringProvider,
    structuringModel,
  });
}

export async function handleRequest(request, env, deps = {}) {
  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: corsHeaders() });
  }

  const url = new URL(request.url);
  const path = url.pathname;
  if (
    path !== '/ai-assistant' &&
    path !== '/check-interactions' &&
    path !== '/analyze-prescription'
  ) {
    return jsonResponse({ error: 'Not found' }, 404);
  }

  if (request.method !== 'POST') {
    return jsonResponse({ error: 'Method not allowed' }, 405);
  }

  const authHeader = request.headers.get('Authorization') || '';
  if (!authHeader.startsWith('Bearer ')) {
    return jsonResponse({ error: 'Missing Bearer token' }, 401);
  }
  const idToken = authHeader.slice(7).trim();

  let verifiedUser;
  try {
    const projectId = env.FIREBASE_PROJECT_ID || 'pharma-ai-7595a';
    const tokenVerifier = deps.verifyToken || verifyFirebaseIdToken;
    verifiedUser = await tokenVerifier(idToken, projectId);
  } catch {
    return jsonResponse({ error: 'Invalid or expired Firebase ID token' }, 401);
  }

  const rate = await checkRateLimit(verifiedUser.uid, env);
  if (!rate.allowed) {
    return jsonResponse(
      {
        error: 'Rate limit exceeded. Please try again later.',
        code: 'RATE_LIMITED',
        retryAfterSeconds: rate.retryAfterSeconds,
      },
      429,
      {
        'Retry-After': String(rate.retryAfterSeconds),
        'X-RateLimit-Remaining': '0',
      },
    );
  }

  let body;
  try {
    body = await request.json();
  } catch {
    return jsonResponse({ error: 'Invalid JSON request body' }, 400);
  }

  try {
    let response;
    if (path === '/ai-assistant') {
      response = await handleAiAssistant(body, env, deps);
    } else if (path === '/check-interactions') {
      response = await handleCheckInteractions(body, env, deps);
    } else {
      response = await handleAnalyzePrescription(body, env, deps);
    }
    response.headers.set('X-RateLimit-Remaining', String(rate.remaining));
    return response;
  } catch (err) {
    const status = err?.statusCode || 503;
    return jsonResponse(
      {
        error:
          err?.message ||
          localizedUnavailableMessage(body?.language === 'ar' ? 'ar' : 'en'),
        code: err?.code || 'ALL_PROVIDERS_UNAVAILABLE',
      },
      status,
    );
  }
}

export default {
  async fetch(request, env) {
    return handleRequest(request, env);
  },
};
