# Task Inbox

A Flutter example for the unofficial Anythink Dart SDK. The app signs in, loads a typed list of tasks, and sends filter and page requests through the SDK.

## Run without an account

Use Flutter 3.50.1 or later. From this directory, run:

```sh
flutter pub get
flutter run -d chrome --web-port=8080
```

Select **Open demo**. You should see three tasks. Select **Load more** to see the remaining tasks, then **Completed** to see the two completed rows. Select **Sign out** to return to the demo screen. This mode uses an in-memory HTTP fixture and makes no Anythink requests. An Android emulator or iOS simulator can run the same example by replacing `chrome` with an ID from `flutter devices`.

## Connect a live project

1. In a disposable Anythink project, create an entity with API name `tasks`. Add a text field named `title` and a boolean field named `completed`.
2. Create two records, such as **Draft a proposal** with `completed=false` and **Create the Tasks entity** with `completed=true`.
3. Create a project user or register a test user and confirm the email if required. Enable API access and `tasks:read` for that user's role. If the entity has row-level security enabled, grant the test user access to the sample records.
4. Use the number after `/org/` in the project's dashboard URL. Replace `12345` below with that ID.
5. On web, add `http://localhost:8080` to the project's allowed application URLs. Use a device target when validating native app behavior.

```sh
flutter run -d chrome --web-port=8080 --dart-define=ANYTHINK_PROJECT_ID=12345
```

Enter the project's test user credentials in the app. The completed filter should show only completed records. The example reads data and keeps sessions in memory. The project ID may be compiled into the app. Enter passwords through the form and keep administrator credentials, API keys, and provider secrets out of application configuration. [Anythink mobile app guide](https://docs.anythink.cloud/use-cases/mobile-app-backend) · [Anythink security model](https://docs.anythink.cloud/deploy/security-model)

| Symptom | Check |
| --- | --- |
| Sign-in returns `401` | Project ID, password, active user status and required confirmation. |
| Sign-in returns `403` | Check that the disposable project is active and that you are using its numeric Org ID. |
| Reading tasks returns `403` | Role API access, `tasks:read`, and field permissions. |
| Task list is empty | Records exist, the filter matches, and the user has row access. |
| The browser can't reach the API | The configured origin matches the app's protocol, hostname, and port. Browser network tools can confirm CORS. |
| The app reports a schema mismatch | Use the exact `tasks`, `title`, and `completed` API names and expected field types. |

## Verify the example

From this directory, use the app lockfile to reproduce the dependencies used in CI. The widget tests exercise the offline flow and validate the live configuration form.

```sh
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub --platform chrome
flutter build web --no-pub --wasm
```

For native build checks, run `flutter build apk --debug --no-pub` with the Android toolchain, or `flutter build ios --release --no-codesign --no-pub` on macOS with Xcode. These checks compile the example. A device install and live project access require their own verification. [Flutter platform setup](https://docs.flutter.dev/install)
