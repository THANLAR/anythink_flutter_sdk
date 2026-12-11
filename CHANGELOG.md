## 0.1.0

Initial public release of the unofficial Anythink SDK for Dart and Flutter.

- Add project-user sessions with secure-store injection, coordinated refresh, and a bounded HTTP transport.
- Add typed records, file uploads and signed download links, search, named workflow triggers, user-owned integrations, subscriber payments, and push actions.
- Include an offline Flutter example, API guides, and a coverage matrix.

- Add current-user profile editing and typed permission, role, and administrator checks.
- Add file folder discovery and file moves, browser push key retrieval, and optional subscription targeting for offer redemption.
- Accept file upload metadata on HTTP 200 and 201, and reject ambiguous same-field record filters.
- Validate project routes before starting refresh and use the browser's actual origin for the same-origin credential guard.
- Organize authentication, transport, and domain services into separate source directories while preserving the public package import. Share JSON body encoding and pagination logic across services.
- Abort failed multipart requests, report upload source errors safely, and classify unrepresentable page timings as protocol errors.
- Verify the Flutter example's locked dependencies and build Android, iOS, and WebAssembly in CI.
- Discard uncertain persisted sessions when close interrupts a token rotation or an unpublished sign-in write. Attempt to revoke newly issued credentials when persistence fails.
- Cancel late responses and stalled upload sources. Report invalid multipart inputs separately from network failures.
- Add typed file deletion under the current user's file permissions.
- Require a credential-free injected transport for same-origin browser use. Allow callers to disable the authenticated JSON GET replay when a legacy route has side effects.
- Accept an initiating user ID when verifying or restoring an Apple purchase to guard against account switches.
- Add an opt-in hosted sandbox suite, targeted regression tests, and an engineering review.

Live API verification was blocked because activating an Anythink project requires payment. The release uses fixture-backed API tests and local platform checks.
