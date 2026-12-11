# Live sandbox validation

This opt-in suite sends real HTTP requests to the hosted Anythink project API. Its test accounts need no administrative credentials. The default unit suite uses fixtures and provides separate evidence. A successful unit or Flutter example run says nothing about the availability or behavior of a live project.

## Prepare a disposable project

1. Create a disposable hosted Anythink project. Create two dedicated, non-administrator app roles with API access and two active, confirmed test users. Anythink's built-in Standard User is intended for teammates and has additional permissions.
2. Create an entity with API name `sdk_review_items`, text field `title`, and boolean field `workflow_seen`. Enable row-level security. The owner role needs entity read, create, update, and delete. The reader role needs entity read. Ensure records that the owner creates through REST are visible to that user and hidden from the reader.
3. Create one marker record with title `sdk-review-sandbox-v1` and grant read access to both fixture users. Note its numeric record ID. This synthetic marker and the standard-user checks must pass before any record, file, or workflow mutation.
4. Grant the owner file create, read and delete permissions, and `anythink_workflows:trigger`. Keep both of those privileges from the reader. Use an otherwise empty file area.
5. Configure an API-triggered workflow on route `sdk-review-echo`. Filter by the supplied record ID and the supplied `sdk-review-workflow-` test title, then set that record's `workflow_seen` to true. Use only the fixture entity. The workflow should have no external actions. The suite separately checks HTTP acceptance and polls the fixture for execution.

Sign-in is by ordinary project users. The API applies user and row permissions. The workflow itself runs as a trusted service, so it must be scoped to the specific synthetic record. [Sign-in and sessions](https://docs.anythink.cloud/guides/authentication/sign-in) · [Record access](https://docs.anythink.cloud/guides/authentication/groups-and-row-level-security) · [Workflow API routes](https://docs.anythink.cloud/guides/rest-api/webhooks#start-a-workflow-with-an-http-call)

## Supply credentials locally

Place a JSON file outside the SDK checkout using the following shape. Use a local editor or a CI secret mount to fill it in. The conventional path is `~/.config/anythink-sdk/sandbox.json`. The executable can also read an external file at the path supplied by `ANYTHINK_SANDBOX_CONFIG`. Give the file mode `600` on macOS or Linux.

```json
{
  "sandbox": true,
  "project_id": "12345",
  "marker_id": 1,
  "owner_email": "owner@example.test",
  "owner_password": "<local fixture password>",
  "reader_email": "reader@example.test",
  "reader_password": "<local fixture password>"
}
```

The SDK's hosted API origin is fixed for these checks. In the CLI, look up the project's status, numeric **Org ID**, and API URL under `anythink projects list`. The billing project UUID is a different identifier. The full suite rejects a credential file inside the SDK checkout, missing fixture confirmation, privileged users, or a missing marker. Passwords, refresh tokens, authorization headers, and signed file URLs stay out of test output. Keep passwords out of chat, shell arguments, and checked-in fixtures.

## Run and interpret the suite

From the SDK directory:

```sh
dart pub get --no-example
dart test integration_test/sandbox_test.dart --reporter expanded
```

For authentication diagnosis on an authorized disposable project, run `ANYTHINK_SANDBOX_AUTH_ONLY=1 dart test integration_test/sandbox_test.dart --reporter expanded`. That mode only operates on fixture user sessions and reads the current user and role. You can run it before creating the marker.

The suite verifies the current user, concurrent refresh and pair rotation, restart and sign-out, server rejection of a revoked refresh token, record creation/update/delete and filtered reads, the second user's permissions, private file upload and signed bytes, workflow acceptance and completion, and several error statuses. It releases sessions and attempts to delete its own files and records. If the backend accepts a create request but fails to return its ID, inspect the disposable project for leftover items or filenames prefixed with `sdk-review-`. Keep the marker record for subsequent runs.

Compare a discrepancy with the documented route or the CLI source and preserve a sanitized status and payload shape for maintainers. If sign-in returns HTTP 403 and Anythink reports `Organisation not active`, confirm the active status, numeric Org ID and API URL with the project owner. Provisioning requires a separate sandbox administrator profile in the CLI. Keep it out of the SDK's test configuration. The suite deliberately fails before issuing requests when its credential file is absent.
