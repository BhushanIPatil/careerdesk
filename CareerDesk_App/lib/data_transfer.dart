import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import 'package:share_plus/share_plus.dart';
import 'package:cross_file/cross_file.dart';

import 'api.dart';
import 'widgets.dart';
import 'legacy_workbook.dart';

const personalFields = {
  'status': 'My application status',
  'appliedDate': 'My applied date',
  'followup': 'My follow-up',
  'linkedin': 'LinkedIn URL',
  'role': 'Target role',
  'priority': 'Priority',
  'notes': 'My notes',
  'followupDate': 'Follow-up date',
};
final exportFields = {
  ...companyFields,
  ...personalFields,
  'category': 'Category',
  'category_id': 'Category ID',
  'application_status_id': 'Application Status ID',
};
String normalize(String value) =>
    value.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
String guessField(String value) {
  final key = normalize(value);
  for (final entry in exportFields.entries) {
    if (normalize(entry.key) == key || normalize(entry.value) == key)
      return entry.key;
  }
  return const {
        'company': 'name',
        'companyname': 'name',
        'organization': 'name',
        'companyid': 'id',
        'applicationid': 'applicationId',
        'companytype': 'category',
        'careerurl': 'careers',
        'contactemail': 'email',
        'careermailid': 'careerEmails',
        'companymailid': 'email',
        'address': 'address',
        'province': 'state',
        'sector': 'industry',
        'applicationstatus': 'status',
        'linkedinprofile': 'linkedin',
        'applieddate': 'appliedDate',
        'followupdate': 'followupDate',
      }[key] ??
      '';
}

String normalizedStatus(String value) {
  final n = normalize(value);
  return statuses.firstWhere(
    (s) => normalize(s) == n,
    orElse: () =>
        const {
          'submitted': 'Applied',
          'interviewing': 'Interview',
          'offered': 'Offer',
        }[n] ??
        'Not applied',
  );
}

String identity(Record row) {
  final raw = str(row['website']);
  final uri = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
  return raw.isNotEmpty && uri != null && uri.host.isNotEmpty
      ? 'host:${uri.host.toLowerCase().replaceFirst('www.', '')}'
      : 'name:${normalize(str(row['name']))}';
}

Future<void> shareBytes(String filename, List<int> data, String mime) async {
  await Share.shareXFiles(
    [XFile.fromData(Uint8List.fromList(data), mimeType: mime, name: filename)],
    fileNameOverrides: [filename],
  );
}

Future<void> exportData(List<Record> data, String kind) async {
  final stamp = today();
  if (kind == 'json') {
    await shareBytes(
      'career-desk-backup.json',
      utf8.encode(
        jsonEncode({
          'format': 'career-desk',
          'version': 2,
          'exportedAt': DateTime.now().toUtc().toIso8601String(),
          'companies': data,
        }),
      ),
      'application/json',
    );
    return;
  }
  if (kind == 'pdf') {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape, maxPages: data.length + 20,
        build: (_) => [
          pw.Header(level: 0, text: 'CareerDesk | Company report'),
          pw.Text('${data.length} companies · $stamp'),
          pw.TableHelper.fromTextArray(
            headers: [
              'Company / role',
              'Location',
              'Application',
              'Follow-up',
              'Contacts and notes',
            ],
            data: data
                .map(
                  (r) => [
                    str(r['name']),
                    [r['city'], r['country']].map(str).join(', '),
                    records(
                      r['applications'],
                    ).map((a) => '${a['role']}: ${a['status']}').join('\n'),
                    str(r['followupDate']),
                    records(r['contacts'])
                        .map(
                          (p) =>
                              '${p['name']} ${p['phone'] ?? p['email'] ?? ''}',
                        )
                        .join('\n'),
                  ],
                )
                .toList(),
            cellStyle: const pw.TextStyle(fontSize: 8),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColor.fromInt(0xffdce9e0),
            ),
          ),
        ],
      ),
    );
    await shareBytes(
      'career-desk-report.pdf',
      await doc.save(),
      'application/pdf',
    );
    return;
  }
  final workbook = Excel.createExcel();
  void add(Sheet sheet, List<dynamic> values) =>
      sheet.appendRow(values.map((v) => TextCellValue(str(v))).toList());
  final companies = workbook['Companies'];
  final contacts = workbook['Contacts'];
  final applications = workbook['Applications'];
  final extraKeys = data
      .expand((r) => object(r['extra']).keys)
      .toSet()
      .toList();
  add(companies, [
    'Company ID',
    'Application ID',
    ...exportFields.values,
    ...extraKeys,
  ]);
  add(contacts, [
    'Company ID',
    'Company',
    'Contact ID',
    'Type',
    'Name',
    'Role',
    'Email',
    'Phone',
    'LinkedIn',
    'Notes',
  ]);
  add(applications, [
    'Company ID',
    'Company',
    'Application ID',
    'Role',
    'Status',
    'Application Status ID',
    'Priority',
    'Applied date',
    'Follow-up date',
    'Follow-up action',
    'Notes',
    'Methods',
  ]);
  for (final c in data) {
    add(companies, [
      c['id'],
      c['applicationId'],
      ...exportFields.keys.map((k) => c[k]),
      ...extraKeys.map((k) => object(c['extra'])[k]),
    ]);
    for (final p in records(c['contacts']))
      add(contacts, [
        c['id'],
        c['name'],
        p['id'],
        p['kind'],
        p['name'],
        p['role'],
        p['email'],
        p['phone'],
        p['linkedin'],
        p['notes'],
      ]);
    for (final a in records(c['applications']))
      add(applications, [
        c['id'],
        c['name'],
        a['id'],
        a['role'],
        a['status'],
        a['application_status_id'],
        a['priority'],
        a['appliedDate'],
        a['followupDate'],
        a['followup'],
        a['notes'],
        jsonEncode(a['methods'] ?? []),
      ]);
  }
  if (workbook.sheets.containsKey('Sheet1')) workbook.delete('Sheet1');
  await shareBytes(
    'career-desk-$stamp.xlsx',
    workbook.encode()!,
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  );
}

