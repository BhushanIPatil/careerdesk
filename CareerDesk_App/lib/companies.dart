import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'widgets.dart';
import 'data_transfer.dart';

Future<void> external(BuildContext context, String value) async {
  final url = Uri.tryParse(value.contains('://') ? value : 'https://$value');
  if (url == null || !['http', 'https'].contains(url.scheme)) return;
  try {
    await launchUrl(url, mode: LaunchMode.externalApplication);
  } catch (e) {
    if (context.mounted) message(context, e, error: true);
  }
}

class CompaniesPage extends StatefulWidget {
  final Api api;
  final String mode;
  const CompaniesPage({super.key, required this.api, this.mode = 'companies'});
  @override
  State<CompaniesPage> createState() => _CompaniesPageState();
}

class _CompaniesPageState extends State<CompaniesPage> {
  List<Record> rows = [];
  Record summary = {};
  String search = '', status = '', category = '', country = '', sort = 'name';
  bool due = false, hasContacts = false, loading = true;
  int page = 1, total = 0, serial = 0;
  Object? error;
  final selection = <String>{};
  bool get directory => widget.mode == 'companies';
  Record get query => {
    'search': search,
    'status': status,
    'category_id': category,
    'country': country,
    'sort': sort,
    'due': due,
    'hasContacts': hasContacts,
    'today': today(),
    if (!directory) 'scope': 'tracked',
  };
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final id = ++serial;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final s = await widget.api.summary();
      final result = await widget.api.directory(query, page);
      if (!mounted || id != serial) return;
      setState(() {
        summary = s;
        rows = records(result['rows']);
        total = (result['total'] as num?)?.toInt() ?? 0;
        loading = false;
      });
    } catch (e) {
      if (mounted && id == serial)
        setState(() {
          error = e;
          loading = false;
        });
    }
  }

  Future<void> open(Record company) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => CompanyPage(
          api: widget.api,
          company: company,
          initialTab: widget.mode == 'applications'
              ? 1
              : widget.mode == 'contacts' || widget.mode == 'references'
              ? 2
              : 0,
        ),
      ),
    );
    if (changed == true && mounted) load();
  }

  Future<void> exportSelection() async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('Excel workbook'),
              leading: const Icon(Icons.table_view),
              onTap: () => Navigator.pop(sheet, 'xlsx'),
            ),
            ListTile(
              title: const Text('PDF report'),
              leading: const Icon(Icons.picture_as_pdf),
              onTap: () => Navigator.pop(sheet, 'pdf'),
            ),
          ],
        ),
      ),
    );
    if (kind == null || !mounted) return;
    try {
      final data = await widget.api.allCompanies({
        ...query,
        if (selection.isNotEmpty) 'ids': selection.toList(),
      });
      await exportData(data, kind);
      if (mounted) message(context, 'Report ready.');
    } catch (e) {
      if (mounted) message(context, e, error: true);
    }
  }

  void change() {
    page = 1;
    selection.clear();
    load();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null) return Failure(error!, load);
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (directory)
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$total companies',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: muted,
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => open(blankCompany()),
                  icon: const Icon(Icons.add),
                  label: const Text('Add company'),
                ),
              ],
            ),
          if (directory)
            Row(
              children: [
                Checkbox(
                  value:
                      rows.isNotEmpty &&
                      rows.every((row) => selection.contains(str(row['id']))),
                  onChanged: (value) => setState(() {
                    if (value == true)
                      selection.addAll(rows.map((row) => str(row['id'])));
                    else
                      selection.removeAll(rows.map((row) => str(row['id'])));
                  }),
                ),
                Expanded(
                  child: Text(
                    selection.isEmpty
                        ? 'Select this page'
                        : '${selection.length} selected',
                  ),
                ),
                TextButton.icon(
                  onPressed: rows.isEmpty ? null : exportSelection,
                  icon: const Icon(Icons.download),
                  label: const Text('Export'),
                ),
              ],
            ),
          const SizedBox(height: 10),
          TextFormField(
            initialValue: search,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'Search names, companies or people',
              prefixIcon: Icon(Icons.search),
            ),
            onFieldSubmitted: (v) {
              search = v;
              change();
            },
          ),
          const SizedBox(height: 12),
          if (directory || widget.mode == 'applications')
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: const Text('All'),
                  selected: status.isEmpty && !due && !hasContacts,
                  onSelected: (_) {
                    status = '';
                    due = false;
                    hasContacts = false;
                    change();
                  },
                ),
                FilterChip(
                  label: const Text('Shortlisted'),
                  selected: status == 'Shortlisted',
                  onSelected: (v) {
                    status = v ? 'Shortlisted' : '';
                    change();
                  },
                ),
                FilterChip(
                  label: const Text('Follow-ups due'),
                  selected: due,
                  onSelected: (v) {
                    due = v;
                    change();
                  },
                ),
                if (directory)
                  FilterChip(
                    label: const Text('With contacts'),
                    selected: hasContacts,
                    onSelected: (v) {
                      hasContacts = v;
                      change();
                    },
                  ),
              ],
            ),
          if (directory) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: category.isEmpty ? null : category,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('All categories'),
                      ),
                      for (var i = 0; i < categories.length; i++)
                        DropdownMenuItem(
                          value: '${i + 1}',
                          child: Text(
                            categories[i],
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      category = v ?? '';
                      change();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: country.isEmpty ? null : country,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Country'),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('All countries'),
                      ),
                      for (final c in (summary['countries'] as List? ?? []))
                        DropdownMenuItem(
                          value: str(c),
                          child: Text(str(c), overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) {
                      country = v ?? '';
                      change();
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: status.isEmpty ? null : status,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('All statuses'),
                      ),
                      for (final s in statuses)
                        DropdownMenuItem(value: s, child: Text(s)),
                    ],
                    onChanged: (v) {
                      status = v ?? '';
                      change();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: sort,
                    decoration: const InputDecoration(labelText: 'Sort'),
                    items: const [
                      DropdownMenuItem(value: 'name', child: Text('Name A–Z')),
                      DropdownMenuItem(
                        value: 'updated',
                        child: Text('Recently updated'),
                      ),
                      DropdownMenuItem(
                        value: 'followup',
                        child: Text('Follow-up'),
                      ),
                    ],
                    onChanged: (v) {
                      sort = v ?? 'name';
                      change();
                    },
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          if (rows.isEmpty) const Empty('No records found.'),
          for (final c in rows)
            if (directory)
              Card(
                child: ListTile(
                  onTap: () => open(c),
                  onLongPress: () => setState(() {
                    final id = str(c['id']);
                    selection.contains(id)
                        ? selection.remove(id)
                        : selection.add(id);
                  }),
                  leading: selection.isNotEmpty
                      ? Checkbox(
                          value: selection.contains(str(c['id'])),
                          onChanged: (v) => setState(() {
                            final id = str(c['id']);
                            v == true
                                ? selection.add(id)
                                : selection.remove(id);
                          }),
                        )
                      : CircleAvatar(
                          backgroundColor: mint,
                          child: Text(
                            str(c['name']).isNotEmpty
                                ? str(c['name'])[0].toUpperCase()
                                : '?',
                            style: const TextStyle(color: green),
                          ),
                        ),
                  title: Text(
                    str(c['name']),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          c['category'],
                          c['city'],
                          c['country'],
                        ].map(str).where((s) => s.isNotEmpty).join(' · '),
                      ),
                      const SizedBox(height: 6),
                      StatusBadge(str(c['status'])),
                    ],
                  ),
                  trailing: const Icon(Icons.chevron_right),
                ),
              )
            else if (widget.mode == 'applications')
              for (final app in records(c['applications']))
                Card(
                  child: ListTile(
                    onTap: () => open(c),
                    title: Text(
                      str(app['role']).isEmpty
                          ? 'Application'
                          : str(app['role']),
                    ),
                    subtitle: Text(
                      '${c['name']} · ${app['appliedDate'] ?? ''}',
                    ),
                    trailing: StatusBadge(str(app['status'])),
                  ),
                )
            else
              for (final p in records(c['contacts']).where(
                (p) => widget.mode == 'references'
                    ? p['kind'] == 'reference'
                    : p['kind'] != 'reference',
              ))
                Card(
                  child: ListTile(
                    onTap: () => open(c),
                    leading: const CircleAvatar(
                      child: Icon(Icons.person_outline),
                    ),
                    title: Text(str(p['name'])),
                    subtitle: Text('${c['name']} · ${p['role'] ?? ''}'),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                ),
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

class CompanyPage extends StatefulWidget {
  final Api api;
  final Record company;
  final int initialTab;
  const CompanyPage({
    super.key,
    required this.api,
    required this.company,
    this.initialTab = 0,
  });
  @override
  State<CompanyPage> createState() => _CompanyPageState();
}

class _CompanyPageState extends State<CompanyPage> {
  late Record draft = copyRecord(widget.company);
  late int tab = widget.initialTab;
  bool busy = false, changed = false;
  bool get editable =>
      draft['ownerId'] == null || draft['ownerId'] == widget.api.userId;
  bool get existing => str(draft['companyVersion']).isNotEmpty;
  Future<void> save({bool restore = false}) async {
    if (str(draft['name']).trim().isEmpty) {
      message(context, 'Enter a company name.', error: true);
      return;
    }
    setState(() => busy = true);
    try {
      await widget.api.saveCompany({
        ...draft,
        if (restore) 'restoreCompany': 'true',
      });
      if (mounted) {
        message(context, 'Company saved.');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        message(context, e, error: true);
        setState(() => busy = false);
      }
    }
  }

  Future<void> editDetails() async {
    final saved = await openEditor(
      context,
      'Company details',
      draft,
      (r) => [
        const FieldSpec('name', 'Company name', required: true),
        FieldSpec(
          'category_id',
          'Category',
          choices: {
            for (var i = 0; i < categories.length; i++)
              '${i + 1}': categories[i],
          },
        ),
        const FieldSpec(
          'isVerified',
          'Verified',
          choices: {'true': 'Verified', 'false': 'Unverified'},
        ),
        for (final entry in companyFields.entries)
          if (entry.key != 'name')
            FieldSpec(
              entry.key,
              entry.value,
              type:
                  [
                    'description',
                    'address',
                    'careerEmails',
                    'technologies',
                  ].contains(entry.key)
                  ? 'area'
                  : 'text',
            ),
      ],
      (r) async {
        final idx = int.tryParse(str(r['category_id']));
        r['category'] = idx != null && idx >= 1 && idx <= categories.length
            ? categories[idx - 1]
            : '';
        draft = r;
      },
    );
    if (saved && mounted) setState(() => changed = true);
  }

  Future<void> editApp([Record? app]) async {
    final initial = app == null
        ? {
            'id': newId(),
            'role': 'Software Engineer',
            'status': 'Applied',
            'application_status_id': '3',
            'priority': 'Normal',
            'appliedDate': today(),
            'extra': <String, dynamic>{},
            'methods': <Record>[],
          }
        : copyRecord(app);
    final selected = await Navigator.push<Record>(
      context,
      MaterialPageRoute(
        builder: (_) => ApplicationEditor(application: initial),
      ),
    );
    if (selected != null && mounted) {
      setState(() {
        final list = records(draft['applications']);
        final index = list.indexWhere((a) => a['id'] == selected['id']);
        if (index < 0)
          list.add(selected);
        else
          list[index] = selected;
        draft['applications'] = list;
        changed = true;
      });
    }
  }

  Future<void> editPerson([Record? person]) async {
    final initial =
        person ??
        {
          'id': newId(),
          'kind': 'contact',
          'role': 'Phone',
          'name': '',
          'phone': '',
        };
    final saved = await openEditor(
      context,
      'Connection',
      initial,
      (r) => [
        const FieldSpec('name', 'Name', required: true),
        const FieldSpec(
          'kind',
          'Connection category',
          choices: {
            'contact': 'Contact',
            'reference': 'Reference',
            'linkedin': 'LinkedIn',
          },
          required: true,
        ),
        FieldSpec(
          'role',
          'Connection type',
          choices: options(['Phone', 'WhatsApp', 'LinkedIn']),
          required: true,
        ),
        const FieldSpec('phone', 'Phone number / URL', required: true),
        const FieldSpec('email', 'Email', type: 'email'),
        const FieldSpec('notes', 'Notes', type: 'area'),
      ],
      (r) async {
        if (r['kind'] != 'reference')
          r['kind'] = r['role'] == 'LinkedIn' ? 'linkedin' : 'contact';
        final list = records(draft['contacts']);
        final index = list.indexWhere((p) => p['id'] == r['id']);
        if (index < 0)
          list.add(r);
        else
          list[index] = r;
        draft['contacts'] = list;
      },
    );
    if (saved && mounted) setState(() => changed = true);
  }

  Future<void> archive() async {
    if (!await confirm(
      context,
      'Archive company?',
      'This preserves your existing private application history.',
    ))
      return;
    try {
      await widget.api.deleteCompany(draft);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) message(context, e, error: true);
    }
  }

  Future<void> deleteApp(Record app) async {
    if (!await confirm(
      context,
      'Delete application?',
      changed ? 'Remove this application? Other unsaved changes will be discarded.' : 'Remove this application from your account.',
    ))
      return;
    try {
      if (str(app['version']).isNotEmpty) {
        await widget.api.deleteApplication(app);
        final loaded = await widget.api.directory(
          {
            'ids': [draft['id']], 'scope': 'personal',
          },
          1,
          1,
        );
        final result = records(loaded['rows']);
        if (result.isNotEmpty) draft = result.first;
      } else
        draft['applications'] = records(
          draft['applications'],
        ).where((p) => p['id'] != app['id']).toList();
      if (mounted) setState(() => changed = true);
    } catch (e) {
      if (mounted) message(context, e, error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        str(draft['name']).isEmpty ? 'Add company' : str(draft['name']),
      ),
      actions: [
        if (existing && editable && str(draft['deletedAt']).isEmpty)
          IconButton(
            onPressed: busy ? null : archive,
            icon: const Icon(Icons.archive_outlined),
            tooltip: 'Archive company',
          ),
      ],
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Details')),
              ButtonSegment(value: 1, label: Text('Applications')),
              ButtonSegment(value: 2, label: Text('Contacts')),
            ],
            selected: {tab},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => tab = v.first),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              if (tab == 0) ...[
                if (str(draft['deletedAt']).isNotEmpty && editable)
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => save(restore: true),
                    icon: const Icon(Icons.restore),
                    label: const Text('Restore archived company'),
                  ),
                if (editable)
                  FilledButton.icon(
                    onPressed: editDetails,
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(
                      existing ? 'Edit company' : 'Enter company details',
                    ),
                  ),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Info('Category', draft['category']),
                      for (final e in companyFields.entries)
                        Info(e.value, draft[e.key]),
                      for (final key in ['website', 'linkedin'])
                        if (str(draft[key]).isNotEmpty)
                          TextButton.icon(
                            onPressed: () => external(context, str(draft[key])),
                            icon: const Icon(Icons.open_in_new),
                            label: Text('Open ${companyFields[key]}'),
                          ),
                    ],
                  ),
                ),
              ],
              if (tab == 1) ...[
                if (editable)
                  FilledButton.icon(
                    onPressed: () => editApp(),
                    icon: const Icon(Icons.add),
                    label: const Text('Add application'),
                  ),
                if (records(draft['applications']).isEmpty)
                  const Empty('No applications yet.'),
                for (final a in records(draft['applications']))
                  Card(
                    child: ListTile(
                      onTap: editable ? () => editApp(a) : null,
                      title: Text(str(a['role'])),
                      subtitle: Text(
                        '${a['status']} · ${a['appliedDate'] ?? ''}',
                      ),
                      trailing: editable
                          ? IconButton(
                              onPressed: () => deleteApp(a),
                              icon: const Icon(Icons.delete_outline),
                            )
                          : null,
                    ),
                  ),
              ],
              if (tab == 2) ...[
                if (editable)
                  FilledButton.icon(
                    onPressed: () => editPerson(),
                    icon: const Icon(Icons.person_add_alt),
                    label: const Text('Add contact / reference'),
                  ),
                if (records(draft['contacts']).isEmpty)
                  const Empty('No connections yet.'),
                for (final p in records(draft['contacts']))
                  Card(
                    child: ListTile(
                      onTap: editable ? () => editPerson(p) : null,
                      title: Text(str(p['name'])),
                      subtitle: Text(
                        '${p['kind']} · ${p['role']} · ${p['phone'] ?? p['linkedin'] ?? ''}',
                      ),
                      trailing: editable
                          ? IconButton(
                              onPressed: () async {
                                if (await confirm(
                                  context,
                                  'Remove connection?',
                                  'Save the company to confirm this change.',
                                ))
                                  setState(() {
                                    draft['contacts'] = records(
                                      draft['contacts'],
                                    ).where((r) => r['id'] != p['id']).toList();
                                    changed = true;
                                  });
                              },
                              icon: const Icon(Icons.delete_outline),
                            )
                          : null,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    ),
    bottomNavigationBar: editable
        ? SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: FilledButton.icon(
                onPressed: busy ? null : () => save(),
                icon: const Icon(Icons.check),
                label: Text(busy ? 'Saving…' : 'Save company'),
              ),
            ),
          )
        : null,
  );
}

