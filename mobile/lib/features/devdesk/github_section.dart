import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/integrations/github.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';

/// Activity of the linked GitHub repository. Shows when the data was fetched; a failed refresh keeps the saved result and says so.
class GitHubSection extends ConsumerStatefulWidget {
  const GitHubSection({super.key, required this.repo});

  final GitHubRepo repo;

  /// Older results are refreshed when the project is opened.
  static const maxAge = Duration(minutes: 30);

  @override
  ConsumerState<GitHubSection> createState() => _GitHubSectionState();
}

class _GitHubSectionState extends ConsumerState<GitHubSection> {
  GitHubStatus? _status;
  GitHubSnapshot? _data;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(GitHubSection old) {
    super.didUpdateWidget(old);
    if (old.repo != widget.repo) _load();
  }

  Future<void> _load() async {
    final service = ref.read(gitHubProvider);
    final status = await service.status();
    final saved = status.enabled ? await service.saved(widget.repo) : null;
    if (!mounted) return;
    setState(() {
      _status = status;
      _data = saved;
      _error = null;
    });
    if (status.enabled && (saved == null || AppTime.nowUtc().difference(saved.fetchedAtUtc) > GitHubSection.maxAge)) await _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await ref.read(gitHubProvider).refresh(widget.repo);
      if (mounted) setState(() => _data = data);
    } on GitHubException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final data = _data;
    final text = Theme.of(context).textTheme;
    if (status == null) return const SizedBox.shrink();
    if (!status.enabled) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () async {
            await context.push('/settings/integrations');
            if (mounted) await _load();
          },
          icon: const Icon(Icons.extension_outlined, size: 18),
          label: const Text('Show commits and issues from GitHub'),
        ),
      );
    }
    final old = data != null && AppTime.nowUtc().difference(data.fetchedAtUtc) > GitHubSection.maxAge;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Expanded(child: SectionHeader('GitHub')),
        _busy
            ? const Padding(padding: EdgeInsets.all(14), child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, semanticsLabel: 'Loading from GitHub')))
            : IconButton(tooltip: 'Refresh GitHub data', icon: const Icon(Icons.refresh_rounded), onPressed: _refresh),
      ]),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: Spacing.sm),
          child: AppCard(accent: AppColors.warning, child: Text(data == null ? _error! : '$_error The data below is the saved result.')),
        ),
      if (data != null)
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(old || _error != null ? 'Saved result from ${DateFmt.dateTime(AppTime.local(data.fetchedAtUtc))}' : 'As of ${DateFmt.time(AppTime.local(data.fetchedAtUtc))}', style: text.bodySmall),
            const SizedBox(height: Spacing.sm),
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill(data.branch, icon: Icons.commit_rounded),
              Pill('${data.openIssues} open issue${data.openIssues == 1 ? '' : 's'}'),
              Pill('${data.openPullRequests} pull request${data.openPullRequests == 1 ? '' : 's'}'),
              Pill(data.release == null ? 'No release' : 'Release ${data.release}${data.releasedAtUtc == null ? '' : ', ${DateFmt.date(AppTime.local(data.releasedAtUtc!))}'}', icon: Icons.sell_outlined),
              if (data.isArchived) const Pill('Archived'),
            ]),
            if (data.pushedAtUtc != null) Padding(padding: const EdgeInsets.only(top: Spacing.sm), child: Text('Last push ${DateFmt.dateTime(AppTime.local(data.pushedAtUtc!))}', style: text.bodySmall)),
            for (final c in data.commits)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${c.message}${c.atUtc == null ? '' : '  ·  ${DateFmt.shortDate(AppTime.local(c.atUtc!))}'}', maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
            if (data.issues.isNotEmpty) ...[
              const SizedBox(height: Spacing.md),
              Text('Open issues', style: text.titleSmall),
              for (final i in data.issues) Padding(padding: const EdgeInsets.only(top: 6), child: Text('#${i.number} ${i.title}', maxLines: 2, overflow: TextOverflow.ellipsis)),
            ],
          ]),
        ),
    ]);
  }
}
