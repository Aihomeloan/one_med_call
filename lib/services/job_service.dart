import 'dart:convert';
import '../core/crew_crypto.dart';
import '../core/key_store.dart';
import '../core/relay_client.dart';
import '../data/job_store.dart';
import '../data/profile.dart';

class JobService {
  /// Administrator creates a job: new phone identity + job key, register on the relay,
  /// save keys to the Keychain, save the job on the phone, and post a
  /// locked copy so team leads who join later get caught up.
  static Future<JobInfo> createJob({
    required Profile me,
    required String name,
    required String address,
    required DateTime? moveIn,
    required int seatLimit,
    required List<String> trades,
    required List<String> areas,
  }) async {
    final id = await CrewCrypto.newIdentity();
    final key = CrewCrypto.newJobKey();

    final res = await const RelayClient().post('/job/create', {
      'seatLimit': seatLimit,
      'pubkey': id.pubB64,
      'profile': await CrewCrypto.seal(jsonEncode(me.toContactJson()), key, 1),
    });

    final jobId = res['jobId'] as String;
    final token = res['token'] as String;

    await KeyStore.save(JobCreds(
      jobId: jobId,
      memberId: res['memberId'] as String,
      token: token,
      role: 'gc',
      seed: id.seed,
      keys: {1: key},
    ));

    final job = JobInfo(
      jobId: jobId,
      name: name.trim(),
      address: address.trim(),
      moveIn: moveIn,
      seatLimit: seatLimit,
      trades: trades,
      areas: areas,
      myRole: 'gc',
      createdAt: DateTime.now(),
    );
    await JobStore.save(job);

    try {
      await RelayClient(token).post('/snapshot/put', {
        'epoch': 1,
        'seq': 0,
        'body': await CrewCrypto.seal(jsonEncode(job.toSnapshotJson()), key, 1),
      });
    } catch (_) {
      // Not fatal — the job works; the snapshot is re-sent on the next change.
    }
    return job;
  }

  /// Administrator deletes a job everywhere: relay, Keychain, and this phone.
  static Future<void> deleteJob(JobInfo job) async {
    final creds = await KeyStore.load(job.jobId);
    if (creds != null) {
      try {
        await RelayClient(creds.token).post('/job/delete', {});
      } on RelayException catch (e) {
        // Already gone on the relay is fine.
        if (e.status != 401 && e.status != 410) rethrow;
      }
    }
    await KeyStore.remove(job.jobId);
    await JobStore.delete(job.jobId);
  }
}
