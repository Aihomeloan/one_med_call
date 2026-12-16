import 'package:material_ui/material_ui.dart';
import '../core/key_store.dart';
import '../data/contacts.dart';
import '../data/feed_store.dart';
import '../data/job_store.dart';
import '../data/profile.dart';
import '../services/crew_service.dart';
import '../services/feed_service.dart';
import 'brand.dart';
import 'contact_booklet.dart';
import 'contact_edit_screen.dart';
import 'profile_screen.dart';

/// The contact booklet for ONE job: app users (from their own profiles) plus
/// people the Administrator / Department Head added by hand. By Role or By Name,
/// A–Z tabs, tap a name to open their page.
class JobContactsScreen extends StatefulWidget {
  final JobInfo job;
  const JobContactsScreen({super.key, required this.job});

  @override
  State<JobContactsScreen> createState() => _JobContactsScreenState();
}

class _JobContactsScreenState extends State<JobContactsScreen> {
  late JobInfo _job = widget.job;
  List<CrewContact> _people = [];
  List<Member> _members = []; // with who runs whose team
  String? _myMemberId;
  String _role = 'all'; // all | gc | gf | sub | other
  BookMode _mode = BookMode.trade;
  final _search = TextEditingController();
  bool _syncing = true;
  String? _note;

  @override
  void initState() {
    super.initState();
    _loadCached();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadCached() async {
    final cached = await ContactCache.load(_job.jobId);
    final creds = await KeyStore.load(_job.jobId);
    final mode = await BookModeStore.load();
    if (!mounted) return;
    setState(() {
      _people = cached;
      _myMemberId = creds?.memberId;
      _mode = mode;
    });
    await _sync();
  }

  Future<void> _sync() async {
    setState(() => _syncing = true);
    try {
      final snap = await CrewService.refresh(_job);
      if (!mounted) return;
      setState(() {
        _job = snap.job;
        _members = snap.members;
        _people = [for (final m in snap.members) m.contact];
        _note = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _note = '${friendlyError(e)} Showing saved contacts.');
      }
    }
    if (mounted) setState(() => _syncing = false);
  }

  List<CrewContact> get _all => [..._people, ..._job.contacts];

  /// Team (and leads) someone could work under.
  List<CrewContact> get _bosses => [
        for (final c in _all)
          if ((c.role == 'sub' || isBossRole(c.role)) &&
              c.name != 'Waiting for their info')
            c
      ];

  List<BookEntry> get _entries {
    final q = _search.text;
    return [
      for (final c in _all)
        if ((_role == 'all' || c.role == _role) && c.matches(q))
          BookEntry(c, isMe: c.id == _myMemberId),
    ];
  }

  int _count(String role) => _all.where((c) => c.role == role).length;

  /// You can always change your own info. Someone else's card: the Administrator can
  /// fix anyone; a Director or Department Head only their own team.
  /// Hand-added contacts: the Administrator, or the lead who added them.
  bool _canEdit(BookEntry e) {
    if (e.isMe) return true;
    final c = e.c;
    if (c.manual) {
      if (_job.myRole == 'gc') return true;
      return _job.isBoss && (c.editedBy.isEmpty || c.editedBy == _myMemberId);
    }
    final m = _members.where((x) => x.memberId == c.id).toList();
    return m.isNotEmpty && CrewService.canManage(_job, _members, m.first);
  }

  Future<void> _open(BookEntry e, List<BookEntry> order) async {
    final id = await Navigator.of(context).push<String>(bookPageRoute(
      ContactPagesScreen(
        order: order,
        start: order.indexOf(e).clamp(0, order.length - 1),
        canEdit: _canEdit,
        everyone: [for (final c in _all) BookEntry(c)],
      ),
    ));
    if (id == null || !mounted) return;
    final c = _all.firstWhere((x) => x.id == id, orElse: () => e.c);
    if (c.id == _myMemberId) {
      await _editMe();
    } else if (c.manual) {
      await _addOrEdit(c);
    } else {
      await _editAppUser(c);
    }
  }

  /// Your own card → edit your profile (updates every job).
  Future<void> _editMe() async {
    final me = await ProfileStore.load();
    if (me == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ProfileScreen(role: me.role, existing: me),
    ));
    await Future<void>.delayed(const Duration(seconds: 1));
    _sync();
  }

