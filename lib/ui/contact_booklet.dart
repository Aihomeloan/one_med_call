import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:share_plus/share_plus.dart';
import '../data/contacts.dart';
import 'brand.dart';
import 'contact_tile.dart';

/// One person in the booklet, with the jobs they're on.
class BookEntry {
  final CrewContact c;
  final List<String> jobNames;
  final bool isMe;
  const BookEntry(this.c, {this.jobNames = const [], this.isMe = false});
}

enum BookMode { trade, name }

/// Remembers By Role / By Name between visits.
class BookModeStore {
  static const _s = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
  static Future<BookMode> load() async =>
      (await _s.read(key: 'crew_book_mode')) == 'name'
          ? BookMode.name
          : BookMode.trade;
  static Future<void> save(BookMode m) =>
      _s.write(key: 'crew_book_mode', value: m == BookMode.name ? 'name' : 'trade');
}

/// The By Role / By Name switch.
class BookModeToggle extends StatelessWidget {
  final BookMode mode;
  final ValueChanged<BookMode> onChanged;
  const BookModeToggle({super.key, required this.mode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<BookMode>(
      segments: const [
        ButtonSegment(
            value: BookMode.trade,
            icon: Icon(Icons.medical_services_outlined, size: 16),
            label: Text('By Role')),
        ButtonSegment(
            value: BookMode.name,
            icon: Icon(Icons.sort_by_alpha, size: 16),
            label: Text('By Name')),
      ],
      selected: {mode},
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: kGold,
        selectedForegroundColor: Colors.black,
        visualDensity: VisualDensity.compact,
      ),
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }
}

class _Row {
  final String? header; // section title
  final String letter; // A–Z, # or ★
  final BookEntry? entry;
  final bool indent; // sub-sub under their sub
  final bool alias; // nickname pointer in By Name
  const _Row.header(this.header, this.letter)
      : entry = null,
        indent = false,
        alias = false;
  const _Row.person(this.entry, this.letter,
      {this.indent = false, this.alias = false})
      : header = null;
}

const _letters = [
  '★', 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M',
  'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z', '#',
];

String _letterOf(String s) {
  final t = s.trim();
  if (t.isEmpty) return '#';
  final c = t[0].toUpperCase();
  return RegExp(r'[A-Z]').hasMatch(c) ? c : '#';
}

/// The contact booklet: gold section headers, A–Z tabs down the left side,
/// tap a name to open their page.
class ContactBooklet extends StatefulWidget {
  final List<BookEntry> entries;
  final BookMode mode;
  final String emptyText;
  final void Function(BookEntry entry, List<BookEntry> order) onOpen;
  final Future<void> Function()? onRefresh;
  final EdgeInsets padding;

  const ContactBooklet({
    super.key,
    required this.entries,
    required this.mode,
    required this.onOpen,
    this.emptyText = 'Nobody here yet.',
    this.onRefresh,
    this.padding = const EdgeInsets.fromLTRB(4, 8, 16, 100),
  });

  @override
  State<ContactBooklet> createState() => _ContactBookletState();
}

class _ContactBookletState extends State<ContactBooklet> {
  final _keys = <String, GlobalKey>{};
  String? _bubble;

  bool _isLead(CrewContact c) => isBossRole(c.role);

  int _byName(BookEntry a, BookEntry b) => a.c.sortKey.compareTo(b.c.sortKey);

