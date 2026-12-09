import { scenarioOptions, get, rnd, summary } from './common.js';

export const options = scenarioOptions(120, 'detail');

export function detail() {
  // item + category + tags (aggregate subquery)
  get(`/items/${rnd(1, 200000)}/detail`);
}

export function handleSummary(data) {
  return summary(data, 'detail');
}
