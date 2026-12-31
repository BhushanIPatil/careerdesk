import 'package:flutter/material.dart';

import 'api.dart';
import 'widgets.dart';

class DashboardPage extends StatefulWidget {
  final Api api;
  final String role;
  final bool companies;
  final void Function(String) onNavigate;
  const DashboardPage({
    super.key,
    required this.api,
    required this.role,
    required this.onNavigate,
    this.companies = false,
  });
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  Record data = {};
  bool loading = true;
  Object? error;
  int page = 1, request = 0;
  String search = '', status = '';
  int get size => widget.companies ? 25 : 20;
  @override
  void initState() {
    super.initState();
    status = widget.role == 'admin' ? 'all' : 'active';
    load();
  }

  Future<void> load() async {
    final id = ++request;
    setState(() => loading = true);
    try {
      final result = object(
        await widget.api.rpc(
          widget.companies ? 'admin_companies_dashboard' : 'work_dashboard',
          {
            'p_page': page,
            'p_search': search,
            if (!widget.companies) ...{
              'p_role': widget.role,
              'p_status': status,
            },
          },
        ),
      );
      if (mounted && id == request)
        setState(() {
          data = result;
          loading = false;
          error = null;
        });
    } catch (e) {
      if (mounted && id == request)
        setState(() {
          error = e;
          loading = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null) return Failure(error!, load);
    final summary = object(data['summary']);
    final metrics = widget.companies
        ? {
            'companies': 'Active companies',
            'contributors': 'Contributing users',
            'applications': 'Applications',
            'interviews': 'Interviews',
            'offers': 'Offers',
            'archived': 'Archived companies',
          }
        : {
            'projects': 'All projects',
            'activeProjects': 'Active projects',
            'completedProjects': 'Completed projects',
            'clients': 'Clients',
            'leads': 'Leads',
            'averageProgress': 'Average progress',
            'activeTickets': 'Active tickets',
            'activeRequirements': 'Active requirements',
          };
    final total = (data['total'] as num?)?.toInt() ?? 0;
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.65,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            children: [
              for (final e in metrics.entries)
                if (summary.containsKey(e.key))
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            e.value,
                            style: const TextStyle(color: muted, fontSize: 12),
                          ),
                          Text(
                            '${summary[e.key]}${e.key == 'averageProgress' ? '%' : ''}',
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w600,
                              color: ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
          if (widget.companies)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Application statuses',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 7,
                    children: [
                      for (final e in object(summary['statusCounts']).entries)
                        StatusBadge('${e.key}: ${e.value}'),
                    ],
                  ),
                ],
              ),
            )
          else ...[
            for (final section in [
              if (widget.role == 'admin' || widget.role == 'client') ...[
                'amounts',
                'invoiceTotals',
              ],
              if (widget.role == 'admin') 'earnings',
            ])
              if (records(summary[section]).isNotEmpty)
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        section == 'amounts'
                            ? 'Project amounts'
                            : section == 'invoiceTotals'
                            ? 'Invoices'
                            : 'Introduction commissions',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      for (final r in records(summary[section]))
                        Info(
                          str(r['currency']),
                          r.entries
                              .where((e) => e.key != 'currency')
                              .map((e) => '${e.key}: ${e.value}')
                              .join(' · '),
                        ),
                    ],
                  ),
                ),
            if (records(data['requests']).isNotEmpty)
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Active requests',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    for (final r in records(data['requests']))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(str(r['title'])),
                        subtitle: Text(
                          '${r['project_title']} · ${r['status']}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => widget.onNavigate(
                          r['kind'] == 'ticket' ? 'tickets' : 'requirements',
                        ),
                      ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.companies ? 'Company contributions' : 'Projects',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (!widget.companies)
                TextButton(
                  onPressed: () => widget.onNavigate('projects'),
                  child: const Text('View projects'),
                ),
            ],
          ),
          TextFormField(
            initialValue: search,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search dashboard',
            ),
            onFieldSubmitted: (v) {
              search = v;
              page = 1;
              load();
            },
          ),
          if (!widget.companies)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: DropdownButtonFormField<String>(
                initialValue: status,
                decoration: const InputDecoration(labelText: 'Project status'),
                items: ['active', 'all', ...projectStatuses]
                    .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                    .toList(),
                onChanged: (v) {
                  status = v ?? 'active';
                  page = 1;
                  load();
                },
              ),
            ),
          if (records(data['rows']).isEmpty)
            const Empty('No matching records.'),
          for (final row in records(data['rows']))
            Card(
              child: ExpansionTile(
                title: Text(
                  str(row['name'] ?? row['title']),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(str(row['ownerName'] ?? row['client'])),
                childrenPadding: const EdgeInsets.all(14),
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final key
                          in (widget.companies
                              ? [
                                  'ownerName',
                                  'ownerEmail',
                                  'address',
                                  'website',
                                  'linkedin',
                                ]
                              : [
                                  'leadManager',
                                  'developers',
                                  if (widget.role == 'admin' ||
                                      widget.role == 'client') ...[
                                    'amount',
                                    'currency',
                                  ],
                                  'status',
                                  'progress',
                                  'activeTickets',
                                  'activeRequirements',
                                ]))
                        Info(key, row[key]),
                      if (widget.companies) ...[
                        for (final app in records(row['applications']))
                          Panel(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${app['role']} · ${app['status']}'),
                                Info('Applied date', app['appliedDate']),
                                Info(
                                  'Job description',
                                  object(app['extra'])['jobDescription'],
                                ),
                                Info('Notes', app['notes']),
                              ],
                            ),
                          ),
                        for (final p in [
                          ...records(row['contacts']),
                          ...records(row['references']),
                        ])
                          Info(
                            str(p['name']),
                            '${p['role']} · ${p['phone'] ?? p['email'] ?? ''}',
                          ),
                      ],
                    ],
                  ),
                ],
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
              Text('Page $page of ${total == 0 ? 1 : (total / size).ceil()}'),
              IconButton(
                onPressed: page * size < total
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
