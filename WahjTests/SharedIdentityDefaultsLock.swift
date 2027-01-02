//
//  SharedIdentityDefaultsLock.swift
//  WahjTests
//
//  GoogleAuthIdentityTests and LaunchIntroTests both read/write the real UserDefaults.standard
//  keys AppIdentity owns (appleUserKey/googleUserKey/withoutAccountKey) — there's no isolated
//  per-test instance for them, since AppIdentity itself always reads .standard (2026-12-30:
//  traced two of the suite's intermittent failures to exactly this — Swift Testing runs
//  different suites' tests concurrently by default, so a GoogleAuthIdentityTests test and a
//  LaunchIntroTests test stomping on the same real keys at the same moment produced a genuine,
//  if rare, race — not a product defect in either AppIdentity or LaunchIntroSnapshot). Both
//  suites take this same lock around any section touching those keys, so they can never
//  interleave with each other even though Swift Testing may still schedule them concurrently.
//

import Foundation

enum SharedIdentityDefaultsLock {
    static let lock = NSLock()
}