  /// Rows in display order + the order pages flip in.
  (List<_Row>, List<BookEntry>) _build() {
    final rows = <_Row>[];
    final order = <BookEntry>[];
    final all = [...widget.entries];
    final leads = all.where((e) => _isLead(e.c)).toList()..sort(_byName);
    final rest = all.where((e) => !_isLead(e.c)).toList();

    void person(BookEntry e, String letter, {bool indent = false}) {
      rows.add(_Row.person(e, letter, indent: indent));
      order.add(e);
    }

    if (leads.isNotEmpty) {
      rows.add(const _Row.header('Job leads', '★'));
      for (final e in leads) {
        person(e, '★');
      }
    }

    if (widget.mode == BookMode.trade) {
      final ids = {for (final e in all) e.c.id};
      // Sub-subs whose boss is in the book go under that boss.
      final under = <String, List<BookEntry>>{};
      final top = <BookEntry>[];
      for (final e in rest) {
        final boss = e.c.worksUnderId;
        if (boss.isNotEmpty && ids.contains(boss) && boss != e.c.id) {
          under.putIfAbsent(boss, () => []).add(e);
        } else {
          top.add(e);
        }
      }
      for (final l in under.values) {
        l.sort(_byName);
      }
      final placed = <String>{for (final e in leads) e.c.id};

      // Everyone who works under [e], indented, as deep as it goes.
      List<BookEntry> crewOf(BookEntry e) {
        final out = <BookEntry>[];
        for (final s in under[e.c.id] ?? const <BookEntry>[]) {
          if (!placed.add(s.c.id)) continue;
          out.add(s);
          out.addAll(crewOf(s));
        }
        return out;
      }

      // Teams of the job leads show right under them.
      final leadRows = <_Row>[];
      final leadOrder = <BookEntry>[];
      for (final l in leads) {
        leadRows.add(_Row.person(l, '★'));
        leadOrder.add(l);
        for (final s in crewOf(l)) {
          leadRows.add(_Row.person(s, '★', indent: true));
          leadOrder.add(s);
        }
      }
      if (leads.isNotEmpty) {
        rows
          ..clear()
          ..add(const _Row.header('Job leads', '★'))
          ..addAll(leadRows);
        order
          ..clear()
          ..addAll(leadOrder);
      }

      final byTrade = <String, List<BookEntry>>{};
      final other = <BookEntry>[];
      void sortIn(BookEntry e) {
        final t = e.c.trade.trim();
        if (t.isEmpty) {
          other.add(e);
        } else {
          byTrade.putIfAbsent(t, () => []).add(e);
        }
      }

      for (final e in top) {
        sortIn(e);
      }
      // Anyone left over (e.g. two people marked as working under each
      // other) still shows up in their own role.
      final topIds = {for (final e in top) e.c.id};
      final crewIds = <String>{};
      void collect(String id) {
        for (final s in under[id] ?? const <BookEntry>[]) {
          if (crewIds.add(s.c.id)) collect(s.c.id);
        }
      }

      for (final id in [...topIds, ...leads.map((e) => e.c.id)]) {
        collect(id);
      }
      for (final e in rest) {
        if (!topIds.contains(e.c.id) && !crewIds.contains(e.c.id)) sortIn(e);
      }

      void section(String title, String letter, List<BookEntry> people) {
        rows.add(_Row.header(title, letter));
        people.sort(_byName);
        for (final e in people) {
          if (!placed.add(e.c.id)) continue;
          person(e, letter);
          for (final s in crewOf(e)) {
            person(s, letter, indent: true);
          }
        }
      }

      final trades = byTrade.keys.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      for (final t in trades) {
        section(t, _letterOf(t), byTrade[t]!);
      }
      if (other.isNotEmpty) section('Other', '#', other);
    } else {
      // By Name: real names, plus nickname pointers.
      final items = <(String key, BookEntry e, bool alias)>[
        for (final e in rest) (e.c.sortKey, e, false),
        for (final e in [...leads, ...rest])
          if (e.c.nickname.trim().isNotEmpty)
            (e.c.nickname.trim().toLowerCase(), e, true),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      String? current;
      for (final it in items) {
        final letter = _letterOf(it.$1);
        if (letter != current) {
          rows.add(_Row.header(letter, letter));
          current = letter;
        }
        if (it.$3) {
          rows.add(_Row.person(it.$2, letter, alias: true));
        } else {
          person(it.$2, letter);
        }
      }
    }
    return (rows, order);
  }

  void _jump(String letter, Set<String> present) {
    // Go to that letter, or the next one that has people.
    final start = _letters.indexOf(letter);
    for (var i = start; i < _letters.length; i++) {
      final k = _keys[_letters[i]];
      if (present.contains(_letters[i]) && k?.currentContext != null) {
        Scrollable.ensureVisible(k!.currentContext!,
            duration: const Duration(milliseconds: 120));
        break;
      }
    }
  }

  Widget _strip(Set<String> present) {
    return LayoutBuilder(builder: (context, box) {
      // Each letter is about 16px tall; when there's room the column sits
      // centered, otherwise it's shrunk to fit the whole height.
      final content = math.min(box.maxHeight, _letters.length * 16.0);
      final top = (box.maxHeight - content) / 2;
      void pick(double dy) {
        final i = ((dy - top) / content * _letters.length)
            .floor()
            .clamp(0, _letters.length - 1);
        final l = _letters[i];
        if (_bubble != l) setState(() => _bubble = l);
        _jump(l, present);
      }

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => pick(d.localPosition.dy),
        onTapUp: (_) => setState(() => _bubble = null),
        onVerticalDragUpdate: (d) => pick(d.localPosition.dy),
        onVerticalDragEnd: (_) => setState(() => _bubble = null),
        child: SizedBox(
          width: 26,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final l in _letters)
                Text(
                  l,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: present.contains(l) ? kGold : Colors.white24,
                    height: 1.45,
                  ),
                ),
            ],
          ),
          ),
        ),
      );
    });
  }

  Widget _header(String title, String letter, Key? key) => Padding(
        key: key,
        padding: const EdgeInsets.fromLTRB(8, 18, 0, 6),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: kGold,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(letter == '★' ? '★' : letter,
                  style: const TextStyle(
                      color: Colors.black, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(title.toUpperCase(),
                  style: const TextStyle(
                      color: kGold,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2)),
            ),
          ],
        ),
      );

  Widget _person(_Row r, List<BookEntry> order, Key? key) {
    final e = r.entry!;
    final c = e.c;
    if (r.alias) {
      return InkWell(
        key: key,
        onTap: () => widget.onOpen(e, order),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(46, 8, 8, 8),
          child: Text('"${c.nickname}"  →  ${c.name}',
              style: const TextStyle(
                  color: Colors.white54, fontStyle: FontStyle.italic)),
        ),
      );
    }
    final sub = <String>[
      if (c.title.isNotEmpty) c.title,
      if (widget.mode == BookMode.name && c.trade.isNotEmpty) c.trade,
      if (c.company.isNotEmpty) c.company,
      if (r.indent || widget.mode == BookMode.name)
        if (c.worksUnderName.isNotEmpty) 'works under ${c.worksUnderName}',
    ].join(' · ');
    return Padding(
      key: key,
      padding: EdgeInsets.only(left: r.indent ? 28 : 0, bottom: 6),
      child: Material(
        color: kPanel,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => widget.onOpen(e, order),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
            child: Row(
              children: [
                if (r.indent)
                  const Padding(
                    padding: EdgeInsets.only(right: 6),
                    child: Icon(Icons.subdirectory_arrow_right,
                        size: 18, color: Colors.white38),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.isMe ? '${c.displayName} (you)' : c.displayName,
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      if (sub.isNotEmpty)
                        Text(sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: widget.mode == BookMode.name
                                    ? Colors.white60
                                    : Colors.white54,
                                fontSize: 12)),
                    ],
                  ),
                ),
                if (c.role != 'sub') pill(roleShort(c.role),
                    color: c.role == 'other' ? Colors.white54 : kGold),
                if (!e.isMe && c.hasPhone)
                  IconButton(
                    tooltip: 'Call',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.call, color: kGold, size: 20),
                    onPressed: () => ContactActions.call(context, c),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (rows, order) = _build();
    if (rows.isEmpty) {
      return RefreshIndicator(
        onRefresh: widget.onRefresh ?? () async {},
        child: ListView(children: [
          const SizedBox(height: 100),
          Text(widget.emptyText,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white38, height: 1.5)),
        ]),
      );
    }
    final present = {for (final r in rows) r.letter};
    final firstOf = <String>{};
    final children = <Widget>[];
    for (final r in rows) {
      Key? key;
      if (firstOf.add(r.letter)) {
        key = _keys.putIfAbsent(r.letter, () => GlobalKey());
      }
      children.add(r.header != null
          ? _header(r.header!, r.letter, key)
          : _person(r, order, key));
    }
    final list = SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: widget.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
    return Stack(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: _strip(present),
            ),
            Expanded(
              child: widget.onRefresh == null
                  ? list
                  : RefreshIndicator(onRefresh: widget.onRefresh!, child: list),
            ),
          ],
        ),
        if (_bubble != null)
          IgnorePointer(
            child: Center(
              child: Container(
                width: 90,
                height: 90,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.85),
                  border: Border.all(color: kGold, width: 2),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(_bubble!,
                    style: const TextStyle(
                        color: kGold, fontSize: 44, fontWeight: FontWeight.bold)),
              ),
            ),
          ),
      ],
    );
  }
}

