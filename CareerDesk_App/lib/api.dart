import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

typedef Record = Map<String, dynamic>;
Record object(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
List<Record> records(dynamic value) =>
    value is List ? value.whereType<Map>().map(object).toList() : [];
String str(dynamic value) => value?.toString() ?? '';
String newId() => const Uuid().v4();
String today() => DateTime.now().toIso8601String().substring(0, 10);
Record copyRecord(Record value) => object(jsonDecode(jsonEncode(value)));
const statuses = [
  'Not applied',
  'Shortlisted',
  'Applied',
  'In progress',
  'Interview',
  'Offer',
  'Rejected',
  'Withdrawn',
];
const categories = ['Information Technology', 'Pharmacy', 'Mechanical'];
const projectStatuses = [
  'New',
  'In progress',
  'On hold',
  'Completed',
  'Cancelled',
];
const methods = {
  'email': 'Email',
  'linkedin': 'LinkedIn message',
  'linkedin_apply': 'LinkedIn',
  'whatsapp': 'WhatsApp message',
  'call': 'Phone call',
  'career_site': 'Career website',
  'other': 'Other',
};

class SecureSessionStorage extends LocalStorage {
  const SecureSessionStorage();
  static const storage = FlutterSecureStorage();
  static const key = 'careerdesk_supabase_session';
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() => storage.containsKey(key: key);
  @override
  Future<String?> accessToken() => storage.read(key: key);
  @override
  Future<void> removePersistedSession() => storage.delete(key: key);
  @override
  Future<void> persistSession(String persistSessionString) =>
      storage.write(key: key, value: persistSessionString);
}

class Access {
  final Record data;
  Access(this.data);
  bool get admin => data['isAdmin'] == true;
  bool get employee => data['isEmployee'] == true;
  bool get client => data['isClient'] == true;
  bool has(String permission) =>
      admin || (data['permissions'] as List? ?? []).contains(permission);
  bool view(String module) =>
      has('$module.view.own') || has('$module.view.all');
  bool module(String key) => switch (key) {
    'roles' => has('roles.manage'),
    'preferences' => has('preferences.manage'),
    'users' => admin,
    'milestones' => view('projects'),
    'companies' ||
    'applications' ||
    'contacts' ||
    'references' ||
    'data' => admin,
    _ => view(key) || has('$key.create'),
  };
}

class Api {
  final SupabaseClient client;
  Api(this.client);
  String get userId => client.auth.currentUser!.id;
  Future<dynamic> rpc(String name, [Record params = const {}]) async {
    try {
      return await client.rpc(name, params: params);
    } on PostgrestException catch (e) {
      if (e.message.contains('DATA_CONFLICT'))
        throw Exception(
          'This record changed on another device. Refresh and review it before saving.',
        );
      rethrow;
    }
  }

  Future<Record> access() async => object(await rpc('work_access'));
  Future<Record> context() async => object(await rpc('work_context'));
  Future<Record> workList(String kind, int page, String search) async => object(
    await rpc('work_list', {
      'p_kind': kind,
      'p_page': page,
      'p_search': search,
    }),
  );
  Future<void> workSave(String kind, Record record) async {
    await rpc('work_save', {'p_kind': kind, 'p_record': record});
  }

  Future<void> workDelete(String kind, Record record) async {
    await rpc('work_delete', {
      'p_kind': kind,
      'p_id': kind == 'roles'
          ? (record['permission_id'] ?? record['id'])
          : record['id'],
      'p_version': record['version'],
    });
  }

  Future<void> credentials(Record body) async {
    final response = await client.functions.invoke(
      'workspace-users',
      body: body,
    );
    final result = object(response.data);
    if (response.status >= 400 ||
        result['error'] != null ||
        result['severity'] == 'error')
      throw Exception(
        result['message'] ?? result['error'] ?? 'User management failed.',
      );
  }

  Future<Record> directory(Record query, int page, [int size = 50]) async =>
      object(
        await rpc('directory_page', {
          'p_query': query,
          'p_page': page,
          'p_page_size': size,
        }),
      );
  Future<Record> summary() async =>
      object(await rpc('directory_summary', {'p_today': today()}));
  Future<List<Record>> allCompanies([Record query = const {}]) async {
    final result = <Record>[];
    var page = 1;
    while (true) {
      final batch = await directory(query, page++, 500);
      final rows = records(batch['rows']);
      result.addAll(rows);
      if (rows.isEmpty || result.length >= (batch['total'] as num? ?? 0))
        return result;
    }
  }

  Future<void> saveCompany(Record company) async {
    await rpc('save_company_record', {
      'p_record': companyPayload(company),
      'p_user_id': userId,
    });
  }

  Future<void> deleteCompany(Record company) async {
    await rpc('delete_company_record', {
      'p_id': company['id'],
      'p_version': int.parse(str(company['companyVersion'])),
      'p_user_id': userId,
    });
  }

  Future<void> deleteApplication(Record app) async {
    await rpc('delete_application', {
      'p_id': app['id'],
      'p_version': int.parse(str(app['version'])),
      'p_user_id': userId,
    });
  }

  Record companyPayload(Record company) {
    final result = copyRecord(company);
    for (final key in [
      'contributorName',
      'ownerId',
      'sourceId',
      'trackingId',
      'createdAt',
      'updatedAt',
      'deletedAt',
      'updates',
      'importApplications',
    ]) {
      result.remove(key);
    }
    result['applications'] = records(company['applications']);
    result['contacts'] = records(
      company['contacts'],
    ).map((p) => {...p, 'kind': p['kind'] ?? 'contact'}).toList();
    return result;
  }

  Future<void> bulkSave(
    List<Record> companies, {
    bool restore = false,
    void Function(int, int)? progress,
    bool Function()? cancelled,
  }) async {
    if (companies.length > 100000)
      throw Exception('Import at most 100,000 records.');
    if (companies.map((company) => str(company['id'])).toSet().length !=
        companies.length)
      throw Exception('Upload contains duplicate company IDs.');
    var uploaded = 0;
    final batches = <List<Record>>[];
    var batch = <Record>[];
    var bytes = 2;
    for (final company in companies) {
      final row = companyPayload(company);
      final size = utf8.encode(jsonEncode(row)).length + 1;
      if (size > 512 * 1024)
        throw Exception('Record ${row['name']} exceeds 512 KB.');
      if (batch.isNotEmpty &&
          (batch.length >= 200 || bytes + size > 256 * 1024)) {
        batches.add(batch);
        batch = [];
        bytes = 2;
      }
      batch.add(row);
      bytes += size;
    }
    if (batch.isNotEmpty) batches.add(batch);
    Future<void> send(List<Record> rows, [int attempt = 0]) async {
      if (cancelled?.call() == true) throw Exception('Import cancelled.');
      try {
        await rpc('save_company_batch', {
          'p_rows': rows,
          'p_user_id': userId,
          'p_mode': restore ? 'restore' : 'merge',
        });
      } on PostgrestException catch (e) {
        if (e.code == '57014' && rows.length > 1) {
          final middle = rows.length ~/ 2;
          await send(rows.sublist(0, middle));
          await send(rows.sublist(middle));
          return;
        }
        if (['40001', '40P01'].contains(e.code) && attempt < 2) {
          await Future<void>.delayed(
            Duration(milliseconds: 300 * (attempt + 1)),
          );
          await send(rows, attempt + 1);
          return;
        }
        rethrow;
      }
      uploaded += rows.length;
      progress?.call(uploaded, companies.length);
    }

    try {
      for (final rows in batches) {
        await send(rows);
      }
    } catch (e) {
      throw Exception('$e $uploaded confirmed records remain saved.');
    }
  }

  Future<Record> profile() async {
    final row = object(
      await client
          .from('profiles')
          .select('id,display_name,email,phone,avatar_path,role_id')
          .eq('id', userId)
          .single(),
    );
    if (str(row['avatar_path']).isNotEmpty) {
      try {
        row['avatarUrl'] = await client.storage
            .from('profile-pictures')
            .createSignedUrl(str(row['avatar_path']), 3600);
      } catch (_) {}
    }
    return row;
  }

  Future<Record> saveProfile(
    Record old,
    String name,
    String phone, {
    Uint8List? photo,
    String extension = 'jpg',
    bool remove = false,
  }) async {
    var path = remove ? '' : str(old['avatar_path']);
    String? newPath;
    try {
      if (photo != null) {
        if (photo.length > 5 * 1024 * 1024)
          throw Exception('Choose a picture smaller than 5 MB.');
        newPath = '$userId/${newId()}.$extension';
        await client.storage
            .from('profile-pictures')
            .uploadBinary(
              newPath,
              photo,
              fileOptions: FileOptions(
                contentType: extension == 'png'
                    ? 'image/png'
                    : extension == 'webp'
                    ? 'image/webp'
                    : 'image/jpeg',
              ),
            );
        path = newPath;
      }
      await rpc('update_profile', {
        'p_name': name.trim(),
        'p_phone': phone.trim(),
        'p_avatar_path': path,
        'p_user_id': userId,
      });
    } catch (e) {
      if (newPath != null) {
        try {
          await client.storage.from('profile-pictures').remove([newPath]);
        } catch (_) {}
      }
      rethrow;
    }
    if (str(old['avatar_path']).isNotEmpty && old['avatar_path'] != path) {
      try {
        await client.storage.from('profile-pictures').remove([
          str(old['avatar_path']),
        ]);
      } catch (_) {}
    }
    return profile();
  }
}

const companyFields = {
  'name': 'Company name',
  'website': 'Website',
  'linkedin': 'LinkedIn URL',
  'email': 'Company email',
  'careerEmails': 'Career email addresses',
  'address': 'Company address',
  'careers': 'Careers / apply links',
  'city': 'City',
  'state': 'State / province',
  'country': 'Country',
  'location': 'Full source location',
  'hiringCountries': 'Hiring countries',
  'industry': 'Industry / sector',
  'size': 'Size band',
  'employees': 'Employees',
  'stage': 'Stage',
  'companyStatus': 'Company status',
  'hiring': 'Hiring flag',
  'remote': 'Remote policy',
  'region': 'Remote hiring region',
  'technologies': 'Technology stack',
  'profile': 'Company / contact profile',
  'source': 'Source URLs',
  'sourceUpdated': 'Source record updated',
  'description': 'Details',
  'retrieved': 'Retrieved date',
};
Record blankCompany() => {
  'id': newId(),
  'name': '',
  'category_id': '',
  'category': '',
  'status': 'Not applied',
  'priority': 'Normal',
  'contacts': [],
  'applications': [],
  'extra': {},
};
