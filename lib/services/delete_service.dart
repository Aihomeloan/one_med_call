import 'dart:io';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import '../core/key_store.dart';
import '../core/relay_client.dart';
import '../data/job_store.dart';
import 'crew_service.dart';

/// "Delete my info": takes this phone off every job on the relay, then
/// erases everything 1MedCall keeps on the phone.
class DeleteService {
  /// How many jobs this phone is on, split by Administrator jobs (deleted for the whole
  /// team) and everything else (you're just taken off).
  static Future<({int gcJobs, int otherJobs})> summary() async {
    var gc = 0;
    var other = 0;
    for (final id in await KeyStore.jobIds()) {
      final c = await KeyStore.load(id);
      if (c == null) continue;
      if (c.role == 'gc') {
        gc++;
      } else {
        other++;
      }
    }
    return (gcJobs: gc, otherJobs: other);
  }

  /// Throws a RelayException if the relay can't be reached. Jobs finished
  /// before that are already gone from the relay and this phone; running it
  /// again picks up the rest.
  static Future<void> deleteEverything() async {
    final ids = <String>{
      ...await KeyStore.jobIds(),
      for (final j in await JobStore.list()) j.jobId,
    };
    for (final id in ids) {
      final c = await KeyStore.load(id);
      if (c != null) {
        try {
          await RelayClient(c.token).post('/member/leave', {});
        } on RelayException catch (e) {
          // Already off the job, the job is gone, or GoldenApexApps has
          // suspended it (its records are held): nothing more to do there.
          if (e.status != 401 && e.status != 410 && e.code != 'job_suspended') {
            rethrow;
          }
        }
      }
      await CrewService.forgetJob(id);
    }

    // Everything on the relay is done. Now clear the phone.
    try {
      // Stays on the token API to match how the relay sends (see push_service).
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
    try {
      final docs = await getApplicationDocumentsDirectory();
      for (final name in ['jobs', 'contacts', 'feed']) {
        final d = Directory('${docs.path}/$name');
        if (await d.exists()) await d.delete(recursive: true);
      }
    } catch (_) {}
    const s = FlutterSecureStorage(
      iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
    );
    await s.deleteAll();
  }
}
