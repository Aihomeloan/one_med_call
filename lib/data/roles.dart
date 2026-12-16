// Access on a job (kept by the relay):
//   gc    – made the job and holds the plan
//   super – Director (can be more than one)
//   gf    – Department Head
//   sub   – team: Team Lead, Team Member, Trainee
// The person's actual position (Team Member, Trainee…) is their
// title, which travels locked inside their contact card.

/// Administrator, Directors and Department Heads run the job day to day.
bool isBossRole(String r) => r == 'gc' || r == 'super' || r == 'gf';

/// Administrator and Directors run the whole job (bring in Supers and GFs).
bool isTopRole(String r) => r == 'gc' || r == 'super';

/// Who can fix someone's card or take them off the job:
///   • the Administrator — anyone (except the Administrator)
///   • a Director or Department Head — only their own team: the people
///     who joined with their code, and those people's team
///   • team — nobody (everyone can always change their own info)
/// [leadOf] maps each person to their lead, as the relay reports it.
bool canManageMember({
  required String byId,
  required String byRole,
  required String targetId,
  required String targetRole,
  required Map<String, String?> leadOf,
}) {
  if (byId == targetId || targetRole == 'gc' || !isBossRole(byRole)) return false;
  if (byRole == 'gc') return true;
  if (targetRole == 'super') return false; // only the Administrator manages Directors
  if (targetRole == 'gf' && byRole != 'super') return false;
  var l = leadOf[targetId];
  final seen = <String>{};
  while (l != null && seen.add(l)) {
    if (l == byId) return true;
    l = leadOf[l];
  }
  return false;
}

/// Sort order: Administrator, Directors, Department Heads, team, other contacts.
int roleRank(String r) => switch (r) {
      'gc' => 0,
      'super' => 1,
      'gf' => 2,
      'sub' => 3,
      _ => 4,
    };
