import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Your position on the job, from the top down. Directors and General
/// Team Leads run the job with the Administrator; everyone else is team. Anything more
/// specific (trainee year, licence…) can go in your title.
enum CrewRole {
  gc,
  superintendent,
  gf,
  foreman,
  journeyman, // finished an apprenticeship; fully qualified in the role
  apprentice,
}

extension CrewRoleX on CrewRole {
  String get code => switch (this) {
        CrewRole.gc => 'gc',
        CrewRole.superintendent => 'super',
        CrewRole.gf => 'gf',
        CrewRole.foreman => 'sub', // saved profiles from before stay Team Lead
        CrewRole.journeyman => 'jman',
        CrewRole.apprentice => 'app',
      };

  String get label => switch (this) {
        CrewRole.gc => 'Administrator',
        CrewRole.superintendent => 'Director',
        CrewRole.gf => 'Department Head',
        CrewRole.foreman => 'Team Lead',
        CrewRole.journeyman => 'Team Member',
        CrewRole.apprentice => 'Trainee',
      };

  /// Short name for chips.
  String get short => switch (this) {
        CrewRole.gc => 'Administrator',
        CrewRole.superintendent => 'Director',
        CrewRole.gf => 'Department Head',
        CrewRole.foreman => 'Team Lead',
        CrewRole.journeyman => 'Team Member',
        CrewRole.apprentice => 'Trainee',
      };

  /// The title filled in for you (you can change it).
  String get defaultTitle => this == CrewRole.gc ? '' : label;

  /// Administrator, Director or Department Head: runs the job.
  bool get runsJobs =>
      this == CrewRole.gc ||
      this == CrewRole.superintendent ||
      this == CrewRole.gf;

  /// The access this position gets on a job ('super', 'gf' or 'sub').
  /// The Administrator is whoever makes the job.
  String get access => switch (this) {
        CrewRole.gc => 'gc',
        CrewRole.superintendent => 'super',
        CrewRole.gf => 'gf',
        _ => 'sub',
      };

  bool get isApprentice => this == CrewRole.apprentice;

  static CrewRole fromCode(String c) {
    for (final r in CrewRole.values) {
      if (r.code == c) return r;
    }
    // Saved before the switch: Mechanic is now Team Member, and the
    // 1st–4th year trainee spots are just Trainee.
    if (c == 'mech') return CrewRole.journeyman;
    if (c.startsWith('app')) return CrewRole.apprentice;
    return CrewRole.foreman;
  }
}

/// The person using this phone. Shared ONLY with teams on their jobs, and
/// locked end-to-end before it leaves the phone.
class Profile {
  final CrewRole role;
  final String name;
  final String title;
  final String company;
  final String trade;
  final String phone;
  final String email;
  final String nickname; // what the team calls you ("Tank")

  const Profile({
    required this.role,
    required this.name,
    required this.title,
    required this.company,
    required this.trade,
    required this.phone,
    required this.email,
    this.nickname = '',
  });

  /// Name and phone are all it takes (the title comes from your position).
  /// Your role is picked when you join a job; email is optional.
  bool get isComplete =>
      name.trim().isNotEmpty &&
      title.trim().isNotEmpty &&
      phone.trim().isNotEmpty;

  Profile withTrade(String t) => Profile(
        role: role,
        name: name,
        title: title,
        company: company,
        trade: t,
        phone: phone,
        email: email,
        nickname: nickname,
      );

  Map<String, dynamic> toJson() => {
        'role': role.code,
        'name': name,
        'title': title,
        'company': company,
        'trade': trade,
        'phone': phone,
        'email': email,
        'nickname': nickname,
      };

  /// What the team sees on the contact list.
  Map<String, dynamic> toContactJson() => {
        'name': name,
        'title': title,
        'company': company,
        'trade': trade,
        'phone': phone,
        'email': email,
        'nickname': nickname,
      };

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        role: CrewRoleX.fromCode((j['role'] ?? 'sub') as String),
        name: (j['name'] ?? '') as String,
        title: (j['title'] ?? '') as String,
        company: (j['company'] ?? '') as String,
        trade: (j['trade'] ?? '') as String,
        phone: (j['phone'] ?? '') as String,
        email: (j['email'] ?? '') as String,
        nickname: (j['nickname'] ?? '') as String,
      );
}

class ProfileStore {
  static const _s = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
  static const _key = 'crew_profile';

  static Future<Profile?> load() async {
    final raw = await _s.read(key: _key);
    if (raw == null) return null;
    try {
      return Profile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static const _atKey = 'crew_profile_at';

  static Future<void> save(Profile p) async {
    await _s.write(key: _key, value: jsonEncode(p.toJson()));
    await _s.write(
        key: _atKey, value: '${DateTime.now().millisecondsSinceEpoch}');
  }

  /// When this phone's profile was last saved (ms), so the newest change to
  /// a contact card wins across the team.
  static Future<int> savedAt() async {
    final raw = await _s.read(key: _atKey);
    return int.tryParse(raw ?? '') ?? 0;
  }
}