// ── Opening a contact like a page ───────────────────────────────────────

/// A route that swings the page open from the left, like a booklet.
Route<T> bookPageRoute<T>(Widget page) => PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 450),
      reverseTransitionDuration: const Duration(milliseconds: 350),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, anim, _, child) {
        final t = Curves.easeOutCubic.transform(anim.value);
        return Transform(
          alignment: Alignment.centerLeft,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY((1 - t) * -math.pi / 2.2),
          child: Opacity(opacity: t.clamp(0.0, 1.0), child: child),
        );
      },
    );

/// Swipe through contact pages. Pops with the contact id when Edit is tapped.
class ContactPagesScreen extends StatefulWidget {
  final List<BookEntry> order;
  final int start;
  final bool Function(BookEntry e) canEdit;
  final List<BookEntry> everyone; // to list who works under someone

  const ContactPagesScreen({
    super.key,
    required this.order,
    required this.start,
    required this.canEdit,
    this.everyone = const [],
  });

  @override
  State<ContactPagesScreen> createState() => _ContactPagesScreenState();
}

class _ContactPagesScreenState extends State<ContactPagesScreen> {
  late final _pc = PageController(initialPage: widget.start);
  late int _i = widget.start;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  Future<void> _share(BuildContext context, CrewContact c) async {
    final lines = [
      c.displayName,
      if (c.subtitle.isNotEmpty) c.subtitle,
      if (c.phone.isNotEmpty) c.phone,
      if (c.email.isNotEmpty) c.email,
    ].join('\n');
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(ShareParams(
      text: lines,
      subject: c.displayName,
      sharePositionOrigin:
          box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
  }

  Widget _bigBtn(IconData icon, String label, VoidCallback? onTap) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Material(
            color: onTap == null ? kLine : kGold,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Column(
                  children: [
                    Icon(icon,
                        color: onTap == null ? Colors.white24 : Colors.black),
                    const SizedBox(height: 4),
                    Text(label,
                        style: TextStyle(
                            color: onTap == null ? Colors.white24 : Colors.black,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  Widget _page(BookEntry e) {
    final c = e.c;
    final crew = [
      for (final x in widget.everyone)
        if (x.c.worksUnderId == c.id && x.c.id != c.id) x
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      child: Container(
        decoration: BoxDecoration(
          // Gold spine down the left edge, like a booklet page.
          gradient: const LinearGradient(
            colors: [kGold, kGold, kPanel, kPanel],
            stops: [0, 0.02, 0.02, 1],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: kGold.withValues(alpha: 0.4)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 20, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                pill(roleLabel(c.role),
                    color: c.role == 'other' ? Colors.white54 : kGold),
                const Spacer(),
                if (c.trade.isNotEmpty)
                  Text(c.trade.toUpperCase(),
                      style: const TextStyle(
                          color: kGold,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2,
                          fontSize: 12)),
              ],
            ),
            const SizedBox(height: 16),
            Text(c.name.isEmpty ? 'No name yet' : c.name,
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
            if (c.nickname.isNotEmpty)
              Text('"${c.nickname}"',
                  style: const TextStyle(
                      color: kGold, fontSize: 18, fontStyle: FontStyle.italic)),
            const SizedBox(height: 8),
            if (c.title.isNotEmpty)
              Text(c.title, style: const TextStyle(fontSize: 16)),
            if (c.company.isNotEmpty)
              Text(c.company,
                  style: const TextStyle(color: Colors.white70, fontSize: 15)),
            if (c.worksUnderName.isNotEmpty) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.subdirectory_arrow_right,
                      size: 16, color: Colors.white54),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text('Works under ${c.worksUnderName}',
                        style: const TextStyle(color: Colors.white70)),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 22),
            if (!e.isMe)
              Row(
                children: [
                  _bigBtn(Icons.call, 'Call',
                      c.hasPhone ? () => ContactActions.call(context, c) : null),
                  _bigBtn(Icons.sms_outlined, 'Text',
                      c.hasPhone ? () => ContactActions.text(context, c) : null),
                  _bigBtn(Icons.email_outlined, 'Email',
                      c.hasEmail ? () => ContactActions.email(context, c) : null),
                ],
              ),
            const SizedBox(height: 18),
            if (c.phone.isNotEmpty) _line(Icons.phone, c.phone),
            if (c.email.isNotEmpty) _line(Icons.alternate_email, c.email),
            if (_editorName(c) != null)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 6),
                child: Text('✏️ Info updated by ${_editorName(c)}',
                    style: const TextStyle(color: Colors.white38, fontSize: 12)),
              ),
            if (crew.isNotEmpty) ...[
              sectionLabel('Their team (${crew.length})'),
              for (final x in crew)
                _line(Icons.person_outline,
                    '${x.c.displayName}${x.c.trade.isEmpty ? '' : ' · ${x.c.trade}'}'),
            ],
            if (e.jobNames.isNotEmpty) ...[
              sectionLabel('On these jobs'),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final n in e.jobNames)
                    pill(n, color: Colors.white70, icon: Icons.apartment),
                ],
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Builder(
                  builder: (bc) => OutlinedButton.icon(
                    onPressed: () => _share(bc, c),
                    icon: const Icon(Icons.ios_share, size: 18),
                    label: const Text('Share'),
                  ),
                ),
                const SizedBox(width: 10),
                if (widget.canEdit(e))
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).pop(c.id),
                    icon: const Icon(Icons.edit, size: 18),
                    label: Text(e.isMe ? 'Edit my info' : 'Edit'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Who last changed this card, when it wasn't the person themselves.
  String? _editorName(CrewContact c) {
    final by = c.editedBy;
    if (by.isEmpty || by == c.id || c.manual) return null;
    for (final x in widget.everyone) {
      if (x.c.id == by) return x.c.displayName;
    }
    return 'their lead';
  }

  Widget _line(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Icon(icon, size: 18, color: Colors.white54),
            const SizedBox(width: 10),
            Expanded(child: SelectableText(text)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${_i + 1} of ${widget.order.length}',
            style: const TextStyle(fontSize: 15, color: Colors.white54)),
        actions: [homeButton(context)],
      ),
      body: PageView.builder(
        controller: _pc,
        itemCount: widget.order.length,
        onPageChanged: (i) => setState(() => _i = i),
        itemBuilder: (_, i) => _page(widget.order[i]),
      ),
    );
  }
}
