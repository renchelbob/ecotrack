import { check } from 'k6';
import http from 'k6/http';
import { scenario } from 'k6/execution';
import { Trend } from 'k6/metrics';

const baseUrl = __ENV.ECOTRACK_BASE_URL || 'http://127.0.0.1:58000';
const tokens = (__ENV.ECOTRACK_ACCESS_TOKENS || __ENV.ECOTRACK_ACCESS_TOKEN || '')
  .split(',').map((token) => token.trim()).filter(Boolean);
const accountRequestsPerMinute = Number(__ENV.ECOTRACK_RATE_LIMIT || 120);
const mapLatency = new Trend('map_latency', true);
const stepsLatency = new Trend('steps_latency', true);
const statsLatency = new Trend('stats_latency', true);
export const options = {
  scenarios: {
    mixed_mvp_workload: {
      executor: 'constant-arrival-rate',
      rate: Math.max(1, Math.floor(accountRequestsPerMinute / 4)) * Math.max(1, tokens.length),
      timeUnit: '1m',
      duration: '70s',
      preAllocatedVUs: 30,
    },
  },
  thresholds: {
    http_req_duration: ['p(95)<120', 'p(50)<50'],
    http_req_failed: ['rate==0'],
    checks: ['rate==1'],
    dropped_iterations: ['count==0'],
  },
};

function idempotencyKey() {
  const hexTime = Date.now().toString(16).padStart(12, '0');
  const random = crypto.randomUUID();
  return hexTime.slice(0, 8) + '-' + hexTime.slice(8) + '-7' + random.slice(15);
}

export function setup() {
  if (!tokens.length) throw new Error('Set ECOTRACK_ACCESS_TOKENS or ECOTRACK_ACCESS_TOKEN');
  if (new Set(tokens).size !== tokens.length) throw new Error('Provide distinct access tokens');
  if (!Number.isInteger(accountRequestsPerMinute) || accountRequestsPerMinute < 4) {
    throw new Error('ECOTRACK_RATE_LIMIT must be an integer of at least four');
  }
}

export default function () {
  const token = tokens[scenario.iterationInTest % tokens.length];
  const headers = { Authorization: `Bearer ${token}` };
  const map = http.get(
    baseUrl + '/api/v1/map/waste-points'
      + '?min_lat=55.70&min_lon=37.50&max_lat=55.80&max_lon=37.70&zoom=14&fractions=plastic',
    { headers },
  );
  check(map, { 'map 200': (reply) => reply.status === 200 });
  mapLatency.add(map.timings.duration);
  const todayMoscow = new Date(Date.now() + 180 * 60_000).toISOString().slice(0, 10);
  const steps = http.put(
    baseUrl + '/api/v1/activity/steps/daily',
    JSON.stringify({ activity_date: todayMoscow, timezone_offset_minutes: 180, raw_sensor_steps: 6400 }),
    { headers: { ...headers, 'Content-Type': 'application/json', 'Idempotency-Key': idempotencyKey() } },
  );
  check(steps, { 'steps 200': (reply) => reply.status === 200 });
  stepsLatency.add(steps.timings.duration);
  const stats = http.get(baseUrl + '/api/v1/stats/emissions?period=days', { headers });
  check(stats, { 'stats 200': (reply) => reply.status === 200 });
  statsLatency.add(stats.timings.duration);
}
