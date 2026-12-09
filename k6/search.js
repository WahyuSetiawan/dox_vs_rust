import { scenarioOptions, get, rnd, summary } from './common.js';

export const options = scenarioOptions(80, 'search');

export function search() {
  // "item 123" style term: a few thousand rows match, sorted by id.
  get(`/items/search?q=${encodeURIComponent(`item ${rnd(100, 999)}`)}&limit=20`);
}

export function handleSummary(data) {
  return summary(data, 'search');
}
