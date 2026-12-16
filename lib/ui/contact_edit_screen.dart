import 'package:material_ui/material_ui.dart';
import '../data/contacts.dart';
import 'brand.dart';

/// Result of the edit screen: a saved contact, or a delete.
class ContactEditResult {
  final CrewContact? saved;
  final bool deleted;
  const ContactEditResult.saved(CrewContact c)
      : saved = c,
        deleted = false;
  const ContactEditResult.deleted()
      : saved = null,
        deleted = true;
}

const kOtherTitles = [
  'Building Inspector', 'Fire Marshal', "Owner's Rep", 'Architect',
  'Engineer', 'Supplier', 'Property Manager', 'Director',
  'Project Manager', 'Safety',
];

/// Add or edit someone who isn't on the app (inspector, owner's rep,
/// supplier...). Shared with everyone on the job.
class ContactEditScreen extends StatefulWidget {
  final CrewContact? existing;
  final List<String> jobTrades;
  /// Subs this person could work under (for contract staff).
  final List<CrewContact> worksUnderChoices;
  const ContactEditScreen({
    super.key,
    this.existing,
    this.jobTrades = const [],
    this.worksUnderChoices = const [],
  });

  /// "Acme Staffing (Physical Therapy)" or "Mike Roberts (Radiology)".
  static String bossLabel(CrewContact b) {
    final who = b.company.trim().isNotEmpty ? b.company.trim() : b.displayName;
    return b.trade.trim().isEmpty ? who : '$who (${b.trade.trim()})';
  }

  @override
  State<ContactEditScreen> createState() => _ContactEditScreenState();
}

class _ContactEditScreenState extends State<ContactEditScreen> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _title = TextEditingController(text: widget.existing?.title ?? '');
  late final _company =
      TextEditingController(text: widget.existing?.company ?? '');
  late final _trade = TextEditingController(text: widget.existing?.trade ?? '');
  late final _phone = TextEditingController(text: widget.existing?.phone ?? '');
  late final _email = TextEditingController(text: widget.existing?.email ?? '');
  late final _nick =
      TextEditingController(text: widget.existing?.nickname ?? '');
  late String _boss = widget.existing?.worksUnderId ?? '';

  @override
  void dispose() {
    for (final c in [_name, _title, _company, _trade, _phone, _email, _nick]) {
      c.dispose();
    }
    super.dispose();
  }

  CrewContact? get _bossContact {
    for (final b in widget.worksUnderChoices) {
      if (b.id == _boss) return b;
    }
    return null;
  }

  /// Editing someone who's on the app (Administrator/GF fixing their card).
  bool get _appUser => widget.existing != null && !widget.existing!.manual;

  void _save() {
    if (_name.text.trim().isEmpty) {
      toast(context, 'Add a name.');
      return;
    }
    final phone = _phone.text.trim();
    final email = _email.text.trim();
    if (phone.isEmpty && email.isEmpty) {
      toast(context, 'Add a phone number or email.');
      return;
    }
    if (email.isNotEmpty &&
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      toast(context, 'That email doesn\'t look right.');
      return;
    }
    final c = CrewContact(
      id: widget.existing?.id ?? CrewContact.newManualId(),
      role: _appUser ? widget.existing!.role : 'other',
      name: _name.text.trim(),
      title: _title.text.trim(),
      company: _company.text.trim(),
      trade: _trade.text.trim(),
      phone: phone,
      email: email,
      manual: !_appUser,
      nickname: _nick.text.trim(),
      worksUnderId: _bossContact?.id ?? '',
      worksUnderName: _bossContact == null
          ? ''
          : ContactEditScreen.bossLabel(_bossContact!),
    );
    Navigator.of(context).pop(ContactEditResult.saved(c));
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('Delete this contact?'),
        content: const Text('It comes off this job\'s list for everyone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dc).pop(false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(dc).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      Navigator.of(context).pop(const ContactEditResult.deleted());
    }
  }

  Widget _field(TextEditingController c, String label,
          {TextInputType? type}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          keyboardType: type,
          textCapitalization:
              type == null ? TextCapitalization.words : TextCapitalization.none,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit contact' : 'Add contact'),
        actions: [
          if (editing && !_appUser)
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              onPressed: _delete,
            ),
        ],
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Text(
              _appUser
                  ? 'Fix their phone, email, title or role. Everyone on this '
                      'job sees the change. If they update their own profile '
                      'later, their newer info takes over.'
                  : 'For people who aren\'t on the app, like the inspector, '
                      'owner\'s rep or a supplier. Everyone on this job will '
                      'see them.',
              style: const TextStyle(
                  color: Colors.white54, fontSize: 13, height: 1.4),
            ),
            sectionLabel('Who'),
            _field(_name, 'Name (first and last)'),
            _field(_nick, 'Nickname (optional)'),
            _field(_title, 'Title'),
            if (!_appUser)
            Wrap(
              spacing: 6,
              runSpacing: -6,
              children: [
                for (final t in kOtherTitles)
                  ActionChip(
                    label: Text(t, style: const TextStyle(fontSize: 11)),
                    onPressed: () => setState(() => _title.text = t),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _field(_company, 'Company (optional)'),
            _field(_trade, 'Role (optional)'),
            if (widget.jobTrades.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: -6,
                children: [
                  for (final t in widget.jobTrades)
                    ActionChip(
                      label: Text(t, style: const TextStyle(fontSize: 11)),
                      onPressed: () => setState(() => _trade.text = t),
                    ),
                ],
              ),
            if (widget.worksUnderChoices.isNotEmpty) ...[
              sectionLabel('Works under (optional)'),
              const Text(
                'For people who work for one of the outside companies on this team, like a '
                'contract therapist working for a staffing agency. They don\'t need a seat.',
                style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('Nobody', style: TextStyle(fontSize: 12)),
                    selected: _bossContact == null,
                    onSelected: (_) => setState(() => _boss = ''),
                  ),
                  for (final b in widget.worksUnderChoices)
                    if (b.id != widget.existing?.id)
                      ChoiceChip(
                        label: Text(ContactEditScreen.bossLabel(b),
                            style: const TextStyle(fontSize: 12)),
                        selected: _boss == b.id,
                        onSelected: (_) => setState(() => _boss = b.id),
                      ),
                ],
              ),
            ],
            sectionLabel('Contact'),
            _field(_phone, 'Phone', type: TextInputType.phone),
            _field(_email, 'Email', type: TextInputType.emailAddress),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _save,
              style: FilledButton.styleFrom(
                backgroundColor: kGold,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
