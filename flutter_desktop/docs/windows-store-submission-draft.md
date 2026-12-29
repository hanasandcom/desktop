# Microsoft Store submission preparation

Status: preparation only. Hanasand has no Partner Center account or reserved app identity. This document is a listing draft; it is not a package approval or Store submission.

## Listing draft

- **Product name:** Hanasand Desktop
- **Platform:** Windows desktop, x64
- **Suggested category:** Business (confirm in Partner Center)
- **Privacy policy:** <https://hanasand.com/privacy>
- **Support:** <https://hanasand.com/support>
- **Support email:** <contact@hanasand.com>

**Short description**

Access Hanasand’s security, content, infrastructure, organization, and developer workflows from a native desktop app.

**Description**

Hanasand Desktop brings your Hanasand workspace to Windows. Sign in to review threat intelligence and exposure alerts, manage cases and organization workflows, work with files and albums, and access developer and infrastructure tools from one desktop app. Available features depend on your Hanasand account and organization permissions.

**Feature bullets**

- Review threat intelligence, exposure alerts, and cases.
- Work with files, images, albums, and shared workspaces.
- Access organization, infrastructure, and developer workflows.
- Sign in with your Hanasand account; permissions remain account-controlled.

Confirm all copy against the release candidate before submission.

## Current package facts

- Flutter package version: `0.1.177+177`; the Store package version must have four numeric parts (`0.1.177.0`).
- `packaging/build-msix.ps1` creates an x64 MSIX but defaults to `Example.HanasandDesktopTest` / `CN=Example Test Publisher`. That test identity is deliberately rejected for Store validation and is not uploadable as a Store package.
- The Store package needs the exact `Identity Name`, publisher distinguished name, and publisher display name from the Product Identity page in the verified Partner Center account.
- The manifest declares `runFullTrust` and `Microsoft.VCLibs.140.00.UWPDesktop`. Explain the full-trust requirement and verify the dependency/capability set with Windows App Certification Kit.
- Store distribution is signed by Microsoft; a separate paid code-signing certificate is not required. Local unsigned/test-identity packages are for validation only.
- Package icons in `packaging/build-msix.ps1` are not a complete set of Store listing assets.

## Test-identity certification evidence

- On 2026-12-27, GitHub Actions Windows run [52113693212](https://github.com/hanasandcom/desktop/actions/runs/52113693212) ran Windows App Certification Kit against the unsigned test-identity MSIX from commit `6d3749b944e003b4930018250d5a837c5d76a7dd`.
- The runner log reports Windows Server 2025 (build 26100), WACK completion, `WACK_EXIT_CODE=0`, and success for each listed certification task. The report and status were uploaded as artifact `wack-test-identity-6d3749b944e003b4930018250d5a837c5d76a7dd` (artifact ID `17978750358`, SHA-256 `dfe5b93c00dbd7399f8e95f29de4f868913e35f678a1d9ac5b04c6d93c5ef210`).
- This is validation of the placeholder `Example.HanasandDesktopTest` identity only. It does not establish Store identity readiness, certify a reserved-identity package, or authorize submission. The current runner log did not expose the installed WACK product version; the workflow now records that version on its next run.

## Required work after identity reservation

1. Open a verified Company Partner Center account and reserve the app name.
2. Copy the exact three identity values into the packaging command; build a fresh Release x64 MSIX and run `packaging/verify-msix.py` with those values.
3. Run Windows App Certification Kit, then install and test the identity-matched package on a clean supported Windows device.
4. Complete the Store age-rating questionnaire from the real product behavior and content.
5. Supply a listing logo and at least one real current-app desktop screenshot. Microsoft recommends four or more; desktop screenshots must be at least 1366×768 PNG and no more than 50 MB. The existing 1080×752 auth QA captures are too small and must not be used as Store screenshots.
6. Confirm listing text, supported languages, support contact, privacy URL, markets, pricing, and release visibility in Partner Center.
7. Submit for certification only after feature and platform parity is reviewed. No submission is authorized by this preparation document.

## Inputs the account owner must provide

- Verified Company Partner Center account (the user previously confirmed there is no current account).
- Reserved app name and exact package identity name, publisher distinguished name, and publisher display name.
- Legal business verification details requested by Microsoft.
- Final age-rating questionnaire answers, supported Store languages/markets, pricing, and release visibility.
- Approval of listing copy and the final Store screenshots/logo.

## References

- [Hanasand privacy policy](https://hanasand.com/privacy)
- [Hanasand support](https://hanasand.com/support)
- [Partner Center developer account setup](https://learn.microsoft.com/en-us/windows/apps/publish/partner-center/open-a-developer-account)
- [Microsoft Store MSIX readiness checklist](https://learn.microsoft.com/en-us/windows/apps/publish/store-readiness-checklist)
- [MSIX screenshots and images](https://learn.microsoft.com/en-us/windows/apps/publish/publish-your-app/msix/screenshots-and-images)
