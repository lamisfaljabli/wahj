// Tests for the members/{uid}.create 'member' branch (joining via invite) under real
// authentication — matching Shared/SharedJourneys.swift's acceptTransaction() shape. Every other
// test file seeds member fixtures via withSecurityRulesDisabled; this is the one place that
// exercises the actual join-via-invite rule path, including validInvite()'s checks.

import { test, before, beforeEach, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, setDoc, getDoc } from 'firebase/firestore';

const JOURNEY = 'journeyJoin';
const OWNER = 'uidOwner';
const JOINER = 'uidJoiner';
const CODE_VALID = '0000000000000000VALD';
const CODE_EXPIRED = '0000000000000000EXPD';
const CODE_REVOKED = '0000000000000000REVK';
const CODE_WRONG_JOURNEY = '0000000000000000WRNG';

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
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, `journeys/${JOURNEY}`), {
      habitTitle: 'قراءة', habitIcon: 'book', habitDays: [0, 1, 2, 3, 4, 5, 6],
      constellationIndex: 0, createdBy: OWNER, createdAt: new Date(), ownerUid: OWNER,
    });
    await setDoc(doc(db, `journeys/${JOURNEY}/members/${OWNER}`), {
      displayName: OWNER, role: 'owner', streak: 0, active: true, joinedAt: new Date(),
    });
    const hourMs = 60 * 60 * 1000;
    await setDoc(doc(db, `invites/${CODE_VALID}`), {
      journeyId: JOURNEY, inviterUid: OWNER, inviterName: OWNER, habitTitle: 'قراءة',
      habitIcon: 'book', habitDays: [0, 1, 2, 3, 4, 5, 6], constellationIndex: 0,
      createdAt: new Date(), expiresAt: new Date(Date.now() + hourMs), revoked: false,
    });
    await setDoc(doc(db, `invites/${CODE_EXPIRED}`), {
      journeyId: JOURNEY, inviterUid: OWNER, inviterName: OWNER, habitTitle: 'قراءة',
      habitIcon: 'book', habitDays: [0, 1, 2, 3, 4, 5, 6], constellationIndex: 0,
      createdAt: new Date(), expiresAt: new Date(Date.now() - hourMs), revoked: false,
    });
    await setDoc(doc(db, `invites/${CODE_REVOKED}`), {
      journeyId: JOURNEY, inviterUid: OWNER, inviterName: OWNER, habitTitle: 'قراءة',
      habitIcon: 'book', habitDays: [0, 1, 2, 3, 4, 5, 6], constellationIndex: 0,
      createdAt: new Date(), expiresAt: new Date(Date.now() + hourMs), revoked: true,
    });
    await setDoc(doc(db, `invites/${CODE_WRONG_JOURNEY}`), {
      journeyId: 'someOtherJourney', inviterUid: OWNER, inviterName: OWNER, habitTitle: 'قراءة',
      habitIcon: 'book', habitDays: [0, 1, 2, 3, 4, 5, 6], constellationIndex: 0,
      createdAt: new Date(), expiresAt: new Date(Date.now() + hourMs), revoked: false,
    });
  });
});

function memberDoc(code) {
  return { displayName: 'صديق', role: 'member', streak: 0, active: true, joinedAt: new Date(), inviteCode: code };
}

test('joining with a valid, active invite succeeds', async () => {
  const joinerDb = testEnv.authenticatedContext(JOINER).firestore();
  await assertSucceeds(setDoc(doc(joinerDb, `journeys/${JOURNEY}/members/${JOINER}`), memberDoc(CODE_VALID)));

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const member = await getDoc(doc(context.firestore(), `journeys/${JOURNEY}/members/${JOINER}`));
    assert.equal(member.data().role, 'member');
  });
});

test('joining with an expired invite is rejected', async () => {
  const joinerDb = testEnv.authenticatedContext(JOINER).firestore();
  await assertFails(setDoc(doc(joinerDb, `journeys/${JOURNEY}/members/${JOINER}`), memberDoc(CODE_EXPIRED)));
});

test('joining with a revoked invite is rejected', async () => {
  const joinerDb = testEnv.authenticatedContext(JOINER).firestore();
  await assertFails(setDoc(doc(joinerDb, `journeys/${JOURNEY}/members/${JOINER}`), memberDoc(CODE_REVOKED)));
});

test('joining with a code for a different journey is rejected', async () => {
  const joinerDb = testEnv.authenticatedContext(JOINER).firestore();
  await assertFails(setDoc(doc(joinerDb, `journeys/${JOURNEY}/members/${JOINER}`), memberDoc(CODE_WRONG_JOURNEY)));
});

test('joining with a nonexistent invite code is rejected', async () => {
  const joinerDb = testEnv.authenticatedContext(JOINER).firestore();
  await assertFails(setDoc(doc(joinerDb, `journeys/${JOURNEY}/members/${JOINER}`), memberDoc('NOSUCHCODE00000000001')));
});

test('a user cannot create a member document for someone else using a valid invite', async () => {
  const joinerDb = testEnv.authenticatedContext(JOINER).firestore();
  const impersonated = 'uidSomeoneElse';
  await assertFails(setDoc(doc(joinerDb, `journeys/${JOURNEY}/members/${impersonated}`), memberDoc(CODE_VALID)));
});