class ApplicationEditor extends StatefulWidget {
  final Record application;
  const ApplicationEditor({super.key, required this.application});
  @override
  State<ApplicationEditor> createState() => _ApplicationEditorState();
}

class _ApplicationEditorState extends State<ApplicationEditor> {
  late Record app = copyRecord(widget.application);
  Future<void> fields() async {
    final initial = {
      ...app,
      'jobDescription': object(app['extra'])['jobDescription'] ?? '',
    };
    final result = await openEditor(
      context,
      'Application information',
      initial,
      (r) => [
        const FieldSpec('role', 'Role / job title'),
        FieldSpec(
          'status',
          'Application status',
          choices: options(statuses),
          required: true,
        ),
        FieldSpec(
          'priority',
          'Priority',
          choices: options(['Normal', 'High', 'Low']),
        ),
        const FieldSpec('appliedDate', 'Applied date', type: 'date'),
        const FieldSpec('followupDate', 'Follow-up date', type: 'date'),
        const FieldSpec('followup', 'Follow-up action'),
        const FieldSpec('jobDescription', 'Job description', type: 'area'),
        const FieldSpec('notes', 'Preparation notes', type: 'area'),
      ],
      (r) async {
        r['application_status_id'] =
            '${statuses.indexOf(str(r['status'])) + 1}';
        r['extra'] = {
          ...object(r['extra']),
          'jobDescription': str(r.remove('jobDescription')),
        };
        app = r;
      },
    );
    if (result && mounted) setState(() {});
  }

