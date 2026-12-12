# iPlay3

- Target iPad 3, ARMv7 and iOS 9 with Objective-C, C and UIKit. Take the build and packaging approach from iFrame3. Keep the projects separate.
- Stream mono and stereo FLAC from SMB only. Keep credentials outside source control. Use the active iOS audio route and verify the actual sample rate after activation. Keep output selection independent of receiver brand.
- Use test-driven development for each behavior and fix. Write a failing test, check its failure reason, implement the smallest change that passes it, then refactor with the suite green. Add regression coverage for defects.
- Before every push, run the complete local test suite first. Run Infer only after every test passes. If anything fails, fix it and restart from the full test suite. Push only after both stages succeed on the same revision. Never bypass the pre-push hook or treat an unavailable analyzer as a pass.
- Keep local regression tests discoverable as test_*.py. Include wrappers for native tests. The Infer integration probe runs at the start of stage two. Check first-party C and Objective-C sources in ios/ with their headers. A finding or capture error blocks the push. When adding SDK-dependent code, provide the required local analysis setup before pushing it.
- Use GitHub Actions for iOS builds, Apple SDK checks, signing and package verification. Follow iFrame3's GitHub-hosted macOS workflow with the pinned iPhoneOS 10.3 SDK and armv7-apple-ios9.0 target. Keep the workflow independent of local Macs and private LAN services.
- Download verified DEB and IPA artifacts on Windows. Verify production packages on the actual iPad. Document public interfaces and non-obvious logic in English.
