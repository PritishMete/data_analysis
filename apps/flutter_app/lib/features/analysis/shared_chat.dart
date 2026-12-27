import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/auth/authenticated_http.dart';
import '../../core/auth/supabase_auth_service.dart';
import '../../core/config/backend_origin.dart';
import '../../core/security/outbound_privacy_guard.dart';
import '../neural_chat/chat_glass_surface.dart';

typedef ChatCall = Future<Map<String, dynamic>> Function(Map<String, dynamic>);

String _scope() => jsonEncode([
  InsightFlowSupabaseAuthService.currentSupabaseUser?.id,
  insightFlowWorkspaceId,
]);

Widget sharedChatForSession() {
  final scope = _scope();
  return SharedChat(
    key: ValueKey(scope),
    active: () => scope == _scope(),
    call: (body) async {
      final headers = await authHeaders();
      if (scope != _scope()) throw StateError('Session changed');
      OutboundPrivacyGuard.validateMetadataOnlyPayload(body);
      final reply = await http
          .post(
            Uri.parse('$insightFlowBackendOrigin/v2/shared-chat'),
            headers: {...headers, 'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 30));
      if (scope != _scope() || reply.statusCode != 200)
        throw StateError('Chat request failed');
      return jsonDecode(utf8.decode(reply.bodyBytes)) as Map<String, dynamic>;
    },
  );
}

String _id() {
  final random = Random.secure();
  final s = List.generate(16, (_) => random.nextInt(256));
  s[6] = (s[6] & 15) | 64;
  s[8] = (s[8] & 63) | 128;
  final hex = s.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

class SharedChat extends StatefulWidget {
  const SharedChat({super.key, required this.call, this.active});
  final ChatCall call;
  final bool Function()? active;
  @override
  State<SharedChat> createState() => _SharedChatState();
}

class _SharedChatState extends State<SharedChat> {
  final input = TextEditingController(), proof = TextEditingController();
  Map<String, dynamic>? data, retry;
  bool busy = false;
  String? challenge;
  @override
  void initState() {
    super.initState();
    request({'action': 'open'});
  }

  @override
  void dispose() {
    input.dispose();
    proof.dispose();
    super.dispose();
  }

  Future<void> request(Map<String, dynamic> body) async {
    if (busy || widget.active?.call() == false) return;
    setState(() {
      busy = true;
      retry = null;
    });
    try {
      final result = await widget.call(body);
      if (!mounted || widget.active?.call() == false) return;
      setState(() {
        final previous = data?['conversation'];
        data = result;
        challenge = result['challenge'];
        if (body['action'] == 'open' && previous != result['conversation'])
          input.clear();
        if (body['action'] == 'switch' ||
            body['action'] == 'send' ||
            body['action'] == 'reset' ||
            body['action'] == 'new')
          input.clear();
        proof.clear();
      });
    } catch (_) {
      if (mounted)
        setState(() {
          retry = body;
          data = null;
        });
    } finally {
      if (mounted)
        setState(() {
          busy = false;
        });
    }
  }

  Future<void> act(String action) async {
    if (busy || data == null) return;
    final body = <String, dynamic>{
      'action': action,
      'conversation': data!['conversation'],
    };
    if (action.startsWith('switch:')) {
      body['action'] = 'switch';
      body['target'] = action.substring(7);
    }
    if (action == 'send') {
      if (input.text.trim().isEmpty) return;
      body.addAll({'message': input.text.trim(), 'request_id': _id()});
    }
    if (action == 'confirm') body['proof'] = proof.text.trim();
    if (['reset', 'new', 'unlink', 'confirm'].contains(action)) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            {
              'reset': 'Reset conversation?',
              'new': 'New conversation?',
              'unlink': 'Unlink Telegram?',
              'confirm': 'Share with Telegram?',
            }[action]!,
          ),
          content: Text(
            action == 'confirm'
                ? 'Only continue if you requested the code in your own Telegram. All retained Shared chat conversations will be readable there.'
                : action == 'new'
                ? 'Start an empty thread. Earlier conversations remain under Switch until their messages expire.'
                : action == 'unlink'
                ? 'Disconnect shared chat. Existing Telegram copies will remain.'
                : 'Discard the current shared history on both interfaces. Telegram copies will remain.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    await request(body);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.active?.call() == false)
      return const Center(child: Text('Reopen chat for this account.'));
    final messages = data?['messages'] as List? ?? [];
    final linked = data?['linked'] == true;
    return ChatGlassSurface(
      radius: 18,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    data == null
                        ? 'Shared chat'
                        : data?['relink_required'] == true
                        ? 'Reconnect Telegram'
                        : linked
                        ? 'Telegram connected'
                        : 'Telegram disconnected',
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh history',
                  onPressed: busy ? null : () => request({'action': 'open'}),
                  icon: const Icon(Icons.refresh),
                ),
                if (data != null)
                  PopupMenuButton<String>(
                    enabled: !busy,
                    onSelected: act,
                    itemBuilder: (_) => [
                      for (final id in (data?['threads'] as List? ?? []).skip(
                        1,
                      ))
                        PopupMenuItem<String>(
                          value: 'switch:$id',
                          child: Text(
                            'Switch · ${id.toString().substring(0, 8)}',
                          ),
                        ),
                      PopupMenuItem(
                        value: linked ? 'unlink' : 'challenge',
                        child: Text(
                          linked ? 'Unlink Telegram' : 'Link Telegram',
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'new',
                        child: Text('New conversation'),
                      ),
                      const PopupMenuItem(
                        value: 'reset',
                        child: Text('Reset conversation'),
                      ),
                    ],
                  ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            Expanded(
              child: retry != null
                  ? Center(
                      child: TextButton(
                        onPressed: () => request(retry!),
                        child: const Text('Request failed. Retry or refresh.'),
                      ),
                    )
                  : challenge != null
                  ? ListView(
                      children: [
                        const Text(
                          'Send this command to your private InsightFlow bot within five minutes. Never share codes.',
                        ),
                        SelectableText('/link $challenge'),
                        TextField(
                          controller: proof,
                          obscureText: true,
                          enableSuggestions: false,
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'Confirmation from Telegram',
                          ),
                        ),
                        TextButton(
                          onPressed: busy ? null : () => act('confirm'),
                          child: const Text('Confirm link'),
                        ),
                      ],
                    )
                  : messages.isEmpty
                  ? Center(
                      child: Text(
                        busy
                            ? 'Loading chat…'
                            : 'No messages yet. Start a conversation.',
                      ),
                    )
                  : ListView.builder(
                      reverse: true,
                      itemCount: messages.length,
                      itemBuilder: (_, i) {
                        final m = messages[messages.length - 1 - i];
                        final time = DateTime.parse(
                          m['timestamp'],
                        ).toLocal().toString().substring(0, 16);
                        return ListTile(
                          title: SelectableText(m['content']),
                          subtitle: Text(
                            "${m['role'] == 'assistant' ? 'AI' : 'You'} · ${m['source'] == 'web' ? 'Website' : 'Telegram'} · $time",
                          ),
                        );
                      },
                    ),
            ),
            if (data != null && challenge == null) ...[
              const Text(
                'General chat goes to NVIDIA. Use Ask Data for workbooks. Refresh for Telegram replies.',
                style: TextStyle(fontSize: 12),
              ),
              TextField(
                controller: input,
                enabled: !busy,
                maxLength: 2000,
                enableSuggestions: false,
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: 'Message the assistant',
                  suffixIcon: IconButton(
                    tooltip: 'Send shared message',
                    onPressed: busy ? null : () => act('send'),
                    icon: const Icon(Icons.send),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
