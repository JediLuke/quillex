/**
 * Sample JavaScript for exercising Quillex highlighting and folding.
 *
 * Uses the "JavaScript (Babel)" syntect grammar. Deliberately mixes
 * template literals, regexes, async/await, classes and deeply nested
 * object literals so folding has real structure to work with.
 */

'use strict';

const MAX_RETRIES = 5;
const BACKOFF_MS = 250;
const HEX = 0xff00ff;
const BIG = 9_007_199_254_740_991n;
const RATIO = 1.618033988749;

const ENDPOINTS = {
  api: {
    v1: {
      users: {
        list: '/api/v1/users',
        detail: (id) => `/api/v1/users/${id}`,
        search: (q, { limit = 25, offset = 0 } = {}) =>
          `/api/v1/users?q=${encodeURIComponent(q)}&limit=${limit}&offset=${offset}`,
      },
      posts: {
        list: '/api/v1/posts',
        detail: (id) => `/api/v1/posts/${id}`,
      },
    },
    v2: {
      graph: '/api/v2/graph',
    },
  },
  health: '/healthz',
};

const SLUG_PATTERN = /^[a-z0-9]+(?:-[a-z0-9]+)*$/u;

class HttpError extends Error {
  constructor(status, body) {
    super(`HTTP ${status}`);
    this.name = 'HttpError';
    this.status = status;
    this.body = body;
  }

  get retryable() {
    return this.status >= 500 || this.status === 429;
  }
}

/**
 * Fetch with a naive exponential backoff — no jitter, don't ship this.
 */
async function fetchWithRetry(url, options = {}) {
  let lastError = null;

  for (let attempt = 0; attempt < MAX_RETRIES; attempt += 1) {
    try {
      const response = await fetch(url, {
        ...options,
        headers: {
          Accept: 'application/json',
          ...(options.headers ?? {}),
        },
      });

      if (!response.ok) {
        const body = await response.text();
        throw new HttpError(response.status, body);
      }

      return await response.json();
    } catch (error) {
      lastError = error;

      if (error instanceof HttpError && !error.retryable) {
        throw error;
      }

      const delay = BACKOFF_MS * 2 ** attempt;
      await new Promise((resolve) => {
        setTimeout(resolve, delay);
      });
    }
  }

  throw lastError;
}

function* chunk(items, size) {
  for (let i = 0; i < items.length; i += size) {
    yield items.slice(i, i + size);
  }
}

const summarise = (records) =>
  records
    .filter((record) => record != null && SLUG_PATTERN.test(record.slug))
    .map(({ slug, score = 0, tags = [] }) => ({
      slug,
      score: Math.round(score * RATIO * 100) / 100,
      tags: tags.map((tag) => tag.trim().toLowerCase()).sort(),
    }))
    .reduce((acc, record) => {
      for (const tag of record.tags) {
        if (!acc[tag]) {
          acc[tag] = [];
        }
        acc[tag].push(record.slug);
      }
      return acc;
    }, {});

export { ENDPOINTS, HttpError, fetchWithRetry, chunk, summarise, HEX, BIG };