class WorkbookData {
  final Map<String, List<List<String>>> sheets;
  WorkbookData(this.sheets);
  factory WorkbookData.parse(Uint8List bytes, String extension) {
    if (bytes.length > 40 * 1024 * 1024)
      throw Exception('Please choose a file smaller than 40 MB.');
    if (extension == 'csv')
      return WorkbookData({
        'Companies': const CsvToListConverter()
            .convert(utf8.decode(bytes), shouldParseNumbers: false)
            .map((row) => row.map(str).toList())
            .toList(),
      });
    final book = Excel.decodeBytes(bytes);
    return WorkbookData({
      for (final e in book.sheets.entries)
        e.key: e.value.rows
            .map((row) => row.map((cell) => str(cell?.value)).toList())
            .toList(),
    });
  }
}

class ImportPreview extends StatefulWidget {
  final WorkbookData book;
  const ImportPreview({super.key, required this.book});
  @override
  State<ImportPreview> createState() => _ImportPreviewState();
}

class _ImportPreviewState extends State<ImportPreview> {
  late String selected = widget.book.sheets.keys.first;
  List<String> headers = [];
  List<String> mappings = [];
  List<List<String>> values = [];
  String? problem;
  @override
  void initState() {
    super.initState();
    select(selected);
  }

  void select(String sheet) {
    selected = sheet;
    final matrix = widget.book.sheets[sheet] ?? [];
    problem = null;
    headers = [];
    mappings = [];
    values = [];
    if (matrix.length > 100001) {
      problem = 'Import at most 100,000 rows.';
      return;
    }
    final index = matrix.indexWhere(
      (row) => row.any((v) => guessField(v) == 'name'),
    );
    if (index < 0) {
      problem = 'No company name column found.';
      return;
    }
    headers = matrix[index];
    mappings = headers.map(guessField).toList();
    values = matrix.skip(index + 1).toList();
  }

