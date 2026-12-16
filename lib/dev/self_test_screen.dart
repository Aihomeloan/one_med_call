import 'package:material_ui/material_ui.dart';
import '../config/app_config.dart';
import '../core/crew_crypto.dart';
import '../core/invite_code.dart';
import '../core/key_store.dart';
import '../core/relay_client.dart';

/// Debug only: proves the security core works on this phone against the
/// live relay. Creates a temporary job and deletes it at the end.
class SelfTestScreen extends StatefulWidget {
  const SelfTestScreen({super.key});

  @override
  State<SelfTestScreen> createState() => _SelfTestScreenState();
}

class _SelfTestScreenState extends State<SelfTestScreen> {
  final List<String> _lines = [];
  bool _running = false;

  void _ok(bool pass, String msg) {
    if (!mounted) return;
    setState(() => _lines.add('${pass ? 'PASS' : 'FAIL'}  $msg'));
  }

  Future<void> _run() async {
    setState(() {
      _lines.clear();
      _running = true;
    });
    String? gcToken;
    String? jobId;
    try {
      if (!AppConfig.isConfigured) {
        _ok(false, 'APP_SECRET missing — run with --dart-define-from-file=dart_defines.json');
        return;
      }

      // 1. Locking
      final k1 = CrewCrypto.newJobKey();
      const text = 'Drywall starts 2nd floor Monday';
      final blob = await CrewCrypto.seal(text, k1, 1);
      _ok(!blob.contains('Drywall'), 'Update is unreadable once locked');
      _ok(await CrewCrypto.open(blob, k1) == text, 'Unlocks with the right key');
      var wrongFails = false;
      try {
        await CrewCrypto.open(blob, CrewCrypto.newJobKey());
      } catch (_) {
        wrongFails = true;
      }
      _ok(wrongFails, 'Wrong key cannot unlock it');

      // 2. GC creates a job
      final gcId = await CrewCrypto.newIdentity();
      final gc = await const RelayClient().post('/job/create', {
        'seatLimit': 2,
        'pubkey': gcId.pubB64,
        'profile': await CrewCrypto.seal(
            '{"name":"Test GC","title":"Superintendent"}', k1, 1),
      });
      gcToken = gc['token'] as String;
      jobId = gc['jobId'] as String;
      final gcApi = RelayClient(gcToken);
      _ok(gc['role'] == 'gc', 'GC created a job on the relay');

      // 3. Keychain
      await KeyStore.save(JobCreds(
        jobId: jobId,
        memberId: gc['memberId'] as String,
        token: gcToken,
        role: 'gc',
        seed: gcId.seed,
        keys: {1: k1},
      ));
      final back = await KeyStore.load(jobId);
      _ok(back != null &&
              back.token == gcToken &&
              CrewCrypto.sameBytes(back.keys[1]!, k1),
          'Keys saved in the phone Keychain');

      // 4. One-time code
      final code = InviteCode.generate();
      final typed = InviteCode.parse(code.display.toLowerCase())!;
      _ok(typed.lookupId == code.lookupId && typed.secret == code.secret,
          'Code ${code.display} reads back right');
      await gcApi.post('/invite/create', {
        'lookupId': code.lookupId,
        'secretHash': await CrewCrypto.sha256Hex(code.secret),
        'role': 'sub',
        'slot': await CrewCrypto.seal(
            '{"trade":"Electrical","title":"Foreman"}', k1, 1),
        'wrappedKey':
            await CrewCrypto.wrapForInvite(k1, code.secret, code.lookupId),
        'epoch': 1,
      });
      _ok(true, 'GC made a one-time code');

      // 5. Foreman joins
      final subId = await CrewCrypto.newIdentity();
      Future<Map<String, dynamic>> redeem(InviteCode c, String pub) async =>
          const RelayClient().post('/invite/redeem', {
            'lookupId': c.lookupId,
            'secretHash': await CrewCrypto.sha256Hex(c.secret),
            'pubkey': pub,
          });
      final sub = await redeem(typed, subId.pubB64);
      final subKey = await CrewCrypto.unwrapInvite(
          sub['wrappedKey'] as String, typed.secret, typed.lookupId);
      _ok(CrewCrypto.sameBytes(subKey, k1), 'Foreman joined and unlocked the job');
      final slot = await CrewCrypto.open(sub['slot'] as String, subKey);
      _ok(slot.contains('Electrical'), 'Foreman sees their spot: Electrical');
      var usedTwice = false;
      try {
        await redeem(typed, (await CrewCrypto.newIdentity()).pubB64);
      } on RelayException catch (_) {
        usedTwice = true;
      }
      _ok(usedTwice, 'Same code cannot be used twice');

      // 6. All Trades Update
      const note = 'ALL TRADES: Concrete pour Friday 6am, east lot closed';
      await gcApi.post('/msg/send',
          {'epoch': 1, 'body': await CrewCrypto.seal(note, k1, 1)});
      final subApi = RelayClient(sub['token'] as String);
      final feed = await subApi.get('/msg/since?after=0');
      final relayCopy =
          ((feed['messages'] as List).first as Map<String, dynamic>)['body']
              as String;
      _ok(!relayCopy.contains('Concrete'), 'Relay only holds a locked copy');
      _ok(await CrewCrypto.open(relayCopy, subKey) == note,
          'Foreman reads the All Trades Update');

      // 7. Replace
      final rm = await gcApi.post('/member/remove', {'memberId': sub['memberId']});
      final rot = await gcApi.post('/key/rotate', {'grants': []});
      final k2 = CrewCrypto.newJobKey();
      _ok(rot['epoch'] == 2, 'Old foreman removed, job re-locked');
      var cutOff = false;
      try {
        await subApi.get('/msg/since?after=0');
      } on RelayException catch (e) {
        cutOff = e.status == 401;
      }
      _ok(cutOff, 'Removed foreman gets nothing new');

      // GC re-locks the same spot with the new key, then makes a new code.
      final oldSlot = await CrewCrypto.open(rm['slot'] as String, k1);
      final code2 = InviteCode.generate();
      await gcApi.post('/invite/create', {
        'lookupId': code2.lookupId,
        'secretHash': await CrewCrypto.sha256Hex(code2.secret),
        'role': 'sub',
        'slot': await CrewCrypto.seal(oldSlot, k2, 2),
        'wrappedKey':
            await CrewCrypto.wrapForInvite(k2, code2.secret, code2.lookupId),
        'epoch': 2,
      });
      final newId = await CrewCrypto.newIdentity();
      final sub2 = await redeem(code2, newId.pubB64);
      final sub2Key = await CrewCrypto.unwrapInvite(
          sub2['wrappedKey'] as String, code2.secret, code2.lookupId);
      _ok(CrewCrypto.sameBytes(sub2Key, k2) && !CrewCrypto.sameBytes(sub2Key, k1),
          'Replacement has the new key only');
      final slot2 = await CrewCrypto.open(sub2['slot'] as String, sub2Key);
      _ok(slot2.contains('Electrical'), 'Replacement lands in the Electrical spot');

      // 8. Key locked to one phone
      final wrapped = await CrewCrypto.wrapForMember(k2, newId.pubB64);
      final unwrapped = await CrewCrypto.unwrapForMe(wrapped, newId.seed);
      _ok(CrewCrypto.sameBytes(unwrapped, k2), 'Key can be locked to one phone');
      var otherFails = false;
      try {
        await CrewCrypto.unwrapForMe(wrapped, subId.seed);
      } catch (_) {
        otherFails = true;
      }
      _ok(otherFails, 'Another phone cannot open it');
    } catch (e) {
      _ok(false, 'Stopped: $e');
    } finally {
      if (gcToken != null) {
        try {
          await RelayClient(gcToken).post('/job/delete', {});
          _ok(true, 'Test job deleted from the relay');
        } catch (_) {}
      }
      if (jobId != null) await KeyStore.remove(jobId);
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fails = _lines.where((l) => l.startsWith('FAIL')).length;
    return Scaffold(
      appBar: AppBar(title: const Text('Security self-test')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _running ? null : _run,
                child: Text(_running ? 'Running…' : 'Run self-test'),
              ),
            ),
          ),
          if (_lines.isNotEmpty && !_running)
            Text(
              fails == 0 ? 'ALL PASSED (${_lines.length})' : '$fails FAILED',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: fails == 0 ? Colors.greenAccent : Colors.redAccent,
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final l in _lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      l,
                      style: TextStyle(
                        fontSize: 13,
                        color: l.startsWith('PASS')
                            ? Colors.greenAccent
                            : Colors.redAccent,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
