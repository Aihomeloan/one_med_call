import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// One person on a job's contact list.
///
/// • App users (Administrator, Director, Department Head, team) come from their own
///   profile, which they lock and share when they join.
/// • "Other" contacts (inspector, owner's rep, supplier...) are added by
///   hand by the Administrator or a Department Head and shared with the whole job.
class CrewContact {
  final String id; // memberId for app users, "c_..." for hand-added
  final String role; // gc | gf | sub | other
  final String name;
  final String title;
  final String company;
  final String trade;
  final String phone;
  final String email;
  final bool manual;
  final String nickname; // "Tank"
  final String worksUnderId; // the sub they work for (contact id), or ''
  final String worksUnderName; // e.g. "Acme Staffing (Physical Therapy)"
  final int editedAt; // ms since epoch of the last change (0 = unknown)
  final String editedBy; // memberId of whoever last changed it ('' = them / unknown)

  const CrewContact({
    required this.id,
    required this.role,
    required this.name,
    this.title = '',
    this.company = '',
    this.trade = '',
    this.phone = '',
    this.email = '',
    this.manual = false,
    this.nickname = '',
    this.worksUnderId = '',
    this.worksUnderName = '',
    this.editedAt = 0,
    this.editedBy = '',
  });

  bool get hasPhone => phoneDigits.length >= 7;
  bool get hasEmail => email.trim().contains('@');

  String get phoneDigits => phone.replaceAll(RegExp(r'[^0-9+]'), '');

  /// Used to spot the same person across different jobs.
  String get mergeKey {
    var d = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.length == 11 && d.startsWith('1')) d = d.substring(1);
    if (d.length >= 7) return 'p:$d';
    if (hasEmail) return 'e:${email.trim().toLowerCase()}';
    return 'n:${name.trim().toLowerCase()}';
  }

  String get firstName {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.isEmpty ? '' : parts.first;
  }

  String get lastName {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.length < 2 ? '' : parts.sublist(1).join(' ');
  }

  /// Mike "Tank" Roberts — first, nickname, last.
  String get displayName {
    final n = nickname.trim();
    if (n.isEmpty) return name.trim();
    final last = lastName;
    return last.isEmpty ? '$firstName "$n"' : '$firstName "$n" $last';
  }

  /// Sort by first name, then last name.
  String get sortKey => '${firstName.toLowerCase()} ${lastName.toLowerCase()}';

  bool matches(String q) {
    final t = q.trim().toLowerCase();
    if (t.isEmpty) return true;
    return '$name $nickname $title $trade $company $worksUnderName'
        .toLowerCase()
        .contains(t);
  }

  String get subtitle {
    final parts = <String>[
      if (title.trim().isNotEmpty) title.trim(),
      if (trade.trim().isNotEmpty) trade.trim(),
      if (company.trim().isNotEmpty) company.trim(),
    ];
    return parts.join(' · ');
  }

  CrewContact copyWith({
    String? role,
    String? name,
    String? title,
    String? company,
    String? trade,
    String? phone,
    String? email,
    String? nickname,
    String? worksUnderId,
    String? worksUnderName,
    int? editedAt,
    String? editedBy,
  }) =>
      CrewContact(
        id: id,
        role: role ?? this.role,
        name: name ?? this.name,
        title: title ?? this.title,
        company: company ?? this.company,
        trade: trade ?? this.trade,
        phone: phone ?? this.phone,
        email: email ?? this.email,
        manual: manual,
        nickname: nickname ?? this.nickname,
        worksUnderId: worksUnderId ?? this.worksUnderId,
        worksUnderName: worksUnderName ?? this.worksUnderName,
        editedAt: editedAt ?? this.editedAt,
        editedBy: editedBy ?? this.editedBy,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'name': name,
        'title': title,
        'company': company,
        'trade': trade,
        'phone': phone,
        'email': email,
        'manual': manual,
        'nickname': nickname,
        'worksUnderId': worksUnderId,
        'worksUnderName': worksUnderName,
        'at': editedAt,
        if (editedBy.isNotEmpty) 'by': editedBy,
      };

  factory CrewContact.fromJson(Map<String, dynamic> j) => CrewContact(
        id: (j['id'] ?? '') as String,
        role: (j['role'] ?? 'other') as String,
        name: (j['name'] ?? '') as String,
        title: (j['title'] ?? '') as String,
        company: (j['company'] ?? '') as String,
        trade: (j['trade'] ?? '') as String,
        phone: (j['phone'] ?? '') as String,
        email: (j['email'] ?? '') as String,
        manual: (j['manual'] ?? false) as bool,
        nickname: (j['nickname'] ?? '') as String,
        worksUnderId: (j['worksUnderId'] ?? '') as String,
        worksUnderName: (j['worksUnderName'] ?? '') as String,
        editedAt: ((j['at'] ?? 0) as num).toInt(),
        editedBy: (j['by'] ?? '') as String,
      );

  /// From a member's locked-then-opened profile card.
  factory CrewContact.fromProfileJson(
          String memberId, String role, Map<String, dynamic> j) =>
      CrewContact(
        id: memberId,
        role: role,
        name: (j['name'] ?? '') as String,
        title: (j['title'] ?? '') as String,
        company: (j['company'] ?? '') as String,
        trade: (j['trade'] ?? '') as String,
        phone: (j['phone'] ?? '') as String,
        email: (j['email'] ?? '') as String,
        nickname: (j['nickname'] ?? '') as String,
        editedAt: ((j['at'] ?? 0) as num).toInt(),
      );

  static String newManualId() =>
      'c_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
}

/// The last known app-user contacts for each job, kept on this phone so
/// contacts work with no signal and the main list can show every job.
class ContactCache {
  static Future<Directory> _dir() async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory('${docs.path}/contacts');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<void> save(String jobId, List<CrewContact> people) async {
    final d = await _dir();
    await File('${d.path}/$jobId.json')
        .writeAsString(jsonEncode([for (final p in people) p.toJson()]));
  }

  static Future<List<CrewContact>> load(String jobId) async {
    try {
      final d = await _dir();
      final f = File('${d.path}/$jobId.json');
      if (!await f.exists()) return [];
      final list = jsonDecode(await f.readAsString()) as List;
      return [
        for (final e in list) CrewContact.fromJson(e as Map<String, dynamic>)
      ];
    } catch (_) {
      return [];
    }
  }

  static Future<void> delete(String jobId) async {
    final d = await _dir();
    final f = File('${d.path}/$jobId.json');
    if (await f.exists()) await f.delete();
  }
}
