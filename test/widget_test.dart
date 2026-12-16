// Quick checks that run with `flutter test`.
// (The old starter test used Flutter's counter-app template and no longer fit.)
import 'package:flutter_test/flutter_test.dart';
import 'package:one_med_call/data/contacts.dart';
import 'package:one_med_call/data/feed_store.dart';
import 'package:one_med_call/data/job_orders.dart';
import 'package:one_med_call/data/job_store.dart';
import 'package:one_med_call/data/profile.dart';
import 'package:one_med_call/data/roles.dart';
import 'package:one_med_call/services/billing_service.dart';
import 'package:one_med_call/services/crew_service.dart';
import 'package:one_med_call/ui/job_timeline.dart';

void main() {
  test('who runs the job', () {
    expect(isBossRole('gc'), isTrue);
    expect(isBossRole('super'), isTrue);
    expect(isBossRole('gf'), isTrue);
    expect(isBossRole('sub'), isFalse);
    expect(isTopRole('super'), isTrue);
    expect(isTopRole('gf'), isFalse);
  });

  test('bosses sort first', () {
    expect(roleRank('gc') < roleRank('super'), isTrue);
    expect(roleRank('super') < roleRank('gf'), isTrue);
    expect(roleRank('gf') < roleRank('sub'), isTrue);
  });

  group('who can fix whose card', () {
    // GC ← Super ← Flooring GF ← floor guy;  GC ← Drywall GF ← drywall guy
    final leadOf = <String, String?>{
      'gc': null,
      'sup': 'gc',
      'gfF': 'sup',
      'floor': 'gfF',
      'gfD': 'gc',
      'dry': 'gfD',
    };
    bool can(String by, String byRole, String t, String tRole) => canManageMember(
        byId: by, byRole: byRole, targetId: t, targetRole: tRole, leadOf: leadOf);

    test('GC can fix anyone but the GC', () {
      expect(can('gc', 'gc', 'dry', 'sub'), isTrue);
      expect(can('gc', 'gc', 'sup', 'super'), isTrue);
      expect(can('sup', 'super', 'gc', 'gc'), isFalse);
    });
    test('a GF only fixes their own crew', () {
      expect(can('gfF', 'gf', 'floor', 'sub'), isTrue);
      expect(can('gfF', 'gf', 'dry', 'sub'), isFalse);
      expect(can('gfD', 'gf', 'floor', 'sub'), isFalse);
    });
    test('a Super covers his whole company, nobody else', () {
      expect(can('sup', 'super', 'gfF', 'gf'), isTrue);
      expect(can('sup', 'super', 'floor', 'sub'), isTrue);
      expect(can('sup', 'super', 'dry', 'sub'), isFalse);
    });
    test('crew can\'t fix anyone, and nobody edits themselves this way', () {
      expect(can('floor', 'sub', 'dry', 'sub'), isFalse);
      expect(can('gfF', 'gf', 'gfF', 'gf'), isFalse);
    });
  });

  test('who changed a card travels with it', () {
    const c = CrewContact(id: 'floor', role: 'sub', name: 'Mike', editedBy: 'gfF');
    final back = CrewContact.fromJson(c.toJson());
    expect(back.editedBy, 'gfF');
    expect(CrewContact.fromJson(const CrewContact(id: 'x', role: 'sub', name: 'A').toJson()).editedBy, '');
  });

  group('job timeline', () {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final started = DateTime(now.year, now.month, now.day - 9);
    final job = JobInfo(
      jobId: 'j',
      name: 'Main St',
      address: '',
      moveIn: null,
      seatLimit: 10,
      trades: const [],
      areas: const [],
      myRole: 'gc',
      createdAt: started,
    );
    JobStatus st({DateTime? ends, DateTime? done}) => JobStatus(
        role: 'gc', epoch: 1, seatLimit: 10, seatsUsed: 0, latestSeq: 0,
        endsAt: ends, finishedAt: done);

    test('day count against the end date', () {
      final end = DateTime(started.year, started.month, started.day + 179);
      expect(timelineLine(job, st(ends: end)), startsWith('📅 Day 10 of 180'));
    });
    test('no end date', () {
      expect(timelineLine(job, st()), '📅 Day 10 · no end date');
    });
    test('past the end date keeps running', () {
      final end = DateTime(now.year, now.month, now.day - 2);
      expect(timelineLine(job, st(ends: end)), contains('past its end date'));
      expect(daysToEnd(st(ends: end)), -2);
    });
    test('finished', () {
      expect(timelineLine(job, st(done: today)), startsWith('✅ Finished'));
      expect(daysToEnd(st(ends: today, done: today)), isNull);
    });
    test('days to go', () {
      expect(daysToEnd(st(ends: DateTime(now.year, now.month, now.day + 5))), 5);
      expect(daysToEnd(st()), isNull);
    });
  });

  group('who pays and who leads', () {
    JobStatus st(String myRole, String? payer) => JobStatus(
        role: myRole, epoch: 1, seatLimit: 10, seatsUsed: 0, latestSeq: 0,
        payerId: payer);
    test('before any hand-over, the GC pays', () {
      expect(st('gc', null).isPayer('me'), isTrue);
      expect(st('super', null).isPayer('me'), isFalse);
    });
    test('after handing over the lead, the payer is still the payer', () {
      expect(st('super', 'me').isPayer('me'), isTrue);
      expect(st('gc', 'me').isPayer('newLead'), isFalse);
    });
  });

  test('joining needs just name and phone (trade is picked at the job)', () {
    const p = Profile(
        role: CrewRole.foreman, name: 'Mike', title: 'Foreman', company: '',
        trade: '', phone: '916-555-0100', email: '');
    expect(p.isComplete, isTrue);
    expect(p.withTrade('Flooring').trade, 'Flooring');
    expect(p.withTrade('Flooring').name, 'Mike');
  });

  test('a trade someone types in gets added to the job, unless the GC took it off', () {
    final job = JobInfo(
      jobId: 'j', name: 'Main St', address: '', moveIn: null, seatLimit: 10,
      trades: const ['Drywall', 'Flooring'], areas: const [], myRole: 'gc',
      createdAt: DateTime(2026, 1, 1), dismissedTrades: const ['Painting'],
    );
    Member m(String id, String trade) => Member(
          memberId: id,
          role: 'sub',
          pubkey: '',
          contact: CrewContact(id: id, role: 'sub', name: id, trade: trade),
          slot: null,
          hasProfile: true,
          isMe: false,
          needsKey: false,
          profileEpoch: 1,
        );
    final add = CrewService.newTradesFrom(job, [
      m('a', 'Firestopping'),
      m('b', 'firestopping'), // same trade, different case: once
      m('c', 'flooring'), // already on the job
      m('d', 'Painting'), // GC took it off on purpose
      m('e', ''),
    ]);
    expect(add, ['Firestopping']);
    final back = JobInfo.fromJson(job.toJson());
    expect(back.dismissedTrades, ['Painting']);
  });

  group('seat plans', () {
    test('prices show like the store does', () {
      expect(fmtPrice(29.99), '\$29.99');
      expect(fmtPrice(1499.99), '\$1,499.99');
      expect(fmtPrice(8499.99), '\$8,499.99');
    });
    test('a seat never costs more on a bigger plan', () {
      for (var i = 1; i < kPlans.length; i++) {
        final a = kPlans[i - 1], b = kPlans[i];
        expect(b.monthly / b.seats <= a.monthly / a.seats + 0.001, isTrue,
            reason: '${b.seats} seats costs more per seat than ${a.seats}');
        expect((b.yearly - b.monthly * 10).abs() < 0.2, isTrue,
            reason: '${b.seats}-seat yearly should be 10 months');
      }
    });
  });

  group('Change Orders / Work Orders', () {
    const people = {
      'gc': CrewContact(id: 'gc', role: 'gc', name: 'Gary GC'),
      'gf': CrewContact(id: 'gf', role: 'gf', name: 'Gina GF', title: 'General Foreman'),
      'fm': CrewContact(id: 'fm', role: 'sub', name: 'Frank', title: 'Foreman'),
      'fm2': CrewContact(id: 'fm2', role: 'sub', name: 'Fay', title: 'Foreman - HVAC'),
      'jm': CrewContact(id: 'jm', role: 'sub', name: 'Joe', title: 'Journeyman'),
      'ap': CrewContact(id: 'ap', role: 'sub', name: 'Al', title: 'Apprentice'),
    };
    JobOrder order(String id, String by, int at, {String n = 'CO-1', bool del = false}) =>
        JobOrder(id: id, kind: JobOrder.changeOrder, number: n, title: 'x',
            status: 'open', date: 0, by: by, byName: by, at: at, deleted: del);
    FeedItem msg(int seq, String from, JobOrder o) => FeedItem(
        seq: seq, senderId: from, at: seq, d: {'t': FeedType.order, 'o': o.toJson()});

    test('who can add', () {
      expect(OrderBook.canAdd('gc', ''), isTrue);
      expect(OrderBook.canAdd('super', ''), isTrue);
      expect(OrderBook.canAdd('gf', ''), isTrue);
      expect(OrderBook.canAdd('sub', 'Foreman'), isTrue);
      expect(OrderBook.canAdd('sub', 'Journeyman'), isFalse);
      expect(OrderBook.canAdd('sub', 'Apprentice'), isFalse);
      expect(OrderBook.canAdd('sub', 'Apprentice foreman'), isFalse);
    });

    test('foremen add; journeymen and apprentices are ignored', () {
      final all = OrderBook.build([], [
        msg(1, 'fm', order('a', 'fm', 1)),
        msg(2, 'jm', order('b', 'jm', 2)),
        msg(3, 'ap', order('c', 'ap', 3)),
        msg(4, 'gf', order('d', 'gf', 4)),
      ], people);
      expect(all.map((o) => o.id).toSet(), {'a', 'd'});
    });

    test('nobody adds one in someone else\'s name', () {
      final all = OrderBook.build([], [msg(1, 'fm', order('a', 'gc', 1))], people);
      expect(all, isEmpty);
    });

    test('a foreman changes only their own; leads change any', () {
      final shared = [order('a', 'fm', 1), order('b', 'fm2', 1)];
      final all = OrderBook.build(shared, [
        msg(5, 'fm', order('a', 'fm', 5, n: 'CO-1A')), // own: ok
        msg(6, 'fm', order('b', 'fm', 6, n: 'CO-HACK')), // Fay's: ignored
        msg(7, 'ap', order('a', 'ap', 7, n: 'CO-AP')), // apprentice: ignored
        msg(8, 'gf', order('b', 'fm2', 8, n: 'CO-2')), // GF fixes Fay's: ok
      ], people);
      final byId = {for (final o in all) o.id: o};
      expect(byId['a']!.number, 'CO-1A');
      expect(byId['b']!.number, 'CO-2');
      expect(byId['b']!.by, 'fm2'); // whoever added it stays on it
      expect(byId['b']!.editedBy, 'gf');
    });

    test('an older change never wins, and removed ones drop off the list', () {
      final all = OrderBook.build([order('a', 'fm', 10)], [
        msg(1, 'fm', order('a', 'fm', 5, n: 'OLD')),
        msg(2, 'gc', order('a', 'fm', 11, del: true)),
      ], people);
      expect(all.single.deleted, isTrue);
      expect(OrderBook.visible(all), isEmpty);
    });

    test('two copies of the job merge; newest wins', () {
      final m = OrderBook.merge(
          [order('a', 'fm', 3, n: 'A3'), order('b', 'gc', 1)],
          [order('a', 'fm', 2, n: 'A2'), order('c', 'gf', 1)]);
      expect(m.length, 3);
      expect(m.firstWhere((o) => o.id == 'a').number, 'A3');
      expect(OrderBook.same(m, [...m.reversed]), isTrue);
    });

    test('orders ride along in the job copy', () {
      final j = JobInfo(jobId: 'j', name: 'Job', address: '', moveIn: null,
          seatLimit: 5, trades: const [], areas: const [], myRole: 'gc',
          createdAt: DateTime(2026, 1, 1),
          orders: [order('a', 'fm', 1, n: 'WO-9')]);
      final back = JobInfo.fromSnapshot(j.toSnapshotJson(),
          jobId: 'j', myRole: 'sub', createdAt: j.createdAt);
      expect(back.orders.single.number, 'WO-9');
      expect(JobInfo.fromJson(j.toJson()).orders.single.id, 'a');
      expect(JobOrder.fromJson({'id': 'x', 'k': 'zz', 'n': '1'}), isNull);
    });
  });
}