  /// Administrator/GF fixes the card of someone on the app.
  Future<void> _editAppUser(CrewContact c) async {
    final res = await Navigator.of(context).push<ContactEditResult>(
      MaterialPageRoute(
        builder: (_) => ContactEditScreen(
          existing: c,
          jobTrades: _job.trades,
          worksUnderChoices: _bosses,
        ),
      ),
    );
    final saved = res?.saved;
    if (saved == null) return;
    try {
      final j = await CrewService.saveCardEdit(_job, saved);
      if (!mounted) return;
      setState(() {
        _job = j;
        _people = [
          for (final p in _people)
            p.id == saved.id ? saved.copyWith(role: p.role) : p
        ];
      });
      // Quiet heads-up so nothing changes behind their back.
      FeedService.send(j, {'t': FeedType.cardEdit, 'who': saved.id})
          .then<void>((_) {})
          .catchError((_) {});
      toast(context,
          'Updated. ${c.firstName.isEmpty ? 'They get' : '${c.firstName} gets'} a heads-up.');
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    }
  }

  Future<void> _addOrEdit([CrewContact? existing]) async {
    final res = await Navigator.of(context).push<ContactEditResult>(
      MaterialPageRoute(
        builder: (_) => ContactEditScreen(
          existing: existing,
          jobTrades: _job.trades,
          worksUnderChoices: _bosses,
        ),
      ),
    );
    if (res == null) return;
    final list = [..._job.contacts];
    if (existing != null) list.removeWhere((c) => c.id == existing.id);
    if (res.saved != null) {
      list.add(res.saved!.copyWith(editedBy: _myMemberId ?? ''));
    }
    list.sort((a, b) => a.sortKey.compareTo(b.sortKey));
    final updated = _job.copyWith(contacts: list);
    setState(() => _job = updated);
    try {
      final saved = await CrewService.saveAndShare(updated);
      if (mounted) {
        setState(() => _job = saved);
        toast(context,
            res.deleted ? 'Contact deleted.' : 'Saved and shared with the team.');
      }
    } catch (e) {
      // Saved on this phone; it'll be shared next time there's signal.
      await JobStore.save(updated.copyWith(updatedAt: DateTime.now()));
      if (mounted) {
        toast(context,
            'Saved on this phone. It\'ll share with the team when you have signal.');
      }
    }
  }

  Widget _chip(String key, String label) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          label: Text(label, style: const TextStyle(fontSize: 12)),
          selected: _role == key,
          onSelected: (_) => setState(() => _role = key),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final boss = _job.isBoss;
    return Scaffold(
      appBar: AppBar(
        title: Text('${_job.name} · Contacts', overflow: TextOverflow.ellipsis),
        actions: [homeButton(context)],
      ),
      floatingActionButton: boss
          ? FloatingActionButton.extended(
              backgroundColor: kGold,
              foregroundColor: Colors.black,
              icon: const Icon(Icons.person_add_alt),
              label: const Text('Add contact'),
              onPressed: () => _addOrEdit(),
            )
          : null,
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Column(
          children: [
            if (_syncing)
              const LinearProgressIndicator(color: kGold, minHeight: 2),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Name, nickname, role, company',
                        prefixIcon: const Icon(Icons.search),
                        isDense: true,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: BookModeToggle(
                  mode: _mode,
                  onChanged: (m) {
                    setState(() => _mode = m);
                    BookModeStore.save(m);
                  },
                ),
              ),
            ),
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                children: [
                  _chip('all', 'All (${_all.length})'),
                  _chip('gc', 'Administrator (${_count('gc')})'),
                  if (_count('super') > 0)
                    _chip('super', 'Director (${_count('super')})'),
                  _chip('gf', 'Department Head (${_count('gf')})'),
                  _chip('sub', 'Team (${_count('sub')})'),
                  if (_job.contacts.isNotEmpty)
                    _chip('other', 'Other (${_count('other')})'),
                ],
              ),
            ),
            if (_note != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Text(_note!,
                    style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ),
            Expanded(
              child: ContactBooklet(
                entries: _entries,
                mode: _mode,
                onOpen: _open,
                onRefresh: _sync,
                emptyText: _search.text.isEmpty
                    ? 'Nobody here yet.'
                    : 'No matches for "${_search.text}".',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
