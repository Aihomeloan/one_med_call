import 'dart:io' show Platform;
import 'package:material_ui/material_ui.dart';

export '../data/roles.dart';

const kGold = Color(0xFFF5B70A);
const kBlack = Color(0xFF000000);
const kPanel = Color(0xFF141414);
const kLine = Color(0xFF2A2A2A);

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String fmtDate(DateTime d) => '${_months[d.month - 1]} ${d.day}, ${d.year}';

String fmtClock(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '$h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// "2:15 PM" today, "Yesterday 2:15 PM", or "Nov 3, 2:15 PM".
String fmtWhen(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return fmtClock(d);
  if (diff == 1) return 'Yesterday ${fmtClock(d)}';
  return '${_months[d.month - 1]} ${d.day}, ${fmtClock(d)}';
}

/// "in 5 days" / "today" / "expired" — for invite codes.
String fmtUntil(DateTime d) {
  final days = d.difference(DateTime.now()).inHours / 24;
  if (days < 0) return 'expired';
  if (days < 1) return 'today';
  if (days < 2) return 'tomorrow';
  return 'in ${days.round()} days';
}

String roleLabel(String code) => switch (code) {
      'gc' => 'Administrator',
      'super' => 'Director',
      'gf' => 'Department Head',
      'other' => 'Contact',
      _ => 'Team',
    };

String roleShort(String code) => switch (code) {
      'gc' => 'Administrator',
      'super' => 'Super',
      'gf' => 'Dept. Head',
      'other' => 'Contact',
      _ => 'Team',
    };

Widget sectionLabel(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: kGold,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// Home button — goes back to My Jobs from anywhere.
Widget homeButton(BuildContext context) => IconButton(
      tooltip: 'My Jobs',
      icon: const Icon(Icons.home_outlined),
      onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
    );

/// A small gold outline tag, used for roles and job names.
Widget pill(String text, {Color color = kGold, IconData? icon}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 4),
          ],
          Text(text, style: TextStyle(color: color, fontSize: 11)),
        ],
      ),
    );

/// Standard dark card used for jobs, team and contacts.
Widget panelCard({required Widget child, VoidCallback? onTap, Color? border}) =>
    Card(
      color: kPanel,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: border ?? kLine),
      ),
      child: onTap == null
          ? child
          : InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: child,
            ),
    );

/// Plain-English messages for relay problems, so nobody sees an error code.
String friendlyError(Object e) {
  final s = e.toString();
  if (s.contains('offline')) {
    return 'No connection. Try again when you have signal.';
  }
  if (s.contains('payer_only')) {
    return 'Only the person who pays for this job can do that.';
  }
  if (s.contains('cannot_remove_payer') || s.contains('cannot_change_payer')) {
    return 'That\'s the person who pays for this job. They stay on it.';
  }
  if (s.contains('job_held')) {
    return 'This job is on hold: the Administrator left it. It\'s read-only until '
        'GoldenApexApps hands it to someone on the job.';
  }
  if (s.contains('job_finished')) {
    return 'This job is finished. Everything stays on your phone to look back on.';
  }
  if (s.contains('job_suspended')) {
    return 'This job has been suspended by GoldenApexApps. Questions: '
        'info@goldenapexapps.com.';
  }
  if (s.contains('account_blocked')) {
    return 'This plan has been blocked by GoldenApexApps. Questions: '
        'info@goldenapexapps.com.';
  }
  if (s.contains('no_seats_left')) {
    return 'All seats are used. Remove someone or add a bigger seat pack.';
  }
  if (s.contains('seat_pack_required')) {
    return 'That many seats needs a bigger seat pack.';
  }
  if (s.contains('code_not_valid')) {
    return 'That code didn\'t work. It may be used, expired or typed wrong.';
  }
  if (s.contains('not_a_member')) {
    return 'You\'re no longer on this job.';
  }
  if (s.contains('job_gone')) {
    return 'This job was deleted by the Administrator.';
  }
  if (s.contains('gc_only_for_super')) {
    return 'Only the Administrator can remove a Director.';
  }
  if (s.contains('gc_or_super_only') || s.contains('gc_only_for_gf')) {
    return 'Only the Administrator or a Director can bring in or remove '
        'Directors and Department Heads.';
  }
  if (s.contains('gc_or_gf_only')) {
    return 'Only the Administrator, a Director or a Department Head can do that.';
  }
  if (s.contains('gc_only')) {
    return 'Only the Administrator can do that.';
  }
  if (s.contains('cannot_remove_gc')) {
    return 'The Administrator can\'t be removed from their own job.';
  }
  if (s.contains('job_paused')) {
    return 'This job is paused. The Administrator\'s plan needs renewing.';
  }
  if (s.contains('plan_needed')) {
    return 'Start a plan to invite your team. It\'s free for 7 days.';
  }
  if (s.contains('billing_not_set_up') || s.contains('store_unavailable')) {
    return 'Couldn\'t check the plan with the store right now. Try again soon.';
  }
  if (s.contains('purchase_not_found')) {
    return 'No plan found for this ${Platform.isIOS ? 'Apple ID' : 'Google account'}.';
  }
  if (s.contains('rate_limited')) {
    return 'Too many tries. Wait a minute and try again.';
  }
  return 'Something went wrong. Try again.';
}
