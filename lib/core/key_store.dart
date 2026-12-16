import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Everything this phone needs to take part in one job.
class JobCreds {
  final String jobId;
  final String memberId;
  final String token;
  final String role; // gc | gf | sub
  final Uint8List seed; // this phone's private identity for the job
  final Map<int, Uint8List> keys; // epoch -> job key

  const JobCreds({
    required this.jobId,
    required this.memberId,
    required this.token,
    required this.role,
    required this.seed,
    required this.keys,
  });

  JobCreds withRole(String r) => JobCreds(
      jobId: jobId, memberId: memberId, token: token, role: r, seed: seed, keys: keys);

  int get latestEpoch => keys.isEmpty ? 0 : keys.keys.reduce(max);
  Uint8List? get latestKey => keys[latestEpoch];

  Map<String, dynamic> toJson() => {
        'jobId': jobId,
        'memberId': memberId,
        'token': token,
        'role': role,
        'seed': base64Encode(seed),
        'keys': {for (final e in keys.entries) '${e.key}': base64Encode(e.value)},
      };

  factory JobCreds.fromJson(Map<String, dynamic> j) => JobCreds(
        jobId: j['jobId'] as String,
        memberId: j['memberId'] as String,
        token: j['token'] as String,
        role: j['role'] as String,
        seed: base64Decode(j['seed'] as String),
        keys: {
          for (final e in (j['keys'] as Map<String, dynamic>).entries)
            int.parse(e.key): base64Decode(e.value as String),
        },
      );
}

/// Stored in the iPhone Keychain / Android Keystore — never in plain files.
class KeyStore {
  static const _s = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
  static const _index = 'crew_jobs_index';

  static Future<List<String>> jobIds() async {
    final raw = await _s.read(key: _index);
    if (raw == null) return [];
    return (jsonDecode(raw) as List).cast<String>();
  }

  static Future<void> save(JobCreds c) async {
    await _s.write(key: 'crew_job_${c.jobId}', value: jsonEncode(c.toJson()));
    final ids = await jobIds();
    if (!ids.contains(c.jobId)) {
      ids.add(c.jobId);
      await _s.write(key: _index, value: jsonEncode(ids));
    }
  }

  static Future<JobCreds?> load(String jobId) async {
    final raw = await _s.read(key: 'crew_job_$jobId');
    if (raw == null) return null;
    return JobCreds.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  static Future<void> remove(String jobId) async {
    await _s.delete(key: 'crew_job_$jobId');
    final ids = await jobIds();
    ids.remove(jobId);
    await _s.write(key: _index, value: jsonEncode(ids));
  }
}
