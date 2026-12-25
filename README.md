# Anythink SDK for Dart and Flutter

An **unofficial**, community-maintained SDK for the Anythink project REST API. It provides project-user sessions, typed record queries, teams, files, search, workflow triggers, user-owned integrations, subscriber payments, and push actions. The library requires Dart 3.8 or later.

Live API verification was blocked because activating an Anythink project requires payment. The release was tested with local API fixtures and an offline Flutter example. [Release readiness](doc/release-readiness.md)

## Install

For Flutter, run `flutter pub add anythink_flutter_sdk`. For Dart, run `dart pub add anythink_flutter_sdk`. [Package on pub.dev](https://pub.dev/packages/anythink_flutter_sdk)

## Try the Flutter example

With Flutter 3.50.1 or later, run these commands from this checkout.

```sh
cd example
flutter pub get
flutter run -d chrome --web-port=8080
```

Select **Open demo** to try sign-in, task filtering, paging, and sign-out with local fixtures. For hosted use, enter the numeric Org ID and sign in as a project user with access to the example entity. The example guide covers the schema, permission setup, and running on Android or iOS. [Task Inbox example](example/README.md)

## Read records as a project user

```dart
import 'package:anythink_flutter_sdk/anythink_flutter_sdk.dart';

Future<List<AnythinkJson>> readOpenTasks({
  required String projectId,
  required String email,
  required String password,
}) async {
  final client = AnythinkClient(project: AnythinkProject.cloud(id: projectId));
  const completed = AnythinkField<bool>('completed');

  try {
    await client.auth.signInWithPassword(email: email, password: password);
    try {
      final page = await client.records.jsonEntity('tasks').list(
        query: AnythinkRecordQuery(
          pageSize: 25,
          fields: ['title', completed.name],
          filters: [completed.equalTo(false)],
        ),
      );
      return page.items;
    } finally {
      await client.auth.signOut();
    }
  } finally {
    await client.close();
  }
}
```

Use a project user whose app role has API access and `tasks:read`. Keep credentials out of app configuration. For an interactive app, create one client for the app session, listen to `auth.sessionChanges` for UI state, and call `auth.signOut()` on the user's sign-out action. To persist sessions, supply an OS-backed store and call `auth.restore()` at startup. [Session and storage guide](doc/api-guide.md#project-configuration-and-sessions)

## Teams and groups

After signing in, use `client.groups.listMine()` to read the current user's membership roles. To join a team using a code, call `client.groups.join(code)` and distinguish `isJoined` from `isPendingApproval`. Group managers can invite members, manage roles, and approve requests where authorized by the server. [Teams guide](doc/api-guide.md#teams-and-groups)

## Documentation and review

| Resource | Contents |
| --- | --- |
| [Dart API reference](https://pub.dev/documentation/anythink_flutter_sdk/latest/) | Classes, methods, parameters, errors, and models |
| [API guide](doc/api-guide.md) | Typed record schemas and filters, sessions, file handoff, payments, and error handling |
| [API coverage matrix](doc/api-coverage.md) | Supported routes, credentials, upstream evidence, and boundaries |
| [Release-readiness report](doc/release-readiness.md) | Fixture-backed checks, hosted verification, and adoption gates |
| [Engineering review](doc/engineering-review.md) | Adoption findings, design decisions, and unresolved contracts |
| [Sandbox integration suite](doc/sandbox-validation.md) | Disposable project setup and live checks |
| [Contributing](CONTRIBUTING.md) | Repository layout, local checks, and contract change guidance |

The SDK is distributed under the MIT license. [License](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
