import 'package:flutter/material.dart';

import 'api.dart';
import 'widgets.dart';

const moduleTitles = {
  'projects': 'Projects',
  'clients': 'Clients',
  'leads': 'Leads',
  'milestones': 'Milestones',
  'tickets': 'Tickets',
  'requirements': 'Requirements',
  'invoices': 'Invoices',
  'earnings': 'Earnings',
  'roles': 'Roles & permissions',
  'preferences': 'Preferences',
  'users': 'Users',
};

class WorkspacePage extends StatefulWidget {
  final Api api;
  final String module;
  final VoidCallback onPermissionsChanged;
  const WorkspacePage({
    super.key,
    required this.api,
    required this.module,
    required this.onPermissionsChanged,
  });
  @override
  State<WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends State<WorkspacePage> {
  Record ctx = {};
  List<Record> rows = [];
  int page = 1, total = 0, generation = 0;
  String search = '';
  bool loading = true;
  Object? error;
  String get kind => widget.module;
  Api get api => widget.api;
  Access get access => Access(ctx);
  Record get prefs => object(ctx['preferences']);
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final request = ++generation;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final context = await api.context();
      Record result = {};
      if (!['roles', 'preferences'].contains(kind) &&
          Access(context).module(kind)) {
        result = await api.workList(kind, page, search);
      }
      if (!mounted || request != generation) return;
      setState(() {
        ctx = context;
        rows = kind == 'roles'
            ? records(context['roles'])
            : records(result['rows']);
        total = (result['total'] as num?)?.toInt() ?? rows.length;
        loading = false;
      });
    } catch (e) {
      if (mounted && request == generation)
        setState(() {
          error = e;
          loading = false;
        });
    }
  }

  Map<String, String> get people => choices(ctx['people']);
  Map<String, String> get clients => choices(ctx['clients']);
  Map<String, String> get projects => choices(ctx['projects'], label: 'title');
  Map<String, String> get employees => choices(
    records(ctx['people']).where((p) => p['employee'] == true).toList(),
  );
  Map<String, String> get roles => {
    for (final r in records(ctx['roles']))
      str(r['id']): '${r['name']} (${r['kind']})',
  };
  Map<String, String> get permissionChoices => {
    for (final p in (ctx['permissionCatalog'] as List? ?? []))
      if (access.admin || access.has(str(p)))
        str(p): str(p).replaceAll('.', ' · '),
  };
  Record defaults(String type) => switch (type) {
    'projects' => {
      'title': '',
      'client_id': '',
      'origin': access.employee ? 'employee' : 'client',
      'amount': 0,
      'status': 'New',
      'progress': 0,
      'lead_manager_id': access.employee ? api.userId : '',
      'developer_ids': [],
      'policy': prefs['project_policy'] ?? '',
    },
    'clients' => {
      'name': '',
      'email': '',
      'phone': '',
      'notes': '',
      'user_id': '',
      'added_by': api.userId,
    },
    'leads' => {
      'title': '',
      'client_id': '',
      'amount': 0,
      'status': 'New',
      'added_by': api.userId,
    },
    'milestones' => {'project_id': '', 'title': '', 'completed': false},
    'tickets' || 'requirements' => {
      'project_id': '',
      'title': '',
      'description': '',
      'status': 'Open',
      'response': '',
    },
    'invoices' => {
      'project_id': '',
      'amount': 0,
      'paid_amount': 0,
      'issued_on': today(),
      'due_on': '',
      'notes': '',
    },
    'roles' => {'name': '', 'kind': 'designation', 'permissions': []},
    'register' => {'role_ids': []},
    _ => {},
  };
  List<FieldSpec> fields(String type, Record row) {
    final existing = str(row['id']).isNotEmpty;
    final canAssign = access.has('projects.assign');
    final commissionLocked = row['commission_paid'] == true;
    return switch (type) {
      'clients' => [
        const FieldSpec('name', 'Client name', required: true),
        const FieldSpec('email', 'Email', type: 'email'),
        const FieldSpec('phone', 'Phone', type: 'phone'),
        if (access.has('users.manage'))
          FieldSpec(
            'user_id',
            'Client account',
            choices: choices(
              records(ctx['people']).where((p) => p['client'] == true).toList(),
            ),
          ),
        if (access.admin)
          FieldSpec('added_by', 'Added by', choices: people, required: true),
        const FieldSpec('notes', 'Notes', type: 'area'),
      ],
      'leads' => [
        const FieldSpec('title', 'Lead title', required: true),
        FieldSpec('client_id', 'Client', choices: clients, required: true),
        const FieldSpec(
          'amount',
          'Estimated amount',
          type: 'number',
          min: 0,
          required: true,
        ),
        FieldSpec(
          'status',
          'Status',
          choices: options(['New', 'Contacted', 'Qualified', 'Won', 'Lost']),
          required: true,
        ),
        if (access.admin)
          FieldSpec('added_by', 'Added by', choices: people, required: true),
        const FieldSpec('description', 'Details', type: 'area'),
      ],
      'projects' => [
        const FieldSpec('title', 'Project name', required: true),
        FieldSpec('client_id', 'Client', choices: clients, required: true),
        if (!existing && access.employee && access.client)
          FieldSpec(
            'origin',
            'Introduced as',
            choices: options(['employee', 'client']),
            required: true,
          ),
        const FieldSpec(
          'amount',
          'Project amount',
          type: 'number',
          min: 0,
          required: true,
        ),
        FieldSpec(
          'status',
          'Status',
          choices: options(projectStatuses),
          required: true,
        ),
        if (access.has('earnings.manage')) ...[
          FieldSpec(
            'commission_mode',
            'Commission type',
            choices: {
              if (!existing) 'default': 'Use preference default',
              'percentage': 'Percentage',
              'fixed': 'Fixed amount',
            },
            disabled: commissionLocked,
          ),
          if (['percentage', 'fixed'].contains(row['commission_mode']))
            FieldSpec(
              'commission_value',
              row['commission_mode'] == 'fixed'
                  ? 'Fixed commission'
                  : 'Commission (%)',
              type: 'number',
              min: 0,
              max: row['commission_mode'] == 'percentage' ? 100 : null,
              disabled: commissionLocked,
            ),
        ],
        if (canAssign) ...[
          FieldSpec('lead_manager_id', 'Lead manager', choices: employees),
          FieldSpec(
            'developer_ids',
            'Developers',
            type: 'multi',
            choices: employees,
          ),
        ],
        if (existing &&
            row['progress_mode'] == 'percentage' &&
            row['can_progress'] == true)
          const FieldSpec(
            'progress',
            'Progress (%)',
            type: 'number',
            min: 0,
            max: 100,
          ),
        const FieldSpec('description', 'Project description', type: 'area'),
        const FieldSpec('policy', 'Project policy', type: 'area'),
      ],
      'progress' => [
        const FieldSpec(
          'progress',
          'Progress (%)',
          type: 'number',
          min: 0,
          max: 100,
          required: true,
        ),
        FieldSpec(
          'status',
          'Status',
          choices: options(projectStatuses),
          required: true,
        ),
      ],
      'milestones' => [
        FieldSpec(
          'project_id',
          'Project',
          choices: choices(
            records(
              ctx['projects'],
            ).where((p) => p['can_progress'] == true).toList(),
            label: 'title',
          ),
          required: true,
          disabled: existing,
        ),
        const FieldSpec('title', 'Milestone', required: true),
        const FieldSpec('completed', 'Completed', type: 'bool'),
      ],
      'tickets' || 'requirements' => [
        FieldSpec(
          'project_id',
          'Project',
          choices: projects,
          required: true,
          disabled: existing,
        ),
        const FieldSpec('title', 'Title', required: true),
        const FieldSpec('description', 'Description', type: 'area'),
        if (existing) ...[
          FieldSpec(
            'status',
            'Status',
            choices: options(['Open', 'In progress', 'Resolved', 'Closed']),
            required: true,
          ),
          const FieldSpec('response', 'Response', type: 'area'),
        ],
      ],
      'invoices' => [
        FieldSpec(
          'project_id',
          'Project',
          choices: projects,
          required: true,
          disabled: existing,
        ),
        const FieldSpec(
          'amount',
          'Amount',
          type: 'number',
          min: .01,
          required: true,
        ),
        FieldSpec(
          'paid_amount',
          'Amount received',
          type: 'number',
          min: 0,
          max: num.tryParse(str(row['amount']))?.toDouble(),
        ),
        const FieldSpec(
          'issued_on',
          'Issue date',
          type: 'date',
          required: true,
        ),
        const FieldSpec('due_on', 'Due date', type: 'date'),
        const FieldSpec('notes', 'Invoice notes', type: 'area'),
      ],
      'earnings' => [
        FieldSpec(
          'eligible',
          'Eligible for payment',
          type: 'bool',
          disabled:
              row['commission_trigger'] != 'manual' || row['paid'] == true,
        ),
        FieldSpec(
          'paid',
          'Mark paid',
          type: 'bool',
          disabled: row['eligible'] != true,
        ),
        if (row['paid'] == true) ...[
          const FieldSpec(
            'paid_on',
            'Payment date',
            type: 'date',
            required: true,
          ),
          const FieldSpec(
            'payment_reference',
            'Payment reference',
            required: true,
          ),
        ],
      ],
      'roles' => [
        FieldSpec(
          'name',
          'Role name',
          required: true,
          disabled: row['system_role'] == true,
        ),
        FieldSpec(
          'kind',
          'Role type',
          choices: options([
            'employee',
            'client',
            'designation',
            if (access.admin) 'admin',
          ]),
          required: true,
          disabled: row['system_role'] == true,
        ),
        FieldSpec(
          'permissions',
          'Permissions',
          type: 'multi',
          choices: permissionChoices,
          disabled: row['kind'] == 'admin',
        ),
      ],
      'memberships' => [
        FieldSpec('role_ids', 'Assigned roles', type: 'multi', choices: roles),
      ],
      'user_profile' => [
        const FieldSpec('display_name', 'Full name', required: true),
        const FieldSpec('phone', 'Contact phone', type: 'phone'),
      ],
      'register' => [
        const FieldSpec('name', 'Full name', required: true),
        const FieldSpec('email', 'Email', type: 'email'),
        const FieldSpec(
          'phone',
          'Mobile number (+country code)',
          type: 'phone',
        ),
        const FieldSpec(
          'password',
          'Password (12–128 characters)',
          type: 'password',
          required: true,
        ),
        FieldSpec('role_ids', 'Assign roles', type: 'multi', choices: roles),
      ],
      'credentials' => [
        const FieldSpec(
          'password',
          'New password (12–128 characters)',
          type: 'password',
          required: true,
        ),
      ],
      'preferences' => [
        for (final origin in ['employee', 'client']) ...[
          FieldSpec(
            '${origin}_rate',
            '$origin commission (%)',
            type: 'number',
            min: 0,
            max: 100,
            required: true,
          ),
          FieldSpec(
            '${origin}_fixed_amount',
            '$origin fixed amount',
            type: 'number',
            min: 0,
            required: true,
          ),
          FieldSpec(
            '${origin}_commission_mode',
            '$origin default commission type',
            choices: options(['percentage', 'fixed']),
            required: true,
          ),
        ],
        FieldSpec(
          'commission_trigger',
          'Commission payable when',
          choices: const {
            'manual': 'Admin approves',
            'project_completed': 'Project completed',
            'invoice_paid': 'Full amount received',
          },
          required: true,
        ),
        FieldSpec(
          'progress_mode',
          'Progress tracking',
          choices: const {
            'percentage': 'Manual percentage',
            'milestones': 'Completed milestones',
          },
          required: true,
        ),
        const FieldSpec(
          'project_policy',
          'Default project terms',
          type: 'area',
        ),
        const FieldSpec('currency', 'Currency code', required: true),
        const FieldSpec('invoice_prefix', 'Invoice prefix', required: true),
        const FieldSpec(
          'invoice_due_days',
          'Payment term (days)',
          type: 'number',
          min: 0,
          max: 365,
          required: true,
        ),
        const FieldSpec(
          'partial_payments',
          'Allow partial payments',
          type: 'bool',
        ),
      ],
      _ => [],
    };
  }

  Future<void> edit(String type, [Record? row]) async {
    final saved = await openEditor(
      context,
      type == 'register'
          ? 'Register user'
          : type == 'credentials'
          ? 'Set password'
          : type == 'memberships'
          ? 'Assign roles'
          : moduleTitles[type] ?? 'Manage record',
      row ?? defaults(type),
      (r) => fields(type, r),
      (r) async {
        if (type == 'register') {
          if ((r['role_ids'] as List? ?? []).isEmpty)
            throw Exception('Assign at least one role.');
          await api.credentials({...r, 'action': 'create'});
        } else if (type == 'credentials') {
          await api.credentials({...r, 'action': 'reset_password'});
        } else {
          if (type == 'memberships' && (r['role_ids'] as List? ?? []).isEmpty)
            throw Exception('Assign at least one role.');
          if (r['commission_mode'] == 'default') {
            r.remove('commission_mode');
            r.remove('commission_value');
          }
          await api.workSave(type, r);
        }
      },
    );
    if (saved && mounted) {
      message(context, 'Saved successfully.');
      await load();
      if (['roles', 'memberships', 'register'].contains(type))
        widget.onPermissionsChanged();
    }
  }

  Future<void> remove(Record row) async {
    if (!await confirm(
      context,
      'Delete record?',
      'This permanently removes this record where permitted.',
    ))
      return;
    try {
      await api.workDelete(kind, row);
      if (mounted) {
        message(context, 'Deleted.');
        await load();
        if (kind == 'roles') widget.onPermissionsChanged();
      }
    } catch (e) {
      if (mounted) message(context, e, error: true);
    }
  }

  String title(Record r) => str(
    r['title'] ??
        r['name'] ??
        r['display_name'] ??
        r['number'] ??
        r['project_title'] ??
        'Record',
  );
  List<Widget> details(Record r) {
    final keys = switch (kind) {
      'projects' => [
        'description',
        'client_id',
        'lead_manager_id',
        'developer_ids',
        'amount',
        'currency',
        'progress',
        'progress_mode',
        'status',
        'policy',
        'introduced_by',
        'origin',
        'commission_mode',
        'commission_value',
      ],
      'clients' => ['email', 'phone', 'notes', 'user_id'],
      'leads' => ['description', 'client_id', 'amount', 'status'],
      'milestones' => ['project_id', 'completed'],
      'tickets' ||
      'requirements' => ['project_id', 'description', 'status', 'response'],
      'invoices' => [
        'project_id',
        'amount',
        'paid_amount',
        'issued_on',
        'due_on',
        'notes',
      ],
      'earnings' => [
        'project_id',
        'beneficiary_id',
        'amount',
        'commission_mode',
        'rate',
        'fixed_amount',
        'eligible',
        'paid',
        'paid_on',
        'payment_reference',
      ],
      'roles' => ['kind', 'permissions'],
      'users' => ['email', 'login_phone', 'phone', 'role_ids'],
      _ => <String>[],
    };
    return [
      for (final key in keys)
        Info(key.replaceAll('_', ' '), switch (key) {
          'client_id' => clients[str(r[key])] ?? r[key],
          'project_id' => projects[str(r[key])] ?? r['project_title'] ?? r[key],
          'lead_manager_id' ||
          'beneficiary_id' ||
          'introduced_by' ||
          'user_id' => people[str(r[key])] ?? r[key],
          'developer_ids' =>
            (r[key] as List? ?? [])
                .map((id) => people[str(id)] ?? str(id))
                .join(', '),
          'role_ids' =>
            (r[key] as List? ?? [])
                .map((id) => roles[str(id)] ?? str(id))
                .join(', '),
          _ => r[key],
        }),
      if (r['added_by_name'] != null)
        Info(
          'Added by / at',
          '${r['added_by_name']} · ${r['added_at'] ?? r['created_at'] ?? ''}',
        ),
      if (r['updated_by_name'] != null)
        Info(
          'Updated by / at',
          '${r['updated_by_name']} · ${r['updated_at'] ?? ''}',
        ),
    ];
  }

  bool get canCreate => kind == 'roles'
      ? access.has('roles.manage')
      : kind == 'users'
      ? access.has('users.manage') && access.has('roles.manage')
      : kind == 'milestones'
      ? records(ctx['projects']).any((p) => p['can_progress'] == true)
      : access.has('$kind.create');
  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null) return Failure(error!, load);
    if (!access.module(kind))
      return const Empty('You do not have permission to view this section.');
    if (kind == 'preferences')
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Workspace preferences',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                for (final entry in prefs.entries)
                  if (!['id', 'version', 'updated_at'].contains(entry.key))
                    Info(entry.key.replaceAll('_', ' '), entry.value),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => edit('preferences', prefs),
                  icon: const Icon(Icons.settings),
                  label: const Text('Edit preferences'),
                ),
              ],
            ),
          ),
        ],
      );
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$total ${moduleTitles[kind]?.toLowerCase() ?? 'records'}',
                  style: const TextStyle(color: muted),
                ),
              ),
              IconButton(onPressed: load, icon: const Icon(Icons.refresh)),
              if (canCreate && kind != 'earnings')
                FilledButton.icon(
                  onPressed: () => edit(kind == 'users' ? 'register' : kind),
                  icon: const Icon(Icons.add),
                  label: Text(kind == 'users' ? 'Register' : 'Add'),
                ),
            ],
          ),
          if (kind != 'roles')
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: TextFormField(
                initialValue: search,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Search ${moduleTitles[kind]?.toLowerCase()}',
                  suffixIcon: search.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            search = '';
                            page = 1;
                            load();
                          },
                          icon: const Icon(Icons.clear),
                        ),
                ),
                onFieldSubmitted: (v) {
                  search = v;
                  page = 1;
                  load();
                },
              ),
            ),
          if (rows.isEmpty) const Empty('No records found.'),
          for (final row in rows)
            Card(
              child: ExpansionTile(
                title: Text(
                  title(row),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  str(
                    row['status'] ??
                        row['kind'] ??
                        row['email'] ??
                        row['project_title'],
                  ),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: details(row),
                  ),
                  const Divider(),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (row['can_edit'] == true ||
                          kind == 'roles' && access.has('roles.manage'))
                        TextButton.icon(
                          onPressed: () => edit(kind, row),
                          icon: const Icon(Icons.edit_outlined),
                          label: Text(
                            kind == 'earnings' ? 'Manage payment' : 'Edit',
                          ),
                        ),
                      if (kind == 'projects' &&
                          row['can_progress'] == true &&
                          row['progress_mode'] == 'percentage')
                        TextButton(
                          onPressed: () => edit('progress', row),
                          child: const Text('Update progress'),
                        ),
                      if (kind == 'leads' &&
                          access.has('projects.create') &&
                          (access.employee || access.client))
                        TextButton(
                          onPressed: () => edit('projects', {
                            ...defaults('projects'),
                            'title': row['title'],
                            'client_id': row['client_id'],
                            'lead_id': row['id'],
                            'description': row['description'],
                            'amount': row['amount'],
                          }),
                          child: const Text('Create project'),
                        ),
                      if (kind == 'users') ...[
                        if (access.has('users.manage'))
                          TextButton(
                            onPressed: () => edit('user_profile', row),
                            child: const Text('Edit user'),
                          ),
                        if (access.has('users.manage') &&
                            row['can_credentials'] == true)
                          TextButton(
                            onPressed: () =>
                                edit('credentials', {'user_id': row['id']}),
                            child: const Text('Set password'),
                          ),
                        if (access.has('roles.manage'))
                          TextButton(
                            onPressed: () => edit('memberships', row),
                            child: const Text('Assign roles'),
                          ),
                      ],
                      if (row['can_delete'] == true ||
                          kind == 'roles' && row['system_role'] != true)
                        TextButton(
                          onPressed: () => remove(row),
                          child: Text(
                            'Delete',
                            style: TextStyle(color: Colors.red.shade800),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          if (kind != 'roles')
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  onPressed: page > 1
                      ? () {
                          page--;
                          load();
                        }
                      : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Text('Page $page of ${total == 0 ? 1 : (total / 50).ceil()}'),
                IconButton(
                  onPressed: page * 50 < total
                      ? () {
                          page++;
                          load();
                        }
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
