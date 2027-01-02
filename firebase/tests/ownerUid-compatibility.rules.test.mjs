// Backward-compatibility tests for journeys created BEFORE the ownerUid mutex field existed
// (i.e. no createJourney() call ever wrote it). These documents are seeded here WITHOUT
// ownerUid at all — deliberately, to model a real pre-existing journey, not one that merely
// has the field set to something falsy.
//
// Context: per docs/phase-6-update-1/README.md and the main README's "Open verification and
// known issues", the Firestore Friends backend has never been committed, device-tested, or
// shipped to a real user — "Friends on Firebase" is still an open, unchecked device-verification
// item. So there is no confirmed evidence any such legacy journeys actually exist yet in the real
// wahj-a5a66 project. These tests exist anyway because the field has no schema migration in
// Firestore (old documents never gain a new field on their own), so this must hold regardless.

import { test, before, beforeEach, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, setDoc, updateDoc, getDoc, writeBatch } from 'firebase/firestore';

const JOURNEY = 'legacyJourneyA';
const OWNER = 'uidOwner';
const SUCCESSOR = 'uidSuccessor';
const OTHER_MEMBER = 'uidOther';
const OUTSIDER = 'uidOutsider';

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

// No ownerUid key anywhere in this object — models a document written before that field existed.
async function seedLegacyJourney(members) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, `journeys/${JOURNEY}`), {
      habitTitle: 'قراءة', habitIcon: 'book', habitDays: [0, 1, 2, 3, 4, 5, 6],
      constellationIndex: 0, createdBy: OWNER, createdAt: new Date(), deleted: false,
    });
    for (const [uid, role, active] of members) {
      await setDoc(doc(db, `journeys/${JOURNEY}/members/${uid}`), {
        displayName: uid, role, streak: 0, active, joinedAt: new Date(),
      });
    }
  });
}

beforeEach(async () => {
  await testEnv.clearFirestore();
});

test('a legacy journey (no ownerUid field at all) can still be read by its members', async () => {
  await seedLegacyJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true]]);
  const memberDb = testEnv.authenticatedContext(SUCCESSOR).firestore();
  await assertSucceeds(getDoc(doc(memberDb, `journeys/${JOURNEY}`)));
});

test('a legacy journey cannot be read by a non-member (unaffected by ownerUid either way)', async () => {
  await seedLegacyJourney([[OWNER, 'owner', true]]);
  const outsiderDb = testEnv.authenticatedContext(OUTSIDER).firestore();
  await assertFails(getDoc(doc(outsiderDb, `journeys/${JOURNEY}`)));
});

test('the explicit "delete journey for everyone" path (deleted=true) still works on a legacy journey that never had ownerUid', async () => {
  await seedLegacyJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true]]);
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  // This is deleteJourneyForEveryone()'s real write — it never touches ownerUid at all.
  await assertSucceeds(updateDoc(doc(ownerDb, `journeys/${JOURNEY}`), { deleted: true }));

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const journey = await getDoc(doc(context.firestore(), `journeys/${JOURNEY}`));
    assert.equal(journey.data().deleted, true);
    assert.equal('ownerUid' in journey.data(), false, 'this path must not invent the field');
  });
});

test('account-deletion ownership transfer on a legacy journey succeeds — the transfer batch establishes ownerUid itself, in the same atomic commit', async () => {
  await seedLegacyJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true]]);
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  const batch = writeBatch(ownerDb);
  batch.update(doc(ownerDb, `journeys/${JOURNEY}/members/${SUCCESSOR}`), { role: 'owner' });
  batch.update(doc(ownerDb, `journeys/${JOURNEY}`), { ownerUid: SUCCESSOR });   // what deleteMyFriendsData() does
  batch.delete(doc(ownerDb, `journeys/${JOURNEY}/members/${OWNER}`));
  await assertSucceeds(batch.commit());

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const successor = await getDoc(doc(db, `journeys/${JOURNEY}/members/${SUCCESSOR}`));
    const oldOwner = await getDoc(doc(db, `journeys/${JOURNEY}/members/${OWNER}`));
    const journey = await getDoc(doc(db, `journeys/${JOURNEY}`));
    assert.equal(successor.data().role, 'owner');
    assert.equal(oldOwner.exists(), false);
    assert.equal(journey.data().ownerUid, SUCCESSOR, 'ownerUid is now established for the first time');
  });
});

test('SECURITY CHECK: the two-owner exploit is still blocked on a legacy journey that never had ownerUid (no free pass for old documents)', async () => {
  await seedLegacyJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true], [OTHER_MEMBER, 'member', true]]);
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  const batch = writeBatch(ownerDb);
  batch.update(doc(ownerDb, `journeys/${JOURNEY}/members/${SUCCESSOR}`), { role: 'owner' });
  batch.update(doc(ownerDb, `journeys/${JOURNEY}/members/${OTHER_MEMBER}`), { role: 'owner' });
  // No ownerUid write at all — exactly the shape of the original exploit.
  batch.delete(doc(ownerDb, `journeys/${JOURNEY}/members/${OWNER}`));
  await assertFails(batch.commit());

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const successor = await getDoc(doc(db, `journeys/${JOURNEY}/members/${SUCCESSOR}`));
    const other = await getDoc(doc(db, `journeys/${JOURNEY}/members/${OTHER_MEMBER}`));
    assert.equal(successor.data().role, 'member');
    assert.equal(other.data().role, 'member');
  });
});

test('a non-owner cannot establish ownerUid on a legacy journey that never had it', async () => {
  await seedLegacyJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true]]);
  const successorDb = testEnv.authenticatedContext(SUCCESSOR).firestore();
  await assertFails(updateDoc(doc(successorDb, `journeys/${JOURNEY}`), { ownerUid: SUCCESSOR }));
});

test('promoting a successor WITHOUT pairing the ownerUid write still fails on a legacy journey (same guard as non-legacy)', async () => {
  await seedLegacyJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true]]);
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  const batch = writeBatch(ownerDb);
  batch.update(doc(ownerDb, `journeys/${JOURNEY}/members/${SUCCESSOR}`), { role: 'owner' });
  batch.delete(doc(ownerDb, `journeys/${JOURNEY}/members/${OWNER}`));
  // Missing the journeys/{jid} ownerUid write — getAfter(...).data.ownerUid has nothing to read.
  await assertFails(batch.commit());
});