  List<Record> parse() {
    final companies = <Record>[];
    for (final row in values) {
      final company = blankCompany();
      final extra = <String, dynamic>{};
      for (var i = 0; i < headers.length; i++) {
        final value = i < row.length ? row[i].trim() : '';
        final key = mappings[i];
        if (key.isEmpty) {
          if (headers[i].isNotEmpty) extra[headers[i]] = value;
        } else if (value.isNotEmpty)
          company[key] = value;
      }
      if (str(company['name']).trim().isEmpty) continue;
      company['extra'] = extra;
      company['status'] = normalizedStatus(str(company['status']));
      company['application_status_id'] =
          '${statuses.indexOf(company['status']) + 1}';
      if (str(company['role']).isNotEmpty ||
          str(company['notes']).isNotEmpty ||
          company['status'] != 'Not applied' ||
          str(company['appliedDate']).isNotEmpty ||
          extra.isNotEmpty) {
        company['applications'] = [
          {
            'id': str(company['applicationId']).isEmpty
                ? newId()
                : company['applicationId'],
            for (final k in [
              'role',
              'status',
              'application_status_id',
              'priority',
              'appliedDate',
              'followupDate',
              'followup',
              'notes',
            ])
              k: str(company[k]),
            'extra': extra,
            'methods': [],
          },
        ];
      }
      companies.add(company);
    }
    Record? find(Record r) {
      for (final c in companies) {
        if (str(r['Company ID']).isNotEmpty && c['id'] == r['Company ID'] ||
            c['name'] == r['Company'])
          return c;
      }
      return null;
    }

    List<Record> sheetRows(String name) {
      final matches = widget.book.sheets.keys.where(
        (k) => k.toLowerCase() == name,
      );
      final key = matches.isEmpty ? null : matches.first;
      if (key == null) return [];
      final sheet = widget.book.sheets[key]!;
      if (sheet.isEmpty) return [];
      return sheet
          .skip(1)
          .map(
            (row) => {
              for (var i = 0; i < sheet.first.length; i++)
                sheet.first[i]: i < row.length ? row[i] : '',
            },
          )
          .toList();
    }

    for (final r in sheetRows('contacts')) {
      final c = find(r);
      if (c == null || str(r['Name']).isEmpty) continue;
      final p = {
        'id': str(r['Contact ID']).isEmpty ? newId() : r['Contact ID'],
        'kind': ['reference', 'linkedin'].contains(str(r['Type']).toLowerCase())
            ? str(r['Type']).toLowerCase()
            : 'contact',
        'name': str(r['Name']),
        'role': str(r['Role']),
        'email': str(r['Email']),
        'phone': str(r['Phone']),
        'linkedin': str(r['LinkedIn']),
        'notes': str(r['Notes']),
      };
      c['contacts'] = [...records(c['contacts']), p];
    }
    final byCompany = <String, List<Record>>{};
    for (final r in sheetRows('applications')) {
      final c = find(r);
      if (c == null) continue;
      final status = normalizedStatus(str(r['Status']));
      final a = {
        'id': str(r['Application ID']).isEmpty ? newId() : r['Application ID'],
        'role': str(r['Role']),
        'status': status,
        'application_status_id': '${statuses.indexOf(status) + 1}',
        'priority': ['Normal', 'High', 'Low'].contains(r['Priority'])
            ? r['Priority']
            : 'Normal',
        'appliedDate': str(r['Applied date']),
        'followupDate': str(r['Follow-up date']),
        'followup': str(r['Follow-up action']),
        'notes': str(r['Notes']),
        'extra': {},
        'methods': str(r['Methods']).isEmpty
            ? []
            : jsonDecode(str(r['Methods'])),
      };
      byCompany.putIfAbsent(str(c['id']), () => []).add(a);
    }
    for (final c in companies) {
      if (byCompany.containsKey(c['id']))
        c['applications'] = byCompany[c['id']];
    }
    return companies;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Review import')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DropdownButtonFormField<String>(
          initialValue: selected,
          decoration: const InputDecoration(labelText: 'Worksheet'),
          items: widget.book.sheets.keys
              .map((s) => DropdownMenuItem(value: s, child: Text(s)))
              .toList(),
          onChanged: (s) {
            if (s != null) setState(() => select(s));
          },
        ),
        const SizedBox(height: 12),
        if (problem != null)
          Text(problem!, style: const TextStyle(color: Colors.red)),
        Text('${values.length} rows · map source columns'),
        for (var i = 0; i < headers.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: DropdownButtonFormField<String>(
              key: ValueKey('$selected-$i'),
              initialValue: mappings[i],
              isExpanded: true,
              decoration: InputDecoration(labelText: headers[i]),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Keep as extra field'),
                ),
                for (final e in {
                  'id': 'Company ID',
                  'applicationId': 'Application ID',
                  ...exportFields,
                }.entries)
                  DropdownMenuItem(
                    value: e.key,
                    child: Text(e.value, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setState(() => mappings[i] = v ?? ''),
            ),
          ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Preview',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              for (final row in values.take(5))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(row.take(4).join(' · ')),
                ),
            ],
          ),
        ),
        FilledButton(
          onPressed: problem != null
              ? null
              : () {
                  try {
                    Navigator.pop(context, parse());
                  } catch (e) {
                    message(context, e, error: true);
                  }
                },
          child: const Text('Confirm import'),
        ),
      ],
    ),
  );
}

class DataPage extends StatefulWidget {
  final Api api;
  const DataPage({super.key, required this.api});
  @override
  State<DataPage> createState() => _DataPageState();
}

