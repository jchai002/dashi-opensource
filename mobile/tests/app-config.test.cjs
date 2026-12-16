// Protect forks from inheriting a live backend or another installation's OTA project.
const test = require('node:test');
const assert = require('node:assert/strict');
const configure = require('../app.config.js');
const { expo: base } = require('../app.json');
const original = { api: process.env.EXPO_PUBLIC_API_URL, project: process.env.EAS_PROJECT_ID };

test.afterEach(() => {
  for (const [key, value] of Object.entries({ EXPO_PUBLIC_API_URL: original.api, EAS_PROJECT_ID: original.project })) {
    if (value === undefined) delete process.env[key];
    else process.env[key] = value;
  }
});

test('has no default remote API or EAS update linkage', () => {
  delete process.env.EXPO_PUBLIC_API_URL;
  delete process.env.EAS_PROJECT_ID;
  const config = configure({ config: base });
  assert.equal(config.extra.apiUrl, undefined);
  assert.equal(config.extra.eas, undefined);
  assert.equal(config.updates, undefined);
});

test('uses only the explicitly configured API and update project', () => {
  process.env.EXPO_PUBLIC_API_URL = 'https://app.example.test';
  process.env.EAS_PROJECT_ID = '00000000-0000-4000-8000-000000000000';
  const config = configure({ config: base });
  assert.equal(config.extra.apiUrl, process.env.EXPO_PUBLIC_API_URL);
  assert.equal(config.extra.eas.projectId, process.env.EAS_PROJECT_ID);
  assert.equal(config.updates.url, `https://u.expo.dev/${process.env.EAS_PROJECT_ID}`);
});
