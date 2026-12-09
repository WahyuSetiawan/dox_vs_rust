import { scenarioOptions, get, rnd, summary } from './common.js';

export const options = scenarioOptions(120, 'byCategory');

export function byCategory() {
  get(`/items/by-category/${rnd(1, 40)}?limit=50`);
}

export function handleSummary(data) {
  return summary(data, 'by_category');
}
