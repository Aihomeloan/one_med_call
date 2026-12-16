import 'package:material_ui/material_ui.dart';
import '../data/contacts.dart';
import '../data/job_store.dart';
import '../data/profile.dart';
import 'brand.dart';
import 'contact_booklet.dart';
import 'job_contacts_screen.dart';

class _Merged {
  CrewContact contact;
  final List<JobInfo> jobs = [];
  _Merged(this.contact);
}

/// The main contact booklet: everyone from ALL your jobs, duplicates merged.
/// Each page shows which jobs that person is on. Pick a job chip to see just
/// that job's people.
class AllContactsScreen extends StatefulWidget {
  const AllContactsScreen({super.key});

  @override
  State<AllContactsScreen> createState() => _AllContactsScreenState();
}

class _AllContactsScreenState extends State<AllContactsScreen> {
  List<JobInfo> _jobs = [];
  List<_Merged> _people = [];
  String? _jobFilter; // jobId, or null for all
  String _role = 'all';
  BookMode _mode = BookMode.trade;
  final _search = TextEditingController();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final me = await ProfileStore.load();
    final myKey = me == null
        ? null
        : CrewContact(
                id: 'me', role: 'gc', name: me.name, phone: me.phone, email: me.email)
            .mergeKey;
    final mode = await BookModeStore.load();
    final jobs = await JobStore.list();
    final byKey = <String, _Merged>{};
    for (final j in jobs) {
      final list = [...await ContactCache.load(j.jobId), ...j.contacts];
      for (final c in list) {
        if (c.name.trim().isEmpty || c.name == 'Waiting for their info') continue;
        final k = c.mergeKey;
        if (k == myKey) continue;
        final m = byKey.putIfAbsent(k, () => _Merged(c));
        // Prefer an app user's own card over a hand-typed one.
        if (m.contact.manual && !c.manual) m.contact = c;
        if (!m.jobs.any((x) => x.jobId == j.jobId)) m.jobs.add(j);
      }
    }
    if (!mounted) return;
    setState(() {
      _jobs = jobs;
      _people = byKey.values.toList();
      _mode = mode;
      _loading = false;
    });
  }

  List<BookEntry> get _entries {
    final q = _search.text;
    return [
      for (final m in _people)
        if ((_jobFilter == null || m.jobs.any((j) => j.jobId == _jobFilter)) &&
            (_role == 'all' || m.contact.role == _role) &&
            m.contact.matches(q))
          BookEntry(m.contact, jobNames: [for (final j in m.jobs) j.name]),
    ];
  }

  Widget _chip(bool selected, String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          label: Text(label, style: const TextStyle(fontSize: 12)),
          selected: selected,
          onSelected: (_) => onTap(),
        ),
      );

  Future<void> _open(BookEntry e, List<BookEntry> order) async {
    await Navigator.of(context).push<String>(bookPageRoute(
      ContactPagesScreen(
        order: order,
        start: order.indexOf(e).clamp(0, order.length - 1),
        canEdit: (_) => false, // edit inside the job
        everyone: [for (final m in _people) BookEntry(m.contact)],
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    JobInfo? filteredJob;
    for (final j in _jobs) {
      if (j.jobId == _jobFilter) filteredJob = j;
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('All Contacts'),
        actions: [homeButton(context)],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : GestureDetector(
              onTap: () => FocusScope.of(context).unfocus(),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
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
                        _chip(_jobFilter == null, 'All jobs',
                            () => setState(() => _jobFilter = null)),
                        for (final j in _jobs)
                          _chip(_jobFilter == j.jobId, j.name,
                              () => setState(() => _jobFilter = j.jobId)),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 42,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                      children: [
                        _chip(_role == 'all', 'Everyone',
                            () => setState(() => _role = 'all')),
                        _chip(_role == 'gc', 'Administrator',
                            () => setState(() => _role = 'gc')),
                        _chip(_role == 'super', 'Director',
                            () => setState(() => _role = 'super')),
                        _chip(_role == 'gf', 'Department Head',
                            () => setState(() => _role = 'gf')),
                        _chip(_role == 'sub', 'Team',
                            () => setState(() => _role = 'sub')),
                        _chip(_role == 'other', 'Other',
                            () => setState(() => _role = 'other')),
                      ],
                    ),
                  ),
                  if (filteredJob != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () async {
                            await Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) =>
                                  JobContactsScreen(job: filteredJob!),
                            ));
                            _load();
                          },
                          icon: const Icon(Icons.open_in_new,
                              size: 16, color: kGold),
                          label: Text('Open ${filteredJob.name} contacts',
                              style: const TextStyle(color: kGold)),
                        ),
                      ),
                    ),
                  Expanded(
                    child: ContactBooklet(
                      entries: _entries,
                      mode: _mode,
                      onOpen: _open,
                      onRefresh: _load,
                      emptyText: _people.isEmpty
                          ? 'No contacts yet.\nOpen a job to load its team.'
                          : 'No matches.',
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
