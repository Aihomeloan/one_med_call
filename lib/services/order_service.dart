import '../data/feed_store.dart';
import '../data/job_orders.dart';
import '../data/job_store.dart';
import '../data/roles.dart';
import 'crew_service.dart';
import 'feed_service.dart';

/// Adds and changes Schedule Changes / Tasks on a job.
class OrderService {
  /// Send an add / change / removal to the whole team (locked), and, on a
  /// Administrator / Director / Department Head phone, fold it into the job's
  /// shared copy right away. Returns the job as this phone now has it.
  static Future<JobInfo> save(JobInfo job, JobOrder o) async {
    await FeedService.send(job, {'t': FeedType.order, 'o': o.toJson()});
    if (!isBossRole(job.myRole)) return job;
    return CrewService.saveAndShare(
        job.copyWith(orders: OrderBook.merge(job.orders, [o])));
  }
}