class _DataPageState extends State<DataPage> {
  bool busy = false, cancelled = false;
  int done = 0, total = 0;
  String label = '';
  Future<void> action(String text, Future<void> Function() fn) async {
    setState(() {
      busy = true;
      cancelled = false;
      label = text;
      done = 0;
      total = 0;
    });
    try {
      await fn();
      if (mounted) message(context, 'Operation completed.');
    } catch (e) {
      if (mounted) message(context, e, error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> importFile({bool starter = false}) async {
    Uint8List? bytes;
    String extension = 'xlsx';
    if (starter) {
      bytes = (await rootBundle.load(
        'assets/starter.xlsx',
      )).buffer.asUint8List();
    } else {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xls', 'csv'],
        withData: true,
      );
      if (picked == null) return;
      bytes = picked.files.single.bytes;
      extension = picked.files.single.extension ?? 'xlsx';
    }
    if (bytes == null || !mounted) return;
    try {
      final book = extension.toLowerCase() == 'xls'
          ? WorkbookData(await readLegacyWorkbook(bytes))
          : WorkbookData.parse(bytes, extension);
      if (!mounted) return;
      final incoming = await Navigator.push<List<Record>>(
        context,
        MaterialPageRoute(builder: (_) => ImportPreview(book: book)),
      );
      if (incoming == null || incoming.isEmpty) return;
      await action('Importing directory', () async {
        final existing = await widget.api.allCompanies({'scope': 'personal'});
        final index = {for (final c in existing) identity(c): c};
        final merged = <String, Record>{};
        for (final c in incoming) {
          final prior = index[identity(c)];
          if (prior == null) {
            index[identity(c)] = c;
            merged[str(c['id'])] = c;
            continue;
          }
          final next = copyRecord(prior);
          for (final e in c.entries) {
            if (next[e.key] == null || str(next[e.key]).isEmpty)
              next[e.key] = e.value;
          }
          final people = {
            for (final p in records(c['contacts'])) personIdentity(p): p,
            for (final p in records(prior['contacts'])) personIdentity(p): p,
          };
          final priorApps = records(prior['applications']);
          final apps = {for (final a in priorApps) str(a['id']): a};
          for (final a in records(c['applications'])) {
            final matches = priorApps
                .where(
                  (p) =>
                      normalize(str(p['role'])) == normalize(str(a['role'])) &&
                      p['appliedDate'] == a['appliedDate'],
                )
                .toList();
            final old =
                apps[str(a['id'])] ??
                (str(a['role']).isNotEmpty && matches.length == 1
                    ? matches.first
                    : null);
            if (old == null) {
              apps[str(a['id'])] = a;
              continue;
            }
            final combined = {
              ...a,
              ...old,
              'extra': {...object(a['extra']), ...object(old['extra'])},
            };
            for (final e in a.entries) {
              if (combined[e.key] == null || str(combined[e.key]).isEmpty)
                combined[e.key] = e.value;
            }
            apps[str(old['id'])] = combined;
          }
          next['contacts'] = people.values.toList();
          next['applications'] = apps.values.toList();
          next['extra'] = {...object(c['extra']), ...object(prior['extra'])};
          merged[str(prior['id'])] = next;
          index[identity(c)] = next;
        }
        await widget.api.bulkSave(
          merged.values.toList(),
          progress: progress,
          cancelled: () => cancelled,
        );
      });
    } catch (e) {
      if (mounted) message(context, e, error: true);
    }
  }

  void progress(int a, int b) {
    if (mounted)
      setState(() {
        done = a;
        total = b;
      });
  }

  String personIdentity(Record p) =>
      '${p['kind'] ?? 'contact'}|${normalize(str(p['email']).isEmpty ? str(p['name']) : str(p['email']))}|${normalize(str(p['role']))}';
  void validateBackupRecords(List<Record> incoming) {
    for (final company in incoming) {
      if (company['id'] is! String ||
          str(company['id']).length > 300 ||
          company['name'] is! String ||
          !statuses.contains(company['status']))
        throw Exception('Backup contains invalid company fields.');
      for (final contact in records(company['contacts'])) {
        if (str(contact['id']).isEmpty ||
            str(contact['name']).trim().isEmpty ||
            contact.values.any((v) => v is! String))
          throw Exception('Backup contains an invalid contact.');
      }
      if (company['applications'] != null) {
        if (company['applications'] is! List)
          throw Exception('Backup applications must be a list.');
        final ids = <String>{};
        for (final app in records(company['applications'])) {
          if (str(app['id']).isEmpty ||
              !ids.add(str(app['id'])) ||
              !statuses.contains(app['status']))
            throw Exception(
              'Backup contains invalid or duplicate applications.',
            );
          for (final m in records(app['methods'])) {
            if (!methods.containsKey(m['type']) ||
                str(m['id']).isEmpty ||
                m.values.any((v) => v is! String))
              throw Exception('Backup contains an invalid application method.');
          }
        }
      }
    }
  }

  Future<void> restore() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    if (picked == null) return;
    final bytes = picked.files.single.bytes;
    if (bytes == null) return;
    try {
      if (bytes.length > 100 * 1024 * 1024)
        throw Exception('Backup exceeds 100 MB.');
      final root = object(jsonDecode(utf8.decode(bytes)));
      if (root['format'] != 'career-desk' ||
          ![1, 2].contains(root['version']) ||
          root['companies'] is! List)
        throw Exception('Unsupported backup.');
      final incoming = records(root['companies']);
      if (incoming.length != (root['companies'] as List).length)
        throw Exception('Backup contains invalid records.');
      validateBackupRecords(incoming);
      final ids = <String>{};
      for (final r in incoming) {
        if (str(r['id']).isEmpty ||
            str(r['name']).trim().isEmpty ||
            !ids.add(str(r['id'])) ||
            r['contacts'] is! List)
          throw Exception('Backup has invalid or duplicate companies.');
        if (root['version'] == 1 && r['applications'] == null)
          r['applications'] = [
            {
              'id': str(r['applicationId']).isEmpty
                  ? newId()
                  : r['applicationId'],
              for (final k in [
                'role',
                'status',
                'application_status_id',
                'priority',
                'appliedDate',
                'followupDate',
                'followup',
                'notes',
                'extra',
                'methods',
              ])
                if (r[k] != null) k: r[k],
            },
          ];
      }
      if (!mounted ||
          !await confirm(
            context,
            'Restore backup?',
            'Merge ${incoming.length} companies. Current records are retained.',
          ))
        return;
      await action('Restoring backup', () async {
        final existing = await widget.api.allCompanies({'scope': 'personal'});
        final byId = {for (final c in existing) str(c['id']): c};
        final byIdentity = {for (final c in existing) identity(c): c};
        final next = incoming.map((r) {
          final old = byId[str(r['id'])] ?? byIdentity[identity(r)];
          if (old != null)
            return {...old, ...r, 'id': old['id'], 'ownerId': old['ownerId']};
          if (r['ownerId'] != null && r['ownerId'] != widget.api.userId)
            return {
              ...r,
              'id': newId(),
              'ownerId': widget.api.userId,
              'companyVersion': '',
              'contactsVersion': '',
              'applicationsVersion': '',
            };
          return r;
        }).toList();
        await widget.api.bulkSave(
          next,
          restore: true,
          progress: progress,
          cancelled: () => cancelled,
        );
      });
    } catch (e) {
      if (mounted) message(context, e, error: true);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(14),
    children: [
      if (busy)
        Panel(
          child: Column(
            children: [
              Text(label),
              const SizedBox(height: 10),
              LinearProgressIndicator(value: total > 0 ? done / total : null),
              Text('$done / $total confirmed'),
              TextButton(
                onPressed: () => setState(() => cancelled = true),
                child: const Text('Cancel import'),
              ),
            ],
          ),
        ),
      for (final item in <(IconData, String, String, VoidCallback)>[
        (
          Icons.upload_file,
          'Import spreadsheet',
          'Choose XLSX, XLS or CSV, match columns and review the preview.',
          () => importFile(),
        ),
        (
          Icons.folder_open,
          'Starter company directory',
          'Import the existing bundled workbook.',
          () => importFile(starter: true),
        ),
        (
          Icons.backup_outlined,
          'Download full backup',
          'Save all private records as JSON.',
          () => action(
            'Preparing backup',
            () async => exportData(
              await widget.api.allCompanies({'scope': 'personal'}),
              'json',
            ),
          ),
        ),
        (
          Icons.restore,
          'Restore backup',
          'Merge a version 1 or 2 CareerDesk JSON backup.',
          restore,
        ),
        (
          Icons.table_view,
          'Export Excel',
          'Companies, contacts and applications.',
          () => action(
            'Generating Excel',
            () async => exportData(await widget.api.allCompanies(), 'xlsx'),
          ),
        ),
        (
          Icons.picture_as_pdf,
          'Export PDF',
          'Company and application report.',
          () => action(
            'Generating PDF',
            () async => exportData(await widget.api.allCompanies(), 'pdf'),
          ),
        ),
      ])
        Card(
          child: ListTile(
            leading: Icon(item.$1, color: green, size: 30),
            title: Text(
              item.$2,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(item.$3),
            trailing: const Icon(Icons.chevron_right),
            onTap: busy ? null : item.$4,
          ),
        ),
    ],
  );
}
