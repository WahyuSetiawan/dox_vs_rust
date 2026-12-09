import { scenarioOptions, get, summary } from './common.js';

// 40 groups over 200k rows: the heaviest read in the suite.
export const options = scenarioOptions(10, 'aggregate');

export function aggregate() {
  get('/items/aggregate');
}

export function handleSummary(data) {
  return summary(data, 'aggregate');
}
