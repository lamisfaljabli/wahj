//
//  FriendsErrorMessage.swift
//  Wahj
//
//  What the person reads when something in Friends fails: a short message in their
//  language (Arabic or English) instead of the backend's technical English text (CloudKit's
//  "Error saving record <member> … Atomic failure", or Firestore's NSError text). The technical
//  details stay in the Friends log (journeyTrace) for diagnosing.
//
//  Phase 2 (2026-12-27): Friends moved from CloudKit to Firestore. The CKError branch below is
//  kept and tested on its own (FriendsErrorMessageTests.swift) as a general-purpose translator,
//  independent of any one caller — Firestore errors are the live Friends path now.
//

import CloudKit
import FirebaseFirestore
import Foundation

func friendsErrorMessage(_ error: Error) -> String {
    if let journey = error as? JourneyError {
        return journey.localizedDescription
    }
    if let firestore = error as NSError?, firestore.domain == FirestoreErrorDomain {
        switch FirestoreErrorCode.Code(rawValue: firestore.code) {
        case .unavailable, .deadlineExceeded:
            return byGender(male: String(localized: "ما فيه اتصال بالإنترنت. تأكد من الاتصال وحاول مرة ثانية."), female: String(localized: "ما فيه اتصال بالإنترنت. تأكدي من الاتصال وحاولي مرة ثانية."))
        case .unauthenticated, .permissionDenied:
            return String(localized: "ما عندك صلاحية لهذي الرحلة.")
        case .notFound:
            return String(localized: "الدعوة أو الرحلة ما عادت موجودة.")
        case .resourceExhausted:
            return String(localized: "خدمة الأصدقاء مشغولة الحين. حاول بعد شوي.")
        default:
            return String(localized: "صار خطأ، حاول مرة ثانية.")
        }
    }
    guard let cloud = error as? CKError else {
        return String(localized: "صار خطأ، حاول مرة ثانية.")
    }
    // Several records in one request: explain the first real failure (not "atomic failure").
    if cloud.code == .partialFailure, let inner = cloud.partialErrorsByItemID?.values
        .first(where: { ($0 as? CKError)?.code != .batchRequestFailed }) {
        return friendsErrorMessage(inner)
    }
    switch cloud.code {
    case .networkUnavailable, .networkFailure:
        return byGender(male: String(localized: "ما فيه اتصال بالإنترنت. تأكد من الاتصال وحاول مرة ثانية."), female: String(localized: "ما فيه اتصال بالإنترنت. تأكدي من الاتصال وحاولي مرة ثانية."))
    case .notAuthenticated:
        return JourneyError.notSignedIn.localizedDescription
    case .quotaExceeded:
        // Account storage, not device storage (confirmed 2027-01-01: a user with 63GB free on a
        // 256GB device still hit this — device free space and iCloud account quota are unrelated;
        // CKError.quotaExceeded is specifically the account's iCloud storage). Gender-neutral
        // (impersonal "يحتاج") instead of the previous feminine-only "فضّي", and points at iCloud's
        // own settings rather than the device's general Settings, which doesn't fix this at all.
        return String(localized: "مساحة حساب iCloud ممتلئة. يحتاج تفضية مساحة من إعدادات iCloud، وبعدها إعادة المحاولة.")
    case .serviceUnavailable, .requestRateLimited, .zoneBusy:
        // iCloud says how long to wait (HTTP 429): tell the person, rounded up.
        if let wait = cloud.retryAfterSeconds, wait > 0 {
            let seconds = Int(wait.rounded(.up))
            return String(localized: "خدمة iCloud مشغولة الحين. حاول بعد \(arabicNumber(seconds)) ثانية.")
        }
        return String(localized: "خدمة iCloud مشغولة الحين. حاول بعد شوي.")
    case .unknownItem:
        return String(localized: "الدعوة أو الرحلة ما عادت موجودة.")
    case .permissionFailure:
        return String(localized: "ما عندك صلاحية لهذي الرحلة.")
    default:
        // Unexpected: a general message plus the CloudKit error number, to report it.
        return String(localized: "صار خطأ في iCloud (رمز \(cloud.code.rawValue)). حاول مرة ثانية.")
    }
}
