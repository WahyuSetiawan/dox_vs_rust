import { scenarioOptions, get, rnd, summary } from './common.js';

export const options = scenarioOptions(300, 'readById');

export function readById() {
  get(`/items/${rnd(1, 200000)}`);
}

export function handleSummary(data) {
  return summary(data, 'read_by_id');
}
