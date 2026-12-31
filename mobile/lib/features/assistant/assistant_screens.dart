import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/assistant/ai_context.dart';
import '../../core/assistant/ai_provider.dart';
import '../../core/assistant/local_answers.dart';
import '../../core/db/local_store.dart';
import '../../core/domain/insights.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/markdown_view.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';

final assistantRoutes = <RouteBase>[
  GoRoute(path: '/assistant', builder: (_, state) => AssistantScreen(question: state.uri.queryParameters['q'])),
  GoRoute(path: '/assistant/history', builder: (_, _) => const AssistantHistoryScreen()),
  GoRoute(path: '/assistant/settings', builder: (_, _) => const AssistantSettingsScreen()),
  GoRoute(path: '/assistant/:chat', builder: (_, state) => AssistantScreen(chatId: state.pathParameters['chat'])),
];

class AiSettingsNotifier extends Notifier<AiSettings> {
  @override
  AiSettings build() {
    unawaited(_load());
    return const AiSettings();
  }

  Future<void> _load() async => state = AiSettings.decode(await ref.read(databaseProvider).getValue(AiSettings.key));

  Future<void> set(AiSettings next) async {
    // A key saved for one server must never be sent to another one.
    if (Uri.tryParse(next.baseUrl.trim())?.host != Uri.tryParse(state.baseUrl.trim())?.host) await AiKeys.write(ref.read(secureStoreProvider), AiProviderKind.compatible, '');
    state = next;
    await ref.read(databaseProvider).setValue(AiSettings.key, next.encode());
  }
}

final aiSettingsProvider = NotifierProvider<AiSettingsNotifier, AiSettings>(AiSettingsNotifier.new);
final aiClientProvider = Provider<AiClient>((_) => AiClient());

