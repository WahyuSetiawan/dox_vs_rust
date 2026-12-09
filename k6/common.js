// Shared helpers for the k6 scenarios.
// No remote imports: everything here is plain k6 JS so it runs offline.

import http from 'k6/http';

export const BASE = __ENV.BASE_URL || 'http://127.0.0.1:18080';

export const TREND_STATS = ['avg', 'min', 'med', 'max', 'p(90)', 'p(95)', 'p(99)'];

export function makeScenario(defaultRate) {
  return {
    executor: 'constant-arrival-rate',
    rate: Number(__ENV.RATE || defaultRate),
    timeUnit: '1s',
    duration: __ENV.DURATION || '30s',
    preAllocatedVUs: Number(__ENV.PRE_VUS || 50),
    maxVUs: Number(__ENV.MAX_VUS || 500),
    gracefulStop: '3s',
  };
}

export function scenarioOptions(defaultRate, execName) {
  return {
    discardResponseBodies: true,
    summaryTrendStats: TREND_STATS,
    scenarios: {
      [__ENV.SCENARIO || execName]: {
        ...makeScenario(defaultRate),
        exec: execName,
      },
    },
  };
}

export function rnd(min, max) {
  return Math.floor(Math.random() * (max - min + 1)) + min;
}

export function get(path) {
  return http.get(`${BASE}${path}`);
}

export function postJson(path, body) {
  return http.post(`${BASE}${path}`, JSON.stringify(body), {
    headers: { 'Content-Type': 'application/json' },
  });
}

function round(value, digits) {
  if (value === undefined || value === null) return null;
  const factor = Math.pow(10, digits);
  return Math.round(value * factor) / factor;
}

export function summary(data, scenario) {
  const metrics = data.metrics;
  const duration = metrics.http_req_duration.values;
  const requests = metrics.http_reqs.values;
  const failed = metrics.http_req_failed ? metrics.http_req_failed.values.rate : 0;

  const result = {
    scenario,
    server: __ENV.SERVER || 'unknown',
    base_url: BASE,
    worker_count: Number(__ENV.WORKERS || 0) || null,
    duration: __ENV.DURATION || '30s',
    target_rate: Number(__ENV.RATE || 0) || null,
    iterations: requests.count,
    rps: round(requests.rate, 2),
    failed_rate_pct: round(failed * 100, 4),
    dropped_iterations: metrics.dropped_iterations
      ? metrics.dropped_iterations.values.count
      : 0,
    avg_ms: round(duration.avg, 3),
    p50_ms: round(duration.med !== undefined ? duration.med : duration['p(50)'], 3),
    p90_ms: round(duration['p(90)'], 3),
    p95_ms: round(duration['p(95)'], 3),
    p99_ms: round(duration['p(99)'], 3),
    max_ms: round(duration.max, 3),
    vus_max: metrics.vus_max ? metrics.vus_max.values.value : null,
  };

  const dir = __ENV.RESULTS_DIR || 'results';
  const file = `${dir}/${result.server}-${scenario}.json`;
  return {
    [file]: JSON.stringify(result, null, 2) + '\n',
    stdout: `${result.server.padEnd(4)} ${scenario.padEnd(12)} ` +
      `rps=${String(result.rps).padStart(8)} ` +
      `p50=${String(result.p50_ms).padStart(7)}ms ` +
      `p95=${String(result.p95_ms).padStart(7)}ms ` +
      `p99=${String(result.p99_ms).padStart(7)}ms ` +
      `fail=${result.failed_rate_pct}% dropped=${result.dropped_iterations}\n`,
  };
}
