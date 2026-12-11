const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const utils = require('../app-popups-utils.js');
const valid = (overrides = {}) => ({ title: 'Announcement', audience_role: 'all', display_rule: 'once', priority: 0, ...overrides });
const now = '2026-09-10T12:00:00Z';
for (const [name, popup, expected] of [
  ['no window', { is_active: true }, 'Live'],
  ['future start', { is_active: true, starts_at: '2026-09-11T00:00:00Z' }, 'Scheduled'],
  ['past end', { is_active: true, ends_at: '2026-09-09T00:00:00Z' }, 'Ended'],
  ['inactive inside window', { is_active: false, starts_at: '2026-09-09T00:00:00Z', ends_at: '2026-09-11T00:00:00Z' }, 'Inactive'],
  ['start inclusive', { is_active: true, starts_at: now }, 'Live'],
  ['end exclusive', { is_active: true, ends_at: now }, 'Ended'],
  ['inactive overrides ended', { is_active: false, ends_at: now }, 'Inactive'],
]) test(`state: ${name}`, () => assert.equal(utils.resolvePopupCampaignState(popup, now), expected));

test('exact route vocabulary and normalization', () => {
  assert.deepEqual(utils.POPUP_TARGET_ROUTES, ['app-launcher', 'dashboard', 'create-test', 'analytics', 'video-courses', 'profile', 'notifications', 'join-organization', 'external']);
  assert.equal(utils.normalizePopupTargetRoute(' CREATE-TEST '), 'create-test');
  assert.equal(utils.normalizePopupTargetRoute('courses'), null);
  assert.equal(utils.normalizePopupTargetRoute(''), null);
  assert.equal(utils.validatePopupCampaign(valid({ target_route: 'https://evil.example' })).ok, false);
});
test('external destination needs an https link the database accepts', () => {
  const external = (target_url) => utils.validatePopupCampaign(valid({ target_route: 'external', target_url })).ok;
  for (const url of ['https://example.com', 'https://medbank.app/offer?x=1', ' https://a.b/c ']) assert.equal(external(url), true, url);
  for (const url of ['', null, 'http://example.com', 'example.com', 'https://localhost', ['javascript', 'alert(1)'].join(':'),
    'https://exa mple.com', `https://example.com/${'a'.repeat(2048)}`]) assert.equal(external(url), false, String(url));
});
for (const route of [null, ...utils.POPUP_TARGET_ROUTES]) test(`context validation: ${route || 'no destination'}`, () => {
  const valid = (overrides = {}) => ({ title: 'Announcement', audience_role: 'all', display_rule: 'once', priority: 0,
    ...(route === 'external' ? { target_url: 'https://example.com' } : {}), ...overrides });
  assert.equal(utils.validatePopupCampaign(valid({ target_route: route })).ok, true);
  assert.equal(utils.validatePopupCampaign(valid({ target_route: route, target_url: 'https://example.com/x' })).ok, route === 'external');
  assert.equal(utils.validatePopupCampaign(valid({ target_route: route, target_mcq_subject: 'Anatomy' })).ok, route === 'create-test');
  assert.equal(utils.validatePopupCampaign(valid({ target_route: route, target_mcq_subject: 'Anatomy', target_mcq_topic: 'Head' })).ok, route === 'create-test');
  assert.equal(utils.validatePopupCampaign(valid({ target_route: route, target_mcq_topic: 'Head' })).ok, false);
  assert.equal(utils.validatePopupCampaign(valid({ target_route: route, target_video_course_id: 'course-id' })).ok, route === 'video-courses');
});
test('image-only adverts require image and title', () => {
  assert.equal(utils.validatePopupCampaign(valid({ image_fills_card: true })).ok, false);
  assert.equal(utils.validatePopupCampaign(valid({ image_fills_card: true, image_url: 'https://example.com/a.png' })).ok, true);
  assert.equal(utils.validatePopupCampaign(valid({ title: ' ', image_fills_card: true, image_url: 'https://example.com/a.png' })).ok, false);
  assert.equal(utils.validatePopupCampaign(valid({ image_url: ['javascript', 'alert(1)'].join(':') })).ok, false);
});
test('window must be ordered and dates valid', () => {
  for (const end of [now, '2026-09-09T00:00:00Z', 'bad']) assert.equal(utils.validatePopupCampaign(valid({ starts_at: now, ends_at: end })).ok, false);
  assert.equal(utils.validatePopupCampaign(valid({ starts_at: now, ends_at: '2026-09-11T00:00:00Z' })).ok, true);
  assert.equal(utils.validatePopupCampaign(valid({ starts_at: now })).ok, true);
});
test('CHECK lists, academic year and integer priority', () => {
  for (const year of [null, 1, 2, 3, 4, 5]) assert.equal(utils.validatePopupCampaign(valid({ audience_academic_year: year })).ok, true);
  for (const year of [0, 6, 1.5, '2']) assert.equal(utils.validatePopupCampaign(valid({ audience_academic_year: year })).ok, false);
  for (const role of utils.POPUP_AUDIENCE_ROLES) assert.equal(utils.validatePopupCampaign(valid({ audience_role: role })).ok, true);
  for (const rule of utils.POPUP_DISPLAY_RULES) assert.equal(utils.validatePopupCampaign(valid({ display_rule: rule })).ok, true);
  for (const invalid of [{ audience_role: 'owner' }, { display_rule: 'weekly' }, { priority: NaN }, { priority: 2.5 }, { priority: 2147483648 }]) assert.equal(utils.validatePopupCampaign(valid(invalid)).ok, false);
});
test('unique account metrics, repeats, overlaps and zero denominator', () => {
  const metrics = utils.aggregatePopupPerformance([
    { popup_id: 'a', seen_count: 8, dismissed_at: now, clicked_at: now },
    { popup_id: 'a', seen_count: 1 },
    { popup_id: 'b', seen_count: 0, dismissed_at: now },
  ]);
  assert.deepEqual(metrics.a, { shown: 2, dismissed: 1, tapped: 1, tapThroughRate: 50 });
  assert.equal(metrics.b.shown, 0);
  assert.equal(metrics.b.tapThroughRate, 0);
});
test('UMD browser namespace and static runtime registrations', () => {
  const context = vm.createContext({});
  vm.runInContext(fs.readFileSync('app-popups-utils.js', 'utf8'), context);
  assert.equal(context.MedBankAppPopups.resolvePopupCampaignState({ is_active: true }), 'Live');
  const bootstrap = fs.readFileSync('bootstrap.js', 'utf8');
  // Support scripts must be registered, and main.js only runs after all of them load.
  const supportList = bootstrap.slice(bootstrap.indexOf('const APP_SUPPORT_SCRIPT_PATHS = ['), bootstrap.indexOf('const APP_MAIN_SCRIPT_PATH'));
  assert.match(supportList, /"app-popups-utils\.js"/);
  assert.match(bootstrap, /APP_SUPPORT_SCRIPT_PATHS\.map\([\s\S]*?\)\s*\.then\(\(\) => loadScript\(mainScriptSrc/);
  assert.match(fs.readFileSync('sw.js', 'utf8'), /app-popups-utils\.js/);
  assert.match(JSON.parse(fs.readFileSync('package.json')).scripts.lint, /app-popups-utils\.js/);
});


test('organization and university audiences validate their pairing', () => {
  const base = { title: 'T', audience_role: 'all', display_rule: 'once', priority: 0 };
  assert.equal(utils.validatePopupCampaign(base).ok, true);
  assert.equal(utils.validatePopupCampaign({ ...base, organization_audience: 'organization', target_organization_id: '' }).ok, false);
  assert.equal(utils.validatePopupCampaign({ ...base, organization_audience: 'everyone', target_organization_id: 'org' }).ok, false);
  assert.equal(utils.validatePopupCampaign({ ...base, university_audience: 'university', target_university_id: '' }).ok, false);
  assert.equal(utils.validatePopupCampaign({ ...base, university_audience: 'everyone', target_university_id: 'uni' }).ok, false);
  assert.equal(utils.validatePopupCampaign({ ...base, organization_audience: 'organization', target_organization_id: 'org',
    university_audience: 'university', target_university_id: 'uni' }).ok, true);
});
