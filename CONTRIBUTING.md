# Contributing to the Anythink Dart SDK

Use Dart 3.8 or later for the library and Flutter 3.50.1 or later for the example. Import the SDK through `package:anythink_flutter_sdk/anythink_flutter_sdk.dart`. Keep application-only Flutter dependencies in `example/`.

## Repository layout

| Path | Purpose |
| --- | --- |
| `lib/anythink_flutter_sdk.dart` | Supported public exports |
| `lib/src/` | Client, platform transport, session coordination, and domain APIs |
| `test/` | SDK behavior and wire-contract fixtures |
| `integration_test/` | Opt-in hosted checks against a disposable project |
| `example/` | Flutter Task Inbox and its widget tests |
| `doc/` | User guides, endpoint coverage, and review evidence |

## Run the checks

```sh
dart pub get --no-example
dart format --output=none --set-exit-if-changed lib test integration_test
dart analyze --fatal-infos
dart test
dart test --platform chrome
dart doc
```

Run the example's Flutter checks after changes that affect the public API or platform behavior. The hosted suite uses a private credential file outside the checkout and separate project-user roles. Keep local credentials and signed URLs out of issues and test logs. [Flutter example](example/README.md) · [Hosted setup](doc/sandbox-validation.md)

For API changes, document the route, request and response shape, authorization, and source of the contract in the coverage matrix. Add a focused regression case when behavior changes. Qualify evidence from mocks and call out differences between Anythink documentation, reference code, and observed responses. [API coverage matrix](doc/api-coverage.md)

Update the changelog when a change affects SDK consumers. Keep the Anythink reference checkout and upstream notices intact. Publishing requires review of package ownership and distribution. [Third-party notices](THIRD_PARTY_NOTICES.md) · [Release gates](doc/release-readiness.md)
