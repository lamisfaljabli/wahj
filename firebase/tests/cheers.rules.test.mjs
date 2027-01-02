// Security-rule tests for the `cheers` subcollection in firebase/firestore.rules.
//
// Context (security audit, 2027-01): the original rule let the original sender of a cheer
// rewrite ANY field after creation (`allow update, delete: if ... resource.data.from ==
// request.auth.uid`, with no constraint on the new data at all) — contradicting the rule
// file's own comment that a cheer is "permanent" once a day's encouragement exists, and
// letting a member retroactively change who a cheer was sent to, what day it was sent, or
// when. The fix makes cheers fully immutable (`allow update: if false`) while preserving the
// one legitimate use of delete: Shared/SharedJourneys.swift's deleteMyFriendsData() deleting a
// user's own sent cheers during account deletion.
//
// Run with `npm test` from this directory (needs Java + network access once, to download the
// Firestore emulator via firebase-tools). Not part of the app build or any deploy.

import { test, before, beforeEach, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} from '@firebase/rules-unit-testing';
import { doc, setDoc, updateDoc, deleteDoc, getDoc } from 'firebase/firestore';

const JOURNEY = 'journeyA';
const OWNER = 'uidOwner';
const SENDER = 'uidSender';
const RECIPIENT = 'uidRecipient';
const OUTSIDER = 'uidOutsider'; // signed in, but not a member of JOURNEY
const TODAY = '2027-01-02';
const CHEER_ID = `${TODAY}_${SENDER}_${RECIPIENT}`;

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
  // Seed a journey with three members, bypassing rules (this is fixture setup, not a test).
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, `journeys/${JOURNEY}`), {
      habitTitle: 'قراءة', habitIcon: 'book', habitDays: [0, 1, 2, 3, 4, 5, 6],
      constellationIndex: 0, createdBy: OWNER, createdAt: new Date(),
    });
    for (const uid of [OWNER, SENDER, RECIPIENT]) {
      await setDoc(doc(db, `journeys/${JOURNEY}/members/${uid}`), {
        displayName: uid, role: uid === OWNER ? 'owner' : 'member',
        streak: 0, active: true, joinedAt: new Date(),
      });
    }
    await setDoc(doc(db, `journeys/${JOURNEY}/cheers/${CHEER_ID}`), {
      from: SENDER, to: RECIPIENT, day: TODAY, sentAt: new Date(),
    });
  });
});

test('a member can still create a cheer (legitimate functionality preserved)', async () => {
  const senderDb = testEnv.authenticatedContext(SENDER).firestore();
  const newDay = '2027-01-03';
  const ref = doc(senderDb, `journeys/${JOURNEY}/cheers/${newDay}_${SENDER}_${RECIPIENT}`);
  await assertSucceeds(setDoc(ref, { from: SENDER, to: RECIPIENT, day: newDay, sentAt: new Date() }));
});

test('the original sender cannot change who a cheer was sent to', async () => {
  const senderDb = testEnv.authenticatedContext(SENDER).firestore();
  const ref = doc(senderDb, `journeys/${JOURNEY}/cheers/${CHEER_ID}`);
  await assertFails(updateDoc(ref, { to: OWNER }));
});

test('the original sender cannot change the day a cheer was sent', async () => {
  const senderDb = testEnv.authenticatedContext(SENDER).firestore();
  const ref = doc(senderDb, `journeys/${JOURNEY}/cheers/${CHEER_ID}`);
  await assertFails(updateDoc(ref, { day: '2099-01-01' }));
});

test('the original sender cannot change who sent a cheer', async () => {
  const senderDb = testEnv.authenticatedContext(SENDER).firestore();
  const ref = doc(senderDb, `journeys/${JOURNEY}/cheers/${CHEER_ID}`);
  await assertFails(updateDoc(ref, { from: OWNER }));
});

test('the original sender cannot even touch sentAt alone', async () => {
  const senderDb = testEnv.authenticatedContext(SENDER).firestore();
  const ref = doc(senderDb, `journeys/${JOURNEY}/cheers/${CHEER_ID}`);
  await assertFails(updateDoc(ref, { sentAt: new Date('2000-01-01') }));
});

test('the recipient cannot modify a cheer sent to them', async () => {
  const recipientDb = testEnv.authenticatedContext(RECIPIENT).firestore();
  const ref = doc(recipientDb, `journeys/${JOURNEY}/cheers/${CHEER_ID}`);
  await assertFails(updateDoc(ref, { sentAt: new Date() }));
  await assertFails(deleteDoc(ref));
});

test('a journey member who did not send it cannot delete it', async () => {
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  const ref = doc(ownerDb, `journeys/${JOURNEY}/cheers/${CHEER_ID}`);
  await assertFails(deleteDoc(ref));
});

test('a non-member cannot read, modify, or delete a cheer', async () => {
  const outsiderDb = testEnv.authenticatedContext(OUTSIDER).firestore();
  const ref = doc(outsiderDb, `journeys/${JOURNEY}/cheers/${CHEER_ID}`);
  await assertFails(getDoc(ref));
  await assertFails(updateDoc(ref, { sentAt: new Date() }));
  await assertFails(deleteDoc(ref));
});

test('the original sender can still delete their own cheer (account deletion path)', async () => {
  const senderDb = testEnv.authenticatedContext(SENDER).firestore();
  const ref = doc(senderDb, `journeys/${JOURNEY}/cheers/${CHEER_ID}`);
  await assertSucceeds(deleteDoc(ref));
});