class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key, this.chatId, this.question});

  final String? chatId;
  final String? question;

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  static const _historyTurns = 10;

  final _input = TextEditingController();
  final _scroll = ScrollController();
  late String? _chat = widget.chatId;
  bool _external = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final q = widget.question;
    if (q != null && q.trim().isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _send(q));
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<String> _ensureChat(String question) async => _chat ??= (await ref.read(localStoreProvider).save(EntityType.assistantChat, {'title': question.length > 80 ? '${question.substring(0, 80)}…' : question})).id;

  Future<Json> _store(Json message) => ref.read(localStoreProvider).save(EntityType.assistantMessage, {'chatId': _chat, 'sentAtUtc': AppTime.isoUtc(AppTime.nowUtc()), ...message});

  Future<void> _send(String raw, {bool? external, bool repeat = false}) async {
    final question = raw.trim();
    if (question.isEmpty || _busy) return;
    final useModel = external ?? _external;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await loadSnapshot(ref.read(databaseProvider));
      final now = AppTime.nowUtc();
      if (!useModel) {
        final a = LocalAssistant.answer(question, s, now);
        await _ensureChat(question);
        await _store({'role': 'user', 'text': question});
        await _store({
          'role': 'assistant',
          'source': 'local',
          'question': question,
          'text': a.text,
          'understood': a.understood,
          'links': [for (final (label, route) in a.links) [label, route]],
          'actions': _encode(a.actions),
        });
      } else if (!await _askModel(question, s, now, repeat)) {
        return;
      }
      _input.clear();
    } on AiException catch (e) {
      _error = e.message;
      _input.text = question;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) unawaited(_scroll.animateTo(_scroll.position.maxScrollExtent, duration: Motion.normal, curve: Motion.curve));
        });
      }
    }
  }

  /// False when the user did not agree to send.
  Future<bool> _askModel(String question, DataSnapshot s, DateTime now, bool repeat) async {
    final settings = ref.read(aiSettingsProvider);
    final message = AiContext.message(question, AiContext.records(s, settings.areas, now));
    final earlier = _chat == null ? const <Json>[] : (await ref.read(localStoreProvider).all(EntityType.assistantMessage, parentId: _chat)).toList()..sort((a, b) => a.str('sentAtUtc').compareTo(b.str('sentAtUtc')));
    // Answers computed on the phone may contain areas the user did not allow, so only the model's own conversation is repeated.
    final turns = <AiTurn>[for (final m in earlier) if (m['external'] == true) (user: m['role'] == 'user', text: AiContext.message(m.str('text'), ''))];
    final sent = [...turns.skip(turns.length > _historyTurns ? turns.length - _historyTurns : 0), (user: true, text: message)];
    if (settings.askBeforeSending && !(await _confirmSend(settings, sent) ?? false)) return false;
    final key = await AiKeys.read(ref.read(secureStoreProvider), settings.provider);
    final reply = await ref.read(aiClientProvider).ask(settings, key, system: aiSystemPrompt, turns: sent);
    final (text, actions) = AiContext.parseActions(reply.text, AppTime.today());
    await _ensureChat(question);
    await _store({'role': 'user', 'text': question, 'external': true, if (repeat) 'repeat': true});
    await _store({
      'role': 'assistant',
      'source': settings.provider.name,
      'external': true,
      'text': reply.cutOff ? '$text\n\n_The answer was cut off at the length limit._' : text,
      'model': reply.model,
      'inputTokens': reply.inputTokens,
      'outputTokens': reply.outputTokens,
      'areas': [for (final a in settings.areas) a.name],
      'actions': _encode(actions),
    });
    return true;
  }

  static List<Json> _encode(List<SuggestedAction> actions) => [for (final a in actions) {'label': a.label, 'type': a.type.typeName, 'record': a.record}];

  Future<bool?> _confirmSend(AiSettings settings, List<AiTurn> turns) => showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Send to ${settings.destination}?'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(settings.areas.isEmpty ? 'Only your question is sent, without any records.' : 'Records from: ${settings.areas.map((a) => a.label).join(', ')}.'),
                const SizedBox(height: Spacing.md),
                Text('Exactly this text leaves your phone:', style: Theme.of(c).textTheme.labelLarge),
                const SizedBox(height: Spacing.sm),
                SelectableText([for (final t in turns) '${t.user ? 'You' : 'Assistant'}: ${t.text}'].join('\n\n'), style: Theme.of(c).textTheme.bodySmall),
              ]),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Send'))],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(aiSettingsProvider);
    final hasModel = settings.provider != AiProviderKind.off;
    final messages = _chat == null ? const <Json>[] : (ref.watch(childListProvider((EntityType.assistantMessage, _chat!))).value ?? const []).toList()
      ..sort((a, b) => a.str('sentAtUtc').compareTo(b.str('sentAtUtc')));
    return Scaffold(
      appBar: AppBar(title: const Text('Assistant'), actions: [
        if (messages.isNotEmpty) IconButton(tooltip: 'New conversation', icon: const Icon(Icons.add_comment_outlined), onPressed: () => setState(() => _chat = null)),
        IconButton(tooltip: 'Conversations', icon: const Icon(Icons.history_rounded), onPressed: () => context.push('/assistant/history')),
        IconButton(tooltip: 'Assistant settings', icon: const Icon(Icons.tune_rounded), onPressed: () => context.push('/assistant/settings')),
      ]),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: messages.isEmpty
                ? ListView(padding: pagePadding(context), children: [
                    const EmptyState(icon: Icons.auto_awesome_outlined, title: 'Ask about your own data', message: 'Answers are calculated on this phone from what you recorded. Nothing is sent anywhere.'),
                    for (final q in suggestedQuestions)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Spacing.sm),
                        child: AppCard(padding: const EdgeInsets.all(Spacing.lg), onTap: () => _send(q, external: false), child: Text(q)),
                      ),
                  ])
                : ListView(controller: _scroll, padding: pagePadding(context), children: [for (final m in messages) _MessageView(m, onAskModel: hasModel ? (q) => _send(q, external: true, repeat: true) : null)]),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          if (_error != null)
            Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: Semantics(liveRegion: true, child: Text(_error!, style: TextStyle(color: context.dangerText)))),
          if (hasModel)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: SegmentedButton<bool>(
                segments: [
                  const ButtonSegment(value: false, icon: Icon(Icons.phone_android_rounded), label: Text('On phone')),
                  ButtonSegment(value: true, icon: const Icon(Icons.cloud_outlined), label: Text(settings.provider == AiProviderKind.claude ? 'Claude' : 'Model')),
                ],
                selected: {_external},
                onSelectionChanged: (v) => setState(() => _external = v.first),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 4000,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _send,
                  decoration: const InputDecoration(hintText: 'Ask a question or add a task', counterText: ''),
                ),
              ),
              IconButton(tooltip: 'Send', icon: const Icon(Icons.send_rounded), onPressed: _busy ? null : () => _send(_input.text)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _MessageView extends ConsumerWidget {
  const _MessageView(this.m, {this.onAskModel});

  final Json m;
  final void Function(String question)? onAskModel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    if (m['role'] == 'user') {
      if (m['repeat'] == true) return const SizedBox.shrink();
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 520),
          margin: const EdgeInsets.only(bottom: Spacing.md, left: 48),
          padding: const EdgeInsets.all(Spacing.md),
          decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.14), borderRadius: Radii.card),
          child: Text(m.str('text')),
        ),
      );
    }
    final local = m['source'] == 'local';
    final actions = [for (final a in (m['actions'] as List?) ?? const []) (a as Map).cast<String, dynamic>()];
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.lg),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          MarkdownView(text: m.str('text')),
          for (final (i, a) in actions.indexed) _ActionCard(a, onAdd: () => _add(context, ref, i, a)),
          if ((m['links'] as List?)?.isNotEmpty ?? false)
            Wrap(spacing: Spacing.sm, children: [
              for (final l in (m['links'] as List).cast<List<dynamic>>()) ActionChip(label: Text('Open ${l[0]}'), onPressed: () => context.push(l[1] as String)),
            ]),
          if (local && m['understood'] == false && onAskModel != null)
            Align(alignment: Alignment.centerLeft, child: TextButton.icon(icon: const Icon(Icons.cloud_outlined), label: const Text('Ask the model instead'), onPressed: () => onAskModel!(m.str('question')))),
          Row(children: [
            Expanded(
              child: Text(local ? 'Calculated on this phone' : '${m.str('model')} · ${m.integer('inputTokens') + m.integer('outputTokens')} tokens · can be wrong, check important facts', style: text.bodySmall),
            ),
            for (final (value, icon, tip) in [(1, Icons.thumb_up_outlined, 'Helpful'), (-1, Icons.thumb_down_outlined, 'Not helpful')])
              IconButton(
                tooltip: tip,
                iconSize: 18,
                isSelected: m['feedback'] == value,
                color: m['feedback'] == value ? scheme.primary : null,
                icon: Icon(icon),
                onPressed: () => ref.read(localStoreProvider).save(EntityType.assistantMessage, {...m, 'feedback': m['feedback'] == value ? null : value}),
              ),
            IconButton(
              tooltip: 'Copy answer',
              iconSize: 18,
              icon: const Icon(Icons.copy_rounded),
              onPressed: () {
                unawaited(Clipboard.setData(ClipboardData(text: m.str('text'))));
                showSnack(context, 'Copied');
              },
            ),
          ]),
        ]),
      ),
    );
  }

  Future<void> _add(BuildContext context, WidgetRef ref, int index, Json action) async {
    final store = ref.read(localStoreProvider);
    final type = EntityType.fromName(action.str('type'))!;
    final saved = await store.save(type, (action['record'] as Map).cast<String, dynamic>());
    final actions = [...(m['actions'] as List)];
    actions[index] = {...action, 'savedId': saved.id};
    await store.save(EntityType.assistantMessage, {...m, 'actions': actions});
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('${type.label} added'),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          await store.remove(type, saved.id);
          await store.save(EntityType.assistantMessage, {...m, 'actions': [...actions]..[index] = action});
        },
      ),
    ));
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard(this.action, {required this.onAdd});

  final Json action;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final record = (action['record'] as Map).cast<String, dynamic>();
    final detail = record.strOrNull('description') ?? record.strOrNull('content') ?? record.strOrNull('concept');
    return Container(
      margin: const EdgeInsets.only(bottom: Spacing.sm),
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(border: Border.all(color: context.borderColor), borderRadius: BorderRadius.circular(Radii.md)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(action.str('label')),
            if (detail != null) Text(detail, maxLines: 3, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
        const SizedBox(width: Spacing.sm),
        if (action['savedId'] != null) const Pill('Added', color: AppColors.success) else FilledButton.tonal(onPressed: onAdd, child: const Text('Add')),
      ]),
    );
  }
}

