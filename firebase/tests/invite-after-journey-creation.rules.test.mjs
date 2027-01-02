// Reproduces the exact real client sequence reported on a physical device: createJourney()'s
// batch (journey + owner member + user index), immediately followed by createInvite()'s own
// invites/{code} create — the precise two calls FriendChooseStarView.sendInvite() makes back to
// back. No existing test file exercised this combination: journey-creation.rules.test.mjs only
// checks the journey batch in isolation, and invite-acceptance.rules.test.mjs seeds its journey
// fixture with withSecurityRulesDisabled (bypassing the real creation path entirely).

import { test, before, beforeEach, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { initializeTestEnvironment, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, setDoc, writeBatch } from 'firebase/firestore';

const JOURNEY = 'newJourneyA';
const CREATOR = 'uidCreator';
const CODE = '0123456789ABCDEFGHJK'; // 20 chars, Crockford base32 alphabet

let testEnv;

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: 'wahj-rules-test',
    firestore: {
      rules: fs.readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
      host: '127.0.0.1',
      port: 8080,
    },
  });
});

after(async () => {
  await testEnv.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();
});

// The exact shape createJourney() writes (see journey-creation.rules.test.mjs's own helper).
function createJourneyBatch(db) {
  const batch = writeBatch(db);
  batch.set(doc(db, `journeys/${JOURNEY}`), {
    habitTitle: 'مشي ٢٠ دقيقة', habitIcon: 'figure.walk', habitDays: [0, 1, 2, 3, 4, 5, 6],
    constellationIndex: 1, createdBy: CREATOR, createdAt: new Date(), ownerUid: CREATOR,
  });
  batch.set(doc(db, `journeys/${JOURNEY}/members/${CREATOR}`), {
    displayName: 'Lamis', role: 'owner', streak: 0, active: true, joinedAt: new Date(),
  });
  batch.set(doc(db, `users/${CREATOR}/journeys/${JOURNEY}`), { joinedAt: new Date() });
  return batch;
}

// The exact shape createInvite() writes (Shared/SharedJourneys.swift).
function createInviteDoc(db) {
  const expires = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000);
  return setDoc(doc(db, `invites/${CODE}`), {
    journeyId: JOURNEY, inviterUid: CREATOR, inviterName: 'Lamis',
    habitTitle: 'مشي ٢٠ دقيقة', habitIcon: 'figure.walk', habitDays: [0, 1, 2, 3, 4, 5, 6],
    constellationIndex: 1, createdAt: new Date(), expiresAt: expires, revoked: false,
  });
}

test('creating an invite immediately after createJourney()\'s own batch succeeds (real client sequence)', async () => {
  const creatorDb = testEnv.authenticatedContext(CREATOR).firestore();
  await assertSucceeds(createJourneyBatch(creatorDb).commit());
  await assertSucceeds(createInviteDoc(creatorDb));
});
