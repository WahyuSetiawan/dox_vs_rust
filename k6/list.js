import { scenarioOptions, get, rnd, summary } from './common.js';

export const options = scenarioOptions(150, 'list');

export function list() {
  const limit = [10, 20, 50][rnd(0, 2)];
  get(`/items?limit=${limit}&offset=${rnd(0, 5000)}`);
}

export function handleSummary(data) {
  return summary(data, 'list');
}