class AssistantHistoryScreen extends ConsumerWidget {
  const AssistantHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.read(localStoreProvider);
    Future<void> delete(Iterable<Json> chats) async {
      for (final c in chats) {
        for (final m in await store.all(EntityType.assistantMessage, parentId: c.id)) {
          await store.remove(EntityType.assistantMessage, m.id);
        }
        await store.remove(EntityType.assistantChat, c.id);
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Conversations')),
      body: AsyncBody(
        value: ref.watch(entityListProvider(EntityType.assistantChat)),
        builder: (all) {
          final chats = all.toList()..sort((a, b) => b.str('createdAtUtc').compareTo(a.str('createdAtUtc')));
          if (chats.isEmpty) return const EmptyState(icon: Icons.forum_outlined, title: 'No conversations', message: 'Conversations stay on this phone and are never synced.');
          return ListView(padding: pagePadding(context), children: [
            for (final c in chats)
              Padding(
                padding: const EdgeInsets.only(bottom: Spacing.sm),
                child: RecordTile(
                  title: c.str('title'),
                  subtitle: DateFmt.dateTime(AppTime.local(c.utc('createdAtUtc')!)),
                  onTap: () => context.push('/assistant/${c.id}'),
                  trailing: IconButton(tooltip: 'Delete conversation', icon: const Icon(Icons.delete_outline_rounded), onPressed: () async {
                    if (await confirmDestructive(context, title: 'Delete conversation?', message: 'Tasks and notes you added from it stay.')) await delete([c]);
                  }),
                ),
              ),
            TextButton(
              onPressed: () async {
                if (await confirmDestructive(context, title: 'Delete all conversations?', message: 'Tasks and notes you added from them stay.')) await delete(chats);
              },
              child: const Text('Delete all'),
            ),
          ]);
        },
      ),
    );
  }
}

