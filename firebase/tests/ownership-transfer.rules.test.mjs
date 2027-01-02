// Tests for the ownership-transfer rule in firebase/firestore.rules (implemented 2027-01,
// approved after review against the proposal in firebase/tests/proposed-ownership.rules).
// Runs against the real rules file now. Verifies:
//  - a transfer can only happen atomically with the departing owner's own doc being removed
//    in the SAME commit (existsAfter), so two owners can never exist at once;
//  - only the current owner can promote someone, only an existing active member, only the
//    role field, never a self-promotion;
//  - the departing owner cannot be the only one left with 'owner' after a failed/partial attempt
//    (Firestore batches/transactions are all-or-nothing: if the rule rejects, NEITHER write lands);
//  - once a transfer has happened, the old owner's doc is gone, so they can never initiate a
//    second one (confirms "no multiple transfers" structurally, not just by convention);
//  - the sole-remaining-owner path (delete self + mark the journey deleted, same commit) needs
//    no rule change at all — already covered by the existing owner-only journeys.update and the
//    existing self-only members.delete — included here as a regression/completeness check.
//
// Run with `npm test -- ownership` style invocation, or directly:
//   firebase emulators:exec --project=wahj-rules-test --only firestore \
//     "node --test ownership-transfer.rules.test.mjs"

import { test, before, beforeEach, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} from '@firebase/rules-unit-testing';
import { doc, setDoc, updateDoc, deleteDoc, getDoc, writeBatch } from 'firebase/firestore';

const JOURNEY = 'journeyA';
const OWNER = 'uidOwner';
const SUCCESSOR = 'uidSuccessor';   // an existing, active member, not the owner
const OTHER_MEMBER = 'uidOther';    // a second existing, active member (for the "only member" test, left out)
const OUTSIDER = 'uidOutsider';     // signed in, not a member of JOURNEY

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

async function seedJourney(members) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, `journeys/${JOURNEY}`), {
      habitTitle: 'قراءة', habitIcon: 'book', habitDays: [0, 1, 2, 3, 4, 5, 6],
      constellationIndex: 0, createdBy: OWNER, createdAt: new Date(), deleted: false,
      ownerUid: OWNER,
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

test('owner can transfer ownership and leave, atomically, in one commit', async () => {
  await seedJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true]]);
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  const batch = writeBatch(ownerDb);
  batch.update(doc(ownerDb, `journeys/${JOURNEY}/members/${SUCCESSOR}`), { role: 'owner' });
  batch.update(doc(ownerDb, `journeys/${JOURNEY}`), { ownerUid: SUCCESSOR });
  batch.delete(doc(ownerDb, `journeys/${JOURNEY}/members/${OWNER}`));
  await assertSucceeds(batch.commit());

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const successor = await getDoc(doc(db, `journeys/${JOURNEY}/members/${SUCCESSOR}`));
    const oldOwner = await getDoc(doc(db, `journeys/${JOURNEY}/members/${OWNER}`));
    const journey = await getDoc(doc(db, `journeys/${JOURNEY}`));
    assert.equal(successor.data().role, 'owner');
    assert.equal(oldOwner.exists(), false);
    assert.equal(journey.data().ownerUid, SUCCESSOR);
  });
});

test('promoting a successor WITHOUT also giving up your own ownership is rejected (prevents two owners)', async () => {
  await seedJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true]]);
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  // Same write as above, minus the self-delete — the existsAfter() guard must reject this.
  await assertFails(updateDoc(doc(ownerDb, `journeys/${JOURNEY}/members/${SUCCESSOR}`), { role: 'owner' }));

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const successor = await getDoc(doc(context.firestore(), `journeys/${JOURNEY}/members/${SUCCESSOR}`));
    assert.equal(successor.data().role, 'member', 'rejected write must not have landed');
  });
});

test('a non-owner cannot promote anyone', async () => {
  await seedJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true], [OTHER_MEMBER, 'member', true]]);
  const memberDb = testEnv.authenticatedContext(OTHER_MEMBER).firestore();
  const batch = writeBatch(memberDb);
  batch.update(doc(memberDb, `journeys/${JOURNEY}/members/${SUCCESSOR}`), { role: 'owner' });
  batch.delete(doc(memberDb, `journeys/${JOURNEY}/members/${OTHER_MEMBER}`));
  await assertFails(batch.commit());
});

test('a member cannot self-promote to owner', async () => {
  await seedJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true]]);
  const successorDb = testEnv.authenticatedContext(SUCCESSOR).firestore();
  await assertFails(updateDoc(doc(successorDb, `journeys/${JOURNEY}/members/${SUCCESSOR}`), { role: 'owner' }));
});

test('the owner cannot promote an inactive (left) member', async () => {
  await seedJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', false]]);
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  const batch = writeBatch(ownerDb);
  batch.update(doc(ownerDb, `journeys/${JOURNEY}/members/${SUCCESSOR}`), { role: 'owner' });
  batch.delete(doc(ownerDb, `journeys/${JOURNEY}/members/${OWNER}`));
  await assertFails(batch.commit());
});

test('the owner cannot sneak another field change into the promotion', async () => {
  await seedJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true]]);
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  const batch = writeBatch(ownerDb);
  batch.update(doc(ownerDb, `journeys/${JOURNEY}/members/${SUCCESSOR}`), { role: 'owner', streak: 999 });
  batch.delete(doc(ownerDb, `journeys/${JOURNEY}/members/${OWNER}`));
  await assertFails(batch.commit());
});

