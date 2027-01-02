// Tests for the permission boundary sweepExpiredInvites() (Shared/SharedJourneys.swift) relies
// on — the SAME existing `invites.delete` rule revokeInvite() already used, unchanged. Which
// invites actually get swept (expired/revoked only, never valid ones) is Swift-side filter logic
// already covered by WahjTests/InviteValidityTests.swift's onlyCancelledOrExpiredInvitesAreCleanedUp
// and lookupChecksFirstAndCancellingDeletes tests; this file only proves the Firestore permission
// the sweep depends on is exactly as narrow as intended.

import { test, before, beforeEach, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, setDoc, deleteDoc, getDoc } from 'firebase/firestore';

const OWNER = 'uidOwner';
const OTHER_USER = 'uidOther';
const JOURNEY = 'journeyA';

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

async function seedInvite(code, { expired = false, revoked = false } = {}) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, `invites/${code}`), {
      journeyId: JOURNEY, inviterUid: OWNER, inviterName: 'Lamis',
      habitTitle: 'قراءة', habitIcon: 'book', habitDays: [0, 1, 2, 3, 4, 5, 6],
      constellationIndex: 0, createdAt: new Date(),
      expiresAt: new Date(Date.now() + (expired ? -60_000 : 60_000)),
      revoked,
    });
  });
}

test('the inviter can delete their own expired invite (what the sweep does)', async () => {
  await seedInvite('EXPIREDCODE000000001', { expired: true });
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  await assertSucceeds(deleteDoc(doc(ownerDb, 'invites/EXPIREDCODE000000001')));
});

test('the inviter can delete their own revoked invite (what the sweep does)', async () => {
  await seedInvite('REVOKEDCODE000000002', { revoked: true });
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  await assertSucceeds(deleteDoc(doc(ownerDb, 'invites/REVOKEDCODE000000002')));
});

test('a different signed-in user cannot delete someone else\'s invite, expired or not', async () => {
  await seedInvite('EXPIREDCODE000000003', { expired: true });
  const otherDb = testEnv.authenticatedContext(OTHER_USER).firestore();
  await assertFails(deleteDoc(doc(otherDb, 'invites/EXPIREDCODE000000003')));

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const still = await getDoc(doc(context.firestore(), 'invites/EXPIREDCODE000000003'));
    assert.equal(still.exists(), true, 'rejected delete must not have landed');
  });
});

test('a valid (not expired, not revoked) invite is still deletable by its owner if ever asked — the sweep simply never asks, by its own Swift-side filter', async () => {
  await seedInvite('VALIDCODE00000000004', { expired: false, revoked: false });
  const ownerDb = testEnv.authenticatedContext(OWNER).firestore();
  await assertSucceeds(deleteDoc(doc(ownerDb, 'invites/VALIDCODE00000000004')));
});
