// Throughput ceiling: ramping VUs on the mixed workload (same weights as
// mixed.js). The achieved `rps` here is NOT a target — it is what the server
// could deliver while all VUs were saturated.
//
//   STRESS_VUS=128 (default) controls the peak.
import { mixed } from './mixed.js';
import { TREND_STATS, summary } from './common.js';

const peak = Number(__ENV.STRESS_VUS || 128);

export const options = {
  discardResponseBodies: true,
  summaryTrendStats: TREND_STATS,
  scenarios: {
    stress: {
      executor: 'ramping-vus',
      startVUs: 0,
      stages: [
        { duration: '20s', target: peak },
        { duration: '30s', target: peak },
        { duration: '10s', target: 0 },
      ],
      gracefulRampDown: '5s',
      exec: 'stress',
    },
  },
};

export function stress() {
  mixed();
}

export function handleSummary(data) {
  return summary(data, 'stress');
}
