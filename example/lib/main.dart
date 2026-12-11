import 'dart:async';

import 'package:anythink_flutter_sdk/anythink_flutter_sdk.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'demo_backend.dart';
import 'review_task.dart';

void main() {
  runApp(
    const TaskInboxApp(
      projectId: String.fromEnvironment('ANYTHINK_PROJECT_ID'),
    ),
  );
}

class TaskInboxApp extends StatelessWidget {
  const TaskInboxApp({super.key, this.projectId = ''});

  final String projectId;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Task Inbox',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff266c56)),
    ),
    home: _Inbox(projectId: projectId),
  );
}

enum _TaskFilter {
  all('All', null),
  open('Open', false),
  completed('Completed', true);

  const _TaskFilter(this.label, this.completedValue);

  final String label;
  final bool? completedValue;
}

class _Inbox extends StatefulWidget {
  const _Inbox({required this.projectId});

  final String projectId;

  @override
  State<_Inbox> createState() => _InboxState();
}

class _InboxState extends State<_Inbox> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();
  final _tasks = <ReviewTask>[];

  AnythinkClient? _client;
  http.Client? _demoHttp;
  AnythinkUser? _user;
  AnythinkPage<ReviewTask>? _page;
  _TaskFilter _filter = _TaskFilter.all;
  String? _error;
  bool _busy = false;

  bool get _demo => widget.projectId.isEmpty;

  @override
  void initState() {
    super.initState();
    try {
      final project = AnythinkProject.cloud(id: _demo ? '1' : widget.projectId);
      _demoHttp = _demo ? createDemoBackend() : null;
      _client = AnythinkClient(project: project, httpClient: _demoHttp);
    } on ArgumentError {
      _error = 'Use the numeric project ID for ANYTHINK_PROJECT_ID.';
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _demoHttp?.close();
    final client = _client;
    if (client != null) unawaited(client.close());
    super.dispose();
  }

  Future<void> _run(Future<void> Function(AnythinkClient) action) async {
    final client = _client;
    if (client == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(client);
    } on AnythinkException catch (error) {
      if (!mounted) return;
      setState(() {
        if (client.auth.session == null) _resetUser();
        _error = _message(error);
      });
    } on FormatException {
      if (mounted) {
        setState(() {
          _error = 'Check that tasks has a text title and a boolean completed field.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _message(AnythinkException error) {
    final message = switch ((error.kind, error.statusCode)) {
      (AnythinkErrorKind.signedOut || AnythinkErrorKind.refreshUncertain, _) =>
        'Your session ended. Sign in again.',
      (_, 401) => 'Check your sign-in details and email confirmation.',
      (_, 403) => 'Check the project status, API access, and tasks:read.',
      (_, 404) => 'Check the project ID and the tasks entity.',
      (_, 429) => 'The project is rate-limited. Try again shortly.',
      (AnythinkErrorKind.network || AnythinkErrorKind.timeout, _) =>
        'Could not reach the API. On web, check the allowed application URL.',
      _ => 'The request could not be completed.',
    };
    final trace = error.traceId;
    return trace == null ? message : '$message Support trace: $trace';
  }

  void _resetUser() {
    _user = null;
    _page = null;
    _tasks.clear();
    _filter = _TaskFilter.all;
  }

  Future<void> _signIn() async {
    if (!_demo && !(_form.currentState?.validate() ?? false)) return;
    final email = _demo ? 'reviewer@example.test' : _email.text.trim();
    final password = _demo ? 'demo' : _password.text;
    await _run((client) async {
      if (client.auth.session == null) {
        try {
          await client.auth.signInWithPassword(
            email: email,
            password: password,
          );
        } finally {
          if (mounted) _password.clear();
        }
      }
      if (!mounted) return;
      final user = await client.auth.getCurrentUser();
      if (!mounted) return;
      setState(() => _user = user);
      await _load(client, page: 1);
    });
  }

  Future<void> _load(AnythinkClient client, {required int page}) async {
    final completed = _filter.completedValue;
    final result = await client.records
        .fromSchema(ReviewTask.schema)
        .list(
          query: AnythinkRecordQuery(
            page: page,
            pageSize: _demo ? 3 : 25,
            fields: [
              ReviewTask.titleField.name,
              ReviewTask.completedField.name,
            ],
            sortBy: 'id',
            filters: [
              if (completed != null)
                ReviewTask.completedField.equalTo(completed),
            ],
          ),
        );
    if (!mounted) return;
    setState(() {
      if (page == 1) _tasks.clear();
      _tasks.addAll(result.items);
      _page = result;
    });
  }

  Future<void> _signOut() => _run((client) async {
    setState(_resetUser);
    await client.auth.signOut();
  });

  Future<void> _loadMore() async {
    final page = _page;
    if (page == null || !page.hasNextPage) return;
    await _run((client) => _load(client, page: page.page + 1));
  }

  Future<void> Function(bool) _filterAction(_TaskFilter filter) =>
      (selected) async {
        if (!selected) return;
        setState(() {
          _filter = filter;
          _page = null;
          _tasks.clear();
        });
        await _run((client) => _load(client, page: 1));
      };

  @override
  Widget build(BuildContext context) {
    final user = _user;
    final theme = Theme.of(context);
    final error = _error;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Task Inbox'),
        actions: [
          if (user != null)
            TextButton(
              onPressed: _busy ? null : _signOut,
              child: const Text('Sign out'),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                Text(
                  _demo ? 'Offline demo' : 'Project ${widget.projectId}',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 16),
                if (_busy) const LinearProgressIndicator(),
                if (error != null)
                  Card(
                    color: theme.colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        error,
                        style: TextStyle(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ),
                if (user == null) _signInContent() else ..._taskContent(user),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _signInContent() {
    if (_demo) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Try sign-in, filters, and pagination with sample tasks.'),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _signIn,
            child: const Text('Open demo'),
          ),
        ],
      );
    }
    final hasSession = _client?.auth.session != null;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!hasSession) ...[
            TextFormField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'Email'),
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? 'Enter an email.' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              decoration: const InputDecoration(labelText: 'Password'),
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              validator: (value) =>
                  (value ?? '').isEmpty ? 'Enter a password.' : null,
            ),
            const SizedBox(height: 16),
          ],
          FilledButton(
            onPressed: _busy || _client == null ? null : _signIn,
            child: Text(hasSession ? 'Retry profile' : 'Sign in'),
          ),
          if (hasSession)
            TextButton(
              onPressed: _busy ? null : _signOut,
              child: const Text('Use another account'),
            ),
        ],
      ),
    );
  }

  List<Widget> _taskContent(AnythinkUser user) => [
    Text(user.email ?? 'Signed in'),
    const SizedBox(height: 16),
    Wrap(
      spacing: 8,
      children: [
        for (final filter in _TaskFilter.values)
          ChoiceChip(
            label: Text(filter.label),
            selected: filter == _filter,
            onSelected: _busy ? null : _filterAction(filter),
          ),
        TextButton.icon(
          onPressed: _busy
              ? null
              : () => _run((client) => _load(client, page: 1)),
          icon: const Icon(Icons.refresh),
          label: const Text('Refresh'),
        ),
      ],
    ),
    const SizedBox(height: 8),
    if (_page != null && _tasks.isEmpty)
      const Text('No tasks match this view.'),
    for (final task in _tasks)
      Card(
        child: ListTile(
          key: ValueKey(task.id),
          leading: Icon(
            task.completed
                ? Icons.check_circle_outline
                : Icons.radio_button_unchecked,
          ),
          title: Text(task.title),
          subtitle: Text(task.completed ? 'Completed' : 'Open'),
        ),
      ),
    if (_page?.hasNextPage ?? false)
      OutlinedButton(
        onPressed: _busy ? null : _loadMore,
        child: const Text('Load more'),
      ),
  ];
}
