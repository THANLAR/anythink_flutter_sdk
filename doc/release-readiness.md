# Release readiness

## Scope of 0.2.0

`0.2.0` completes public API documentation and closes several contract gaps found in the Anythink CLI review. The SDK remains unofficial and MIT-licensed. The original Anythink CLI, TypeScript SDK, and Flutter notices are preserved. [Repository](https://github.com/THANLAR/anythink_flutter_sdk) · [Third-party notices](../THIRD_PARTY_NOTICES.md)

The offline Task Inbox demonstrates sign-in, typed records, filtering, pagination, and sign-out without an account. The API guide covers the client lifecycle and extensions. The coverage matrix maps app-facing operations to their authority and contract evidence. [Task Inbox](../example/README.md) · [API guide](api-guide.md) · [Coverage matrix](api-coverage.md)

## Pub points

Local Pana 0.23.19 scored the release candidate at 160/160 and found Dartdoc on 307 of 307 public API elements. CI enforces both the full score and 100% coverage. Pub.dev calculates its own score after publication. [Official scoring criteria](https://pub.dev/help/scoring) · [Pana release](https://pub.dev/packages/pana/versions/0.23.19)

## Local verification

| Check | Result |
| --- | --- |
| Dart SDK | 64 tests passed on Dart 3.8.0 and 3.14.0. Chromium passed 65 tests with each compiler, Dart2JS and Dart2Wasm. The new fixtures cover null and presence filters, file updates and reprobes, blank HTTP success bodies, and rate-limit header fallbacks. |
| Flutter example | Three widget tests passed on both the Flutter 3.50.1 native test runner and headless Chromium. They cover offline sign-in, paging, filtering, sign-out, and live form/configuration validation. The Flutter analyzer reported no issues. |
| Example builds | Android debug APK, unsigned iOS release app, and Flutter web Wasm builds passed. Device installation and signing were outside the local checks. |
| API docs and CI | CI pins Pana, scores and checks documentation coverage on a clean archive, checks the example's locked dependencies, and builds Android, web, and unsigned iOS. [CI runs](https://github.com/THANLAR/anythink_flutter_sdk/actions/workflows/quality.yml) |
| Package validation | `dart pub publish --dry-run` validates the release archive and manifest without publishing. |

## Reproduce the local checks

```sh
dart pub get --no-example
dart format --output=none --set-exit-if-changed lib test integration_test
dart analyze --fatal-infos
dart test --reporter expanded
dart test --platform chrome --reporter expanded
dart test --platform chrome --compiler dart2wasm --reporter expanded
dart doc
dart pub global activate pana 0.23.19
dart pub global run pana --exit-code-threshold 0 .

cd example
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub --platform chrome
flutter build web --no-pub --wasm
flutter build apk --debug --no-pub
```

On macOS with Xcode, run `flutter build ios --release --no-codesign --no-pub` from `example/`. For the CI-equivalent lockfile check use Flutter 3.50.1.

A full dependency downgrade selects transitive test tools that fail to compile on Dart 3.8.0. Compatible dependency resolution and a downgrade restricted to `http` and `http_parser` passed. The root library leaves its developer tool transitives to the Dart resolver.

## Verification limits

| Gate | What needs confirmation |
| --- | --- |
| Live project behavior | Live API verification was blocked because activating an Anythink project requires payment. Hosted authentication, refresh, row visibility, record access, files, workflows, and CORS remain unverified. [Sandbox suite](sandbox-validation.md) |
| Native provider flows | Run Apple and Google credential acquisition and exchange with a configured project. Exercise an Apple sandbox purchase, restore, entitlement updates and account binding. Send and tap signed push actions on a real device, including token ownership after account switch. |
| Incomplete contracts | Confirm mobile magic-link redemption, user-owned OAuth callback handling, and the push unlink or transfer lifecycle before expanding coverage. |
| Operational support | Decide who handles API compatibility reports and which contracts can be exercised in credentialed staging CI. |

Official adoption and production support remain subject to hosted and provider verification. [Engineering review](engineering-review.md)