test('after a successful transfer, the old owner cannot initiate a second one (no multiple transfers)', async () => {
  await seedJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true], [OTHER_MEMBER, 'member', true]]);
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  const first = writeBatch(ownerDb);
  first.update(doc(ownerDb, `journeys/${JOURNEY}/members/${SUCCESSOR}`), { role: 'owner' });
  first.update(doc(ownerDb, `journeys/${JOURNEY}`), { ownerUid: SUCCESSOR });
  first.delete(doc(ownerDb, `journeys/${JOURNEY}/members/${OWNER}`));
  await assertSucceeds(first.commit());

  // Same (now-departed) owner tries again, targeting a different member.
  const second = writeBatch(ownerDb);
  second.update(doc(ownerDb, `journeys/${JOURNEY}/members/${OTHER_MEMBER}`), { role: 'owner' });
  await assertFails(second.commit());
});

test('SECURITY CHECK: the owner cannot promote TWO different members to owner in the same batch while leaving (no ownerUid write at all)', async () => {
  await seedJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true], [OTHER_MEMBER, 'member', true]]);
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  const batch = writeBatch(ownerDb);
  batch.update(doc(ownerDb, `journeys/${JOURNEY}/members/${SUCCESSOR}`), { role: 'owner' });
  batch.update(doc(ownerDb, `journeys/${JOURNEY}/members/${OTHER_MEMBER}`), { role: 'owner' });
  batch.delete(doc(ownerDb, `journeys/${JOURNEY}/members/${OWNER}`));
  await assertFails(batch.commit());

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const successor = await getDoc(doc(db, `journeys/${JOURNEY}/members/${SUCCESSOR}`));
    const other = await getDoc(doc(db, `journeys/${JOURNEY}/members/${OTHER_MEMBER}`));
    const owner = await getDoc(doc(db, `journeys/${JOURNEY}/members/${OWNER}`));
    assert.equal(successor.data().role, 'member', 'rejected batch must not have landed for either candidate');
    assert.equal(other.data().role, 'member', 'rejected batch must not have landed for either candidate');
    assert.equal(owner.exists(), true, 'rejected batch must not have removed the original owner either');
  });
});

test('SECURITY CHECK: the owner cannot ride a second promotion along with a valid ownerUid-paired transfer', async () => {
  // The most adversarial version: the attacker DOES include the ownerUid write (pointed at
  // SUCCESSOR, which would make SUCCESSOR's own promotion individually valid) but tries to
  // smuggle OTHER_MEMBER's promotion into the same commit. ownerUid can only equal one string
  // after the commit, so OTHER_MEMBER's write (which requires ownerUid == OTHER_MEMBER) can never
  // pass alongside it — and since a Firestore batch is all-or-nothing, the whole commit, including
  // the otherwise-valid SUCCESSOR promotion, must be rejected.
  await seedJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true], [OTHER_MEMBER, 'member', true]]);
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  const batch = writeBatch(ownerDb);
  batch.update(doc(ownerDb, `journeys/${JOURNEY}/members/${SUCCESSOR}`), { role: 'owner' });
  batch.update(doc(ownerDb, `journeys/${JOURNEY}/members/${OTHER_MEMBER}`), { role: 'owner' });
  batch.update(doc(ownerDb, `journeys/${JOURNEY}`), { ownerUid: SUCCESSOR });
  batch.delete(doc(ownerDb, `journeys/${JOURNEY}/members/${OWNER}`));
  await assertFails(batch.commit());

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const successor = await getDoc(doc(db, `journeys/${JOURNEY}/members/${SUCCESSOR}`));
    const other = await getDoc(doc(db, `journeys/${JOURNEY}/members/${OTHER_MEMBER}`));
    const owner = await getDoc(doc(db, `journeys/${JOURNEY}/members/${OWNER}`));
    const journey = await getDoc(doc(db, `journeys/${JOURNEY}`));
    assert.equal(successor.data().role, 'member', 'the whole batch must be atomic — even the otherwise-valid half must not land');
    assert.equal(other.data().role, 'member');
    assert.equal(owner.exists(), true);
    assert.equal(journey.data().ownerUid, OWNER, 'ownerUid must not have moved either');
  });
});

test('an outsider cannot read or touch the members subcollection at all', async () => {
  await seedJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true]]);
  const outsiderDb = testEnv.authenticatedContext(OUTSIDER).firestore();
  await assertFails(updateDoc(doc(outsiderDb, `journeys/${JOURNEY}/members/${SUCCESSOR}`), { role: 'owner' }));
});

test('sole remaining member (the owner) can delete self and mark the journey deleted in one commit — no new rule needed', async () => {
  await seedJourney([[OWNER, 'owner', true]]);
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  const batch = writeBatch(ownerDb);
  batch.update(doc(ownerDb, `journeys/${JOURNEY}`), { deleted: true });
  batch.delete(doc(ownerDb, `journeys/${JOURNEY}/members/${OWNER}`));
  await assertSucceeds(batch.commit());

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const journey = await getDoc(doc(db, `journeys/${JOURNEY}`));
    const ownerDoc = await getDoc(doc(db, `journeys/${JOURNEY}/members/${OWNER}`));
    assert.equal(journey.data().deleted, true, 'journey data still exists — only the flag changed');
    assert.equal(ownerDoc.exists(), false);
  });
});

test('a non-owner cannot mark the journey deleted', async () => {
  await seedJourney([[OWNER, 'owner', true], [SUCCESSOR, 'member', true]]);
  const successorDb = testEnv.authenticatedContext(SUCCESSOR).firestore();
  await assertFails(updateDoc(doc(successorDb, `journeys/${JOURNEY}`), { deleted: true }));
});
