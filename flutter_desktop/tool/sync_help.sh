#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -f "$work/main.swift" "$work/help"; rmdir "$work"' EXIT
cp ../Sources/Hanasand/Models/440-NativePublicInfo.swift "$work/main.swift"
cat >> "$work/main.swift" <<'SWIFT'
import Foundation
extension NativePublicInfoPage: Encodable {}
extension NativePublicInfoPage.Kind: Encodable {}
extension NativePublicInfoSection: Encodable {}
extension NativePublicInfoLink: Encodable {}
extension NativePublicInfoPlan: Encodable {}
extension NativePublicInfoFAQ: Encodable {}
typealias Page = NativePublicInfoPage
struct Help: Encodable {
 let pages: [Page] = [.home,.about,.faq,.contact,.pricing,.scannerSolution,.monitoringSolution,.reservedUsernames,.cookies,.cookieSettings,.privacy,.terms,.securityContact]
 let questions = Page.faqItems
 let reserved = Page.reservedNames
 let plans = Page.plans
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
let json = String(decoding:try encoder.encode(Help()),as:UTF8.self)
precondition(!json.contains("'''"))
print("// Generated from the Swift public information model by tool/sync_help.sh.")
print("const helpSnapshot = r'''")
print(json)
print("''';")
SWIFT
swiftc "$work/main.swift" -o "$work/help"
"$work/help" > lib/public/help_snapshot.dart
