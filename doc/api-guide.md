# API guide

Import `package:anythink_flutter_sdk/anythink_flutter_sdk.dart`. The public library exports project configuration, session and error types, domain clients, and record schema helpers. Start with the [Flutter Task Inbox example](../example/README.md) for a working UI and [API coverage](api-coverage.md) for the supported routes.

## Project configuration and sessions

`AnythinkProject.cloud(id: ...)` selects the hosted project API. `AnythinkProject(id: ..., origin: ...)` accepts a custom HTTPS origin configured by the application. Use an origin without a path and supply the numeric project ID separately.

Keep one `AnythinkClient` for a session. `auth.sessionChanges` emits the current snapshot and later updates without exposing tokens. Get the signed-in user's numeric user ID and profile fields with `auth.getCurrentUser()`. The server authorizes requests.

The default store is in-memory. For persistence, implement `AnythinkSessionStore` over an OS-backed secure store. Use one value per SDK-supplied key and replace it atomically. A null write deletes the pair. Use one active client per storage key across instances and isolates. Call `auth.restore()` at startup, and use `auth.signOut()` to clear local credentials and attempt remote revocation. `close()` normally preserves a committed session. It clears the stored pair if close interrupts token rotation or the store write for an unpublished sign-in. [Token lifecycle](https://docs.anythink.cloud/guides/authentication/sign-in)

Concurrent refresh callers share one exchange. An authorized GET can replay once, using the newer token for the same session. Writes are sent once. A definitive refresh rejection or uncertain rotation outcome clears the local pair. A throttled refresh preserves the pair and respects a supplied retry time.

Use `auth.updateProfile(firstName: ..., lastName: ...)` to edit the active user's name. `listPermissions`, `hasPermission`, `hasRole`, and `isAdministrator` support permission-aware UI. A role can hold a permission while its API Access switch is off, so check `AnythinkUser.canAccessApi` for an entity API access hint. Treat a missing flag as unknown and handle server denials. [Anythink roles and permissions](https://docs.anythink.cloud/guides/authentication/roles-and-permissions#check-what-someone-can-do)

## Model your records

A reusable schema declares the entity and its decoder once. Typed fields give filters a value type and also provide the names to project or sort on. Project responses can leave out fields because of projection or access restrictions. Your decoder can accept that explicitly, or fail fast on required fields as the example does.

```dart
const title = AnythinkField<String>('title');
const completed = AnythinkField<bool>('completed');
final tasks = client.records.fromSchema(ReviewTask.schema);
final page = await tasks.list(
  query: AnythinkRecordQuery(
    fields: [title.name, completed.name],
    filters: [completed.equalTo(false)],
    pageSize: 25,
  ),
);
```

See [the example's typed model](../example/lib/review_task.dart) for the schema and decoder. Use `publicFromSchema` for public, read-only entities. Use `jsonEntity` and `publicJsonEntity` while exploring a schema. `pages()` loads on demand and binds a signed-in iteration to its starting session. Page offsets can shift if records change while you read.

On writes, pass explicit field values and keep read and write shapes separate. For example, a relationship can be an expanded object on read and an ID on write. An omitted value is distinct from an explicit null. Use comparison operators for same-field ranges and `oneOf` for a choice of values. Equality or `oneOf` can be combined with conditions on other fields. [Filter operators](https://docs.anythink.cloud/reference/filter-operators#record-list-filters) · [Field types](https://docs.anythink.cloud/reference/field-types)

Build-time generation may be useful for larger projects once Anythink confirms stable schema and projection conventions. Project OpenAPI exports omit relevant operations and fields, and reading those exports requires extra permissions. A compact handwritten schema works with a regular user's token and keeps app-specific decoding explicit. [Project OpenAPI coverage](https://docs.anythink.cloud/guides/rest-api/project-api-docs)

The SDK also supports the CLI's null sentinels and tests for the presence or absence of related records. Keep each null or presence condition on its own field. Conditions on other fields still combine normally.

```dart
const publishedAt = AnythinkField<String>('published_at');
final query = AnythinkRecordQuery(
  filters: [publishedAt.isNotNull(), AnythinkFilter.exists('author')],
);
final articles = await client.records.jsonEntity('articles').list(query: query);
```

The documented comma-separated range form stays available for comparisons on one field. [CLI filter tests](https://github.com/anythink-cloud/anythink-cli/blob/3b793cf800d47255a8e56b0840859ccf05174016/tests/ListItemsQueryTests.cs)

## Work with other project features

- **Files.** Pass a stream and exact byte length to `files.upload`. Uploads are private by default. The SDK verifies byte counts and cancels the input on timeout or close. The browser client buffers multipart requests. Use `listFolders(recursive: true)` to build a folder picker and `move` to place a file in a folder. Call `updateMetadata` for descriptions, alternative text, tags or custom metadata. Call `reprobe` to queue a fresh media inspection. To attach a file to a record, write its ID in the file field's array. Use `getDownloadLink` with a credential-free client or viewer and treat the short-lived URL as a credential. [Files guide](https://docs.anythink.cloud/guides/database/files)
- **Search and workflows.** Use `search.query` with the search-specific filter expression or explicit public mode. `workflows.trigger` completes when the server queues the job. Give the app role only the intended trigger permission and have the workflow validate the authenticated user's access before side effects. [Search](https://docs.anythink.cloud/guides/database/search) · [Workflow API routes](https://docs.anythink.cloud/guides/rest-api/webhooks)
- **Integrations.** Use `listMyConnections` to show owned connections and the app-facing methods to rename, pause or disconnect them. App-owned OAuth setup and provider secrets need their separately configured routes and trust boundaries. [User connections](https://docs.anythink.cloud/guides/integrations/user-connections)
- **Payments.** Use `getOptions` for provider routing and `getEntitlement` at an intentional point in the app because evaluation can start a trial. Pass `subscriptionId` to `redeemOffer` when the offer targets a specific subscription. For Apple, capture the initiating user's numeric ID and use it as `expectedUserId` for verification or restore. Bind StoreKit's `appAccountToken` to that user's `gid` when initiating the purchase. Check `grantsAccess` on the verification result. [Entitlements](https://docs.anythink.cloud/guides/payments/offers-trials-and-entitlements) · [Apple verification](https://docs.anythink.cloud/guides/payments/apple-in-app-purchases)
- **Push.** Get the VAPID public key with `getVapidPublicKey` before subscribing in the browser. Register the resulting web push token or an FCM token under the current session. Use the signed notification ID for an action receipt. Device ownership can conflict after an account switch. The SDK surfaces the conflict for app handling. [Push roles and routes](https://docs.anythink.cloud/guides/workflows/push-notifications)

## Teams and groups

Use the signed-in project user's session for team self-service. An emailed invitation may be previewed anonymously with `client.groups.previewInvite(token)`; accepting it requires a matching authenticated account. Never log invite tokens or join codes.

```dart
final memberships = await client.groups.listMine();
final result = await client.groups.join(code);
if (result.isJoined) {
  // Refresh team data and membership.
} else if (result.isPendingApproval) {
  // Show a pending request, not access to team data.
}
```

Group managers can use `listMembers`, `inviteByEmail`, `createJoinCode`, `listInvites`, `approveRequest`, `declineRequest`, `revokeInvite`, `updateMemberRole`, and `removeMember`. The current user can list, accept, decline and withdraw their own invitations/requests. Treat permission flags as UI hints only; the server authorizes each request. Creating a code may revoke an existing code. Project-wide group creation, deletion and direct member insertion remain operator responsibilities.

## Errors and dependency injection

Catch `AnythinkException` and use `kind`, `statusCode`, `traceId`, and `retryAfter` for app feedback. A `403` can indicate permissions or quota. A record `404` can mean it is absent or hidden. Transport, malformed-protocol, and storage failures have distinct error kinds. Exceptions omit credentials, request URLs, and response text. Application decoders can also throw their own validation errors. [REST error semantics](https://docs.anythink.cloud/reference/rest-api#errors)

When a request returns `429`, use `retryAfter` when available. The SDK checks `Retry-After`, then the response body's `retry_after`, then the CLI-compatible `X-RateLimit-Reset` hint. The SDK surfaces the wait and leaves application retries to the caller. [Reference HTTP client](https://github.com/anythink-cloud/anythink-cli/blob/3b793cf800d47255a8e56b0840859ccf05174016/src/Client/HttpApiClient.cs)

Inject an HTTP client, clock, or session store for tests. A supplied HTTP client is borrowed. It must honor redirect controls, omit ambient credentials, and avoid replaying requests. In browsers, the default transport is available when the page and API have different origins. Same-origin browser deployments require an injected client configured to omit cookies. `requestJson` supports project-relative JSON routes using the same user or explicit anonymous authority. Set `retryUnauthorized: false` for legacy GET endpoints with side effects.

## Source layout

The package entry point lists its public exports explicitly. The [client](../lib/src/client.dart) owns composition, JSON request encoding and the service constructors. [Auth](../lib/src/auth/auth.dart) owns session transitions, refresh coordination and the persisted token pair. The [transport](../lib/src/transport/transport.dart) owns request confinement, deadlines, cancellation and bounded responses. Services under `lib/src/services/` assemble API requests and decode their domain responses. [Pagination](../lib/src/pagination.dart) decodes the list metadata shared by records, files and search.

Dart library parts let the services share the client's private request and session helpers. The wire transport is a separate internal library. Flutter-specific setup stays in the runnable example, and the core consumes secure storage through the `AnythinkSessionStore` interface.
