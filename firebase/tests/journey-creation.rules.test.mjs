// Tests for the journeys.create rule, specifically the ownerUid requirement added alongside the
// ownership-transfer feature. Every other rules test file seeds its journey fixtures via
// withSecurityRulesDisabled (bypassing this rule entirely) — this file is the one place that
// actually exercises journeys.create as a real authenticated user, matching exactly what
// Shared/SharedJourneys.swift's createJourney() sends in its batch.

import { test, before, beforeEach, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, setDoc, getDoc, writeBatch } from 'firebase/firestore';

const JOURNEY = 'newJourneyA';
const CREATOR = 'uidCreator';
const OTHER_USER = 'uidOther';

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

// The exact shape createJourney() writes: journey doc (with ownerUid) + the creator's own
// 'owner' member doc + their users/{uid}/journeys index entry, all in one batch.
function createJourneyBatch(db, { uid = CREATOR, ownerUid = CREATOR, includeOwnerUid = true } = {}) {
  const batch = writeBatch(db);
  const journeyData = {
    habitTitle: 'قراءة', habitIcon: 'book', habitDays: [0, 1, 2, 3, 4, 5, 6],
    constellationIndex: 0, createdBy: uid, createdAt: new Date(),
  };
  if (includeOwnerUid) journeyData.ownerUid = ownerUid;
  batch.set(doc(db, `journeys/${JOURNEY}`), journeyData);
  batch.set(doc(db, `journeys/${JOURNEY}/members/${uid}`), {
    displayName: 'Lamis', role: 'owner', streak: 0, active: true, joinedAt: new Date(),
  });
  batch.set(doc(db, `users/${uid}/journeys/${JOURNEY}`), { joinedAt: new Date() });
  return batch;
}

test('createJourney()\'s real batch shape (journey + owner member + user index, with ownerUid) succeeds', async () => {
  const creatorDb = testEnv.authenticatedContext(CREATOR).firestore();
  await assertSucceeds(createJourneyBatch(creatorDb).commit());

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const journey = await getDoc(doc(context.firestore(), `journeys/${JOURNEY}`));
    assert.equal(journey.data().ownerUid, CREATOR, 'ownerUid must be set from the very first write, not backfilled later');
  });
});

test('a journey created WITHOUT ownerUid (old client shape) is now rejected', async () => {
  const creatorDb = testEnv.authenticatedContext(CREATOR).firestore();
  await assertFails(createJourneyBatch(creatorDb, { includeOwnerUid: false }).commit());
});

test('ownerUid must match the actual creator, not an arbitrary uid', async () => {
  const creatorDb = testEnv.authenticatedContext(CREATOR).firestore();
  await assertFails(createJourneyBatch(creatorDb, { ownerUid: OTHER_USER }).commit());
});

test('a user cannot create a journey claiming to be created by someone else', async () => {
  const creatorDb = testEnv.authenticatedContext(CREATOR).firestore();
  await assertFails(createJourneyBatch(creatorDb, { uid: OTHER_USER, ownerUid: OTHER_USER }).commit());
});