class AssistantSettingsScreen extends ConsumerStatefulWidget {
  const AssistantSettingsScreen({super.key});

  @override
  ConsumerState<AssistantSettingsScreen> createState() => _AssistantSettingsScreenState();
}

class _AssistantSettingsScreenState extends ConsumerState<AssistantSettingsScreen> {
  final _key = TextEditingController();
  final _url = TextEditingController();
  final _model = TextEditingController();
  bool _hasKey = false;
  bool _testing = false;
  String? _urlError;
  (bool, String)? _result;
  AiProviderKind? _loaded;

  @override
  void dispose() {
    _key.dispose();
    _url.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _load(AiSettings s) async {
    _loaded = s.provider;
    _url.text = s.baseUrl;
    _model.text = s.model;
    final key = await AiKeys.read(ref.read(secureStoreProvider), s.provider);
    if (mounted) setState(() => _hasKey = key != null && key.isNotEmpty);
  }

  Future<void> _saveServer(AiSettings s) async {
    final url = _url.text.trim();
    final error = url.isEmpty ? null : modelUrlError(url);
    setState(() => _urlError = error);
    if (error != null) return;
    await ref.read(aiSettingsProvider.notifier).set(s.copyWith(baseUrl: url, model: _model.text.trim()));
    await _load(ref.read(aiSettingsProvider));
  }

  Future<void> _saveKey(AiSettings s, String value) async {
    await AiKeys.write(ref.read(secureStoreProvider), s.provider, value);
    _key.clear();
    if (mounted) setState(() => _hasKey = value.trim().isNotEmpty);
  }

  Future<void> _test(AiSettings s) async {
    setState(() {
      _testing = true;
      _result = null;
    });
    try {
      final names = await ref.read(aiClientProvider).models(s, await AiKeys.read(ref.read(secureStoreProvider), s.provider));
      final known = names.isEmpty || names.contains(s.activeModel);
      _result = (known, known ? 'Connected. No personal data was sent.' : 'Connected, but "${s.activeModel}" is not in the list: ${names.take(8).join(', ')}');
    } on AiException catch (e) {
      _result = (false, e.message);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(aiSettingsProvider);
    final notifier = ref.read(aiSettingsProvider.notifier);
    if (_loaded != s.provider) unawaited(Future.microtask(() => _load(s)));
    final text = Theme.of(context).textTheme;
    final month = AppTime.isoDate(AppTime.today()).substring(0, 7);
    final used = (ref.watch(entityListProvider(EntityType.assistantMessage)).value ?? const []).where((m) => m['external'] == true && m['role'] == 'assistant' && AppTime.isoDate(AppTime.local(m.utc('sentAtUtc')!)).startsWith(month)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Assistant settings')),
      body: ListView(padding: pagePadding(context), children: [
        const SectionHeader('Where answers come from'),
        RadioGroup<AiProviderKind>(
          groupValue: s.provider,
          onChanged: (v) => notifier.set(s.copyWith(provider: v)),
          child: Column(children: [
            for (final (p, hint) in const [
              (AiProviderKind.off, 'A fixed set of questions and search. Works offline.'),
              (AiProviderKind.claude, 'Needs an API key from the Claude Console. Usage is billed by Anthropic.'),
              (AiProviderKind.compatible, 'Any server with an OpenAI-compatible API, for example Ollama or LM Studio on your own computer.'),
            ])
              RadioListTile(value: p, title: Text(p.label), subtitle: Text(hint)),
          ]),
        ),
        if (s.provider != AiProviderKind.off) ...[
          const SectionHeader('Connection'),
          if (s.provider == AiProviderKind.claude) ...[
            DropdownButtonFormField<String>(
              initialValue: s.claudeModel,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Model'),
              items: [for (final m in {...AiSettings.claudeModels, if (!AiSettings.claudeModels.containsKey(s.claudeModel)) s.claudeModel: s.claudeModel}.entries) DropdownMenuItem(value: m.key, child: Text(m.value))],
              onChanged: (v) => notifier.set(s.copyWith(claudeModel: v)),
            ),
            const SizedBox(height: Spacing.md),
            DropdownButtonFormField<String>(
              initialValue: s.effort,
              decoration: const InputDecoration(labelText: 'Effort', helperText: 'Higher effort is slower and uses more tokens.'),
              items: [for (final e in AiSettings.efforts) DropdownMenuItem(value: e, child: Text(e.capitalized))],
              onChanged: (v) => notifier.set(s.copyWith(effort: v)),
            ),
            const SizedBox(height: Spacing.sm),
            Text('If a safety check stops a question, the API may answer it with another Claude model; the model used is shown under each answer. Some models require Anthropic to keep requests for 30 days.', style: text.bodySmall),
          ] else ...[
            TextField(controller: _url, keyboardType: TextInputType.url, decoration: InputDecoration(labelText: 'Server address', hintText: 'http://192.168.1.10:11434/v1', errorText: _urlError, helperText: 'Changing the server removes the saved key.')),
            const SizedBox(height: Spacing.md),
            TextField(controller: _model, decoration: const InputDecoration(labelText: 'Model name')),
            const SizedBox(height: Spacing.sm),
            Align(alignment: Alignment.centerRight, child: FilledButton.tonal(onPressed: () => _saveServer(s), child: const Text('Save server'))),
          ],
          const SizedBox(height: Spacing.md),
          TextField(
            controller: _key,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(labelText: _hasKey ? 'API key (saved)' : s.provider == AiProviderKind.claude ? 'API key' : 'API key (if the server needs one)', helperText: 'Kept in the Android keystore. It is not part of backups or sync.'),
            onSubmitted: (v) => _saveKey(s, v),
          ),
          const SizedBox(height: Spacing.sm),
          Wrap(alignment: WrapAlignment.end, spacing: Spacing.sm, runSpacing: Spacing.sm, children: [
            if (_hasKey) TextButton(onPressed: () => _saveKey(s, ''), child: const Text('Remove key')),
            OutlinedButton(onPressed: _testing ? null : () => _test(s), child: Text(_testing ? 'Testing…' : 'Test connection')),
            FilledButton(onPressed: () => _saveKey(s, _key.text), child: const Text('Save key')),
          ]),
          if (_result case (final ok, final message))
            Padding(padding: const EdgeInsets.only(top: Spacing.sm), child: Semantics(liveRegion: true, child: Text(message, style: TextStyle(color: ok ? null : context.dangerText)))),
          const SectionHeader('What may be sent'),
          Text('Everything is off until you allow it. Passwords, keys and tokens found in the text are masked.', style: text.bodySmall),
          for (final a in AiArea.values)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(a.label),
              subtitle: Text(a.description),
              value: s.areas.contains(a),
              onChanged: (v) => notifier.set(s.copyWith(areas: v ? {...s.areas, a} : ({...s.areas}..remove(a)))),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show the text before sending'),
            subtitle: const Text('Every question waits for your confirmation.'),
            value: s.askBeforeSending,
            onChanged: (v) => notifier.set(s.copyWith(askBeforeSending: v)),
          ),
        ],
        const SectionHeader('Usage this month'),
        Text(used.isEmpty
            ? 'No question was sent to a model.'
            : '${used.length} answers, ${used.fold(0, (a, m) => a + m.integer('inputTokens'))} tokens sent, ${used.fold(0, (a, m) => a + m.integer('outputTokens'))} tokens received. '
                'Rated helpful: ${used.where((m) => m['feedback'] == 1).length}, not helpful: ${used.where((m) => m['feedback'] == -1).length}.'),
        const SizedBox(height: Spacing.xl),
      ]),
    );
  }
}
