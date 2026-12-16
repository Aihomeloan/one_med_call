import 'package:material_ui/material_ui.dart';
import '../data/profile.dart';
import '../data/trades.dart';
import '../services/crew_service.dart';
import 'brand.dart';
import 'delete_info_screen.dart';
import 'how_to_screen.dart';
import 'trade_picker_screen.dart';

class ProfileScreen extends StatefulWidget {
  final CrewRole role;
  final Profile? existing;
  final bool firstRun;

  const ProfileScreen({
    super.key,
    required this.role,
    this.existing,
    this.firstRun = false,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final TextEditingController _name;
  late final TextEditingController _title;
  late final TextEditingController _company;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _nick;
  late String _trade;
  late CrewRole _role;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _role = e?.role ?? widget.role;
    _name = TextEditingController(text: e?.name ?? '');
    _title = TextEditingController(text: e?.title ?? _role.defaultTitle);
    _company = TextEditingController(text: e?.company ?? '');
    _phone = TextEditingController(text: e?.phone ?? '');
    _email = TextEditingController(text: e?.email ?? '');
    _nick = TextEditingController(text: e?.nickname ?? '');
    _trade = e?.trade ?? (_role == CrewRole.gc ? 'Administrator' : '');
  }

  @override
  void dispose() {
    for (final c in [_name, _title, _company, _phone, _email, _nick]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickTrade() async {
    final picked = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(
        builder: (_) => TradePickerScreen(
          initial: _trade.isEmpty ? const [] : [_trade],
          single: true,
          title: 'Your role',
        ),
      ),
    );
    if (picked != null && picked.isNotEmpty) setState(() => _trade = picked.first);
  }

  String? _problem() {
    if (_name.text.trim().isEmpty) return 'Add your name.';
    if (_title.text.trim().isEmpty) return 'Add your title.';
    if (_phone.text.trim().length < 7) return 'Add a phone number.';
    final email = _email.text.trim();
    if (email.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return 'That email doesn\'t look right.';
    }
    return null;
  }

  Future<void> _save() async {
    final p = _problem();
    if (p != null) {
      toast(context, p);
      return;
    }
    setState(() => _saving = true);
    final profile = Profile(
      role: _role,
      name: _name.text.trim(),
      title: _title.text.trim(),
      company: _company.text.trim(),
      trade: _trade.trim(),
      phone: _phone.text.trim(),
      email: _email.text.trim(),
      nickname: _nick.text.trim(),
    );
    await ProfileStore.save(profile);
    // Update your card on every job you're on (locked end-to-end).
    if (!widget.firstRun) {
      CrewService.pushMyProfileEverywhere().catchError((_) {});
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (widget.firstRun) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
            builder: (_) => HowToScreen(role: _role, firstRun: true)),
        (_) => false,
      );
    } else {
      Navigator.of(context).pop(profile);
    }
  }

  Widget _field(TextEditingController c, String label,
      {TextInputType? type, String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        keyboardType: type,
        textCapitalization: type == null
            ? TextCapitalization.words
            : TextCapitalization.none,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.firstRun ? 'Your profile' : 'Edit profile'),
        actions: [if (!widget.firstRun) homeButton(context)],
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            sectionLabel('Your position'),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final r in CrewRole.values)
                  ChoiceChip(
                    label: Text(r.short),
                    selected: _role == r,
                    onSelected: (_) => setState(() {
                      final t = _title.text.trim();
                      if (t.isEmpty || t == _role.defaultTitle) {
                        _title.text = r.defaultTitle;
                      }
                      _role = r;
                    }),
                  ),
              ],
            ),
            sectionLabel('About you'),
            _field(_name, 'Name (first and last)'),
            _field(_nick, 'Nickname (optional)',
                hint: 'What the team calls you, like "Tank"'),
            _field(_title, 'Title'),
            Wrap(
              spacing: 6,
              runSpacing: -6,
              children: [
                for (final t in kTitleSuggestions)
                  ActionChip(
                    label: Text(t, style: const TextStyle(fontSize: 11)),
                    onPressed: () => setState(() => _title.text = t),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _field(_company, 'Company'),
            InkWell(
              onTap: _pickTrade,
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Role (you can pick it when you join a job)',
                  border: OutlineInputBorder(),
                  suffixIcon: Icon(Icons.chevron_right),
                ),
                child: Text(_trade.isEmpty ? 'Tap to pick' : _trade,
                    style: TextStyle(
                        color: _trade.isEmpty ? Colors.white38 : Colors.white)),
              ),
            ),
            sectionLabel('Contact'),
            _field(_phone, 'Phone', type: TextInputType.phone),
            _field(_email, 'Email (optional)', type: TextInputType.emailAddress),
            const Text(
              'Shared only with the teams on your jobs, and locked end-to-end. '
              'Never sold, never used for ads. Your role on each job is set by '
              'the code you join with, so you can be Administrator on one job and a '
              'team lead on another.',
              style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: kGold,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: Text(widget.firstRun ? 'Continue' : 'Save'),
            ),
            if (!widget.firstRun) ...[
              const SizedBox(height: 28),
              Center(
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const DeleteInfoScreen())),
                  icon: const Icon(Icons.delete_forever_outlined,
                      color: Colors.redAccent),
                  label: const Text('Delete my info',
                      style: TextStyle(color: Colors.redAccent)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