  Future<void> method([Record? row]) async {
    final input =
        row ??
        {
          'id': newId(),
          'type': 'email',
          'reference': '',
          'date': today(),
          'notes': '',
        };
    final saved = await openEditor(
      context,
      'Application method',
      input,
      (r) => [
        FieldSpec('type', 'Method', choices: methods, required: true),
        const FieldSpec('reference', 'Reference / address / link'),
        const FieldSpec('date', 'Date', type: 'date'),
        const FieldSpec('notes', 'Notes', type: 'area'),
      ],
      (r) async {
        final list = records(app['methods']);
        final index = list.indexWhere((m) => m['id'] == r['id']);
        if (index < 0)
          list.add(r);
        else
          list[index] = r;
        app['methods'] = list;
      },
    );
    if (saved && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Application')),
    body: ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Info('Role', app['role']),
              Info('Status', app['status']),
              Info('Applied date', app['appliedDate']),
              Info('Follow-up', app['followupDate']),
              Info('Notes', app['notes']),
              TextButton.icon(
                onPressed: fields,
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit application'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: () => method(),
          icon: const Icon(Icons.add),
          label: const Text('Add application method'),
        ),
        for (final m in records(app['methods']))
          Card(
            child: ListTile(
              onTap: () => method(m),
              title: Text(methods[m['type']] ?? str(m['type'])),
              subtitle: Text('${m['reference']} · ${m['date']}'),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(
                  () => app['methods'] = records(
                    app['methods'],
                  ).where((x) => x['id'] != m['id']).toList(),
                ),
              ),
            ),
          ),
      ],
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: FilledButton(
          onPressed: () => Navigator.pop(context, app),
          child: const Text('Apply changes'),
        ),
      ),
    ),
  );
}
