import '../db/local_store.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'devdesk.dart';

/// Release management maths. Mirrors backend `Core360.Domain/Common/ReleaseServices.cs` – keep the vectors identical.

const releaseStatuses = ['planned', 'inProgress', 'released', 'cancelled'];
const releaseStatusLabels = {'planned': 'Planned', 'inProgress': 'In progress', 'released': 'Released', 'cancelled': 'Cancelled'};
const releaseTypes = ['major', 'minor', 'patch', 'preRelease', 'hotfix'];
const releaseTypeLabels = {'major': 'Major', 'minor': 'Minor', 'patch': 'Patch', 'preRelease': 'Pre-release', 'hotfix': 'Hotfix'};

final class SemVersion {
  const SemVersion(this.major, this.minor, this.patch, [this.preRelease]);

  final int major;
  final int minor;
  final int patch;
  final String? preRelease;

  static final _pattern = RegExp(r'^[vV]?(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$');

  static SemVersion? parse(String? text) {
    final m = _pattern.firstMatch((text ?? '').trim());
    if (m == null) return null;
    return SemVersion(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!), m[4]);
  }

  static bool _numeric(String s) => s.isNotEmpty && RegExp(r'^\d+$').hasMatch(s);

  /// SemVer precedence: numbers first; a pre-release sorts before its release; identifiers compare numerically, else ordinally.
  static int compare(SemVersion a, SemVersion b) {
    var c = a.major.compareTo(b.major);
    if (c == 0) c = a.minor.compareTo(b.minor);
    if (c == 0) c = a.patch.compareTo(b.patch);
    if (c != 0) return c.sign;
    if (a.preRelease == null || b.preRelease == null) return (a.preRelease == null ? 1 : 0) - (b.preRelease == null ? 1 : 0);
    final x = a.preRelease!.split('.'), y = b.preRelease!.split('.');
    for (var i = 0; i < (x.length < y.length ? x.length : y.length); i++) {
      final xn = _numeric(x[i]), yn = _numeric(y[i]);
      final d = xn && yn
          ? BigInt.parse(x[i]).compareTo(BigInt.parse(y[i]))
          : xn
              ? -1
              : yn
                  ? 1
                  : x[i].compareTo(y[i]);
      if (d != 0) return d.sign;
    }
    return x.length.compareTo(y.length).sign;
  }

  /// Suggested version after [current]; without a valid current version: 1.0.0 (major), 0.1.0-beta.1 (pre-release) or 0.1.0.
  static String next(String? current, String type) {
    final v = parse(current);
    if (v == null) return switch (type) { 'major' => '1.0.0', 'preRelease' => '0.1.0-beta.1', _ => '0.1.0' };
    return switch (type) {
      'major' => '${v.major + 1}.0.0',
      'minor' => '${v.major}.${v.minor + 1}.0',
      'preRelease' when v.preRelease != null => '${v.major}.${v.minor}.${v.patch}-${_bumpPre(v.preRelease!)}',
      'preRelease' => '${v.major}.${v.minor + 1}.0-beta.1',
      _ => v.preRelease == null ? '${v.major}.${v.minor}.${v.patch + 1}' : '${v.major}.${v.minor}.${v.patch}',
    };
  }

  static String _bumpPre(String pre) {
    final parts = pre.split('.');
    return _numeric(parts.last) ? [...parts.take(parts.length - 1), '${BigInt.parse(parts.last) + BigInt.one}'].join('.') : '$pre.1';
  }

  /// The highest semantic version among [versions] (non-semver names ignored), or null.
  static String? latest(Iterable<String> versions) {
    String? best;
    SemVersion? bestV;
    for (final s in versions) {
      final v = parse(s);
      if (v != null && (bestV == null || compare(v, bestV) > 0)) {
        best = s.trim();
        bestV = v;
      }
    }
    return best;
  }

  @override
  bool operator ==(Object other) => other is SemVersion && other.major == major && other.minor == minor && other.patch == patch && other.preRelease == preRelease;

  @override
  int get hashCode => Object.hash(major, minor, patch, preRelease);

  @override
  String toString() => '$major.$minor.$patch${preRelease == null ? '' : '-$preRelease'}';
}

abstract final class ReleaseRules {
  /// The published time follows the status (stamped when released, cleared otherwise) – server: ProjectReleaseValidator.
  static void normalize(Json release, DateTime nowUtc) {
    release['status'] ??= 'released';
    if (release['status'] == 'released') {
      release['publishedAtUtc'] ??= AppTime.isoUtc(nowUtc);
    } else {
      release['publishedAtUtc'] = null;
    }
  }
}

abstract final class ChangelogBuilder {
  static List<String> _sorted(Iterable<String> items) {
    final set = <String>{for (final t in items.map((t) => t.trim())) if (t.isNotEmpty) t};
    return set.toList()..sort();
  }

  static Iterable<String> _lines(String? text) => (text ?? '').replaceAll('\r', '').split('\n').map((l) => l.trim().replaceFirst(RegExp(r'^[-*]+'), '').trim());

  static String build(Json release, Iterable<Json> tasks, Iterable<Json> fixedBugs, Iterable<Json> openBugsAffecting) {
    final done = tasks.where((t) => t['isDeleted'] != true && t['status'] == 'done').toList();
    bool kind(Json t, Set<String> kinds) => kinds.contains(t['kind'] ?? 'task');
    final sections = [
      ('New features', _sorted(done.where((t) => kind(t, const {'feature', 'userStory', 'epic'})).map((t) => t.str('title')))),
      ('Improvements', _sorted(done.where((t) => kind(t, const {'improvement', 'techDebt', 'task', 'chore'})).map((t) => t.str('title')))),
      (
        'Bug fixes',
        _sorted([
          ...done.where((t) => t['kind'] == 'bug').map((t) => t.str('title')),
          ...fixedBugs.where((b) => b['isDeleted'] != true && !IssueRules.isOpen(b['status'] as String?)).map((b) => b.str('title')),
        ])
      ),
      ('Breaking changes', _sorted(_lines(release['breakingChanges'] as String?))),
      (
        'Known issues',
        _sorted([
          ..._lines(release['knownIssues'] as String?),
          ...openBugsAffecting.where((b) => b['isDeleted'] != true && IssueRules.isOpen(b['status'] as String?)).map((b) => b.str('title')),
        ])
      ),
    ];
    final b = StringBuffer('## ${release.str('versionName').trim()}');
    final title = (release['title'] as String?)?.trim() ?? '';
    if (title.isNotEmpty) b.write(' – $title');
    final date = release.date('releasedOn');
    b.write(' (${date == null ? '' : AppTime.isoDate(date)})\n');
    var any = false;
    for (final (heading, items) in sections) {
      if (items.isEmpty) continue;
      any = true;
      b.write('\n### $heading\n');
      for (final i in items) {
        b.write('- $i\n');
      }
    }
    if (!any) b.write('\n_No completed tasks or resolved bugs are linked to this release yet._\n');
    return b.toString();
  }
}

/// Everything the release screen needs, from local records (same selection as `GET /devdesk/releases/{id}/changelog-draft`).
final class ReleaseWork {
  ReleaseWork(this.release, Iterable<Json> projectTasks, Iterable<Json> projectIssues)
      : linkedTasks = projectTasks.where((t) => t['releaseId'] == release['id']).toList(),
        fixedBugs = projectIssues.where((i) => i['fixedInReleaseId'] == release['id']).toList(),
        affecting = projectIssues
            .where((i) => i['fixedInReleaseId'] != release['id'] && (i['affectedVersion'] as String?)?.trim().toLowerCase() == release.str('versionName').trim().toLowerCase())
            .toList(),
        unreleasedCompleted = projectTasks.where((t) => t['status'] == 'done' && t['releaseId'] == null && t['kind'] != 'epic').toList()
          ..sort((a, b) => b.str('completedAtUtc').compareTo(a.str('completedAtUtc')));

  final Json release;
  final List<Json> linkedTasks;
  final List<Json> fixedBugs;
  final List<Json> affecting;
  final List<Json> unreleasedCompleted;

  String draft() => ChangelogBuilder.build(release, linkedTasks, fixedBugs, affecting);
}


const deploymentStatuses = ['planned', 'inProgress', 'succeeded', 'failed', 'rolledBack', 'cancelled'];
const deploymentStatusLabels = {'planned': 'Planned', 'inProgress': 'In progress', 'succeeded': 'Succeeded', 'failed': 'Failed', 'rolledBack': 'Rolled back', 'cancelled': 'Cancelled'};
const environmentKinds = ['development', 'testing', 'staging', 'production'];

const defaultPreDeployChecklist = '- [ ] Tests pass on the release branch\n- [ ] Database backup taken\n- [ ] Release notes written\n- [ ] Environment variables / secrets checked';
const defaultMigrationChecklist = '- [ ] Migration script reviewed\n- [ ] Migration tested on staging\n- [ ] Rollback script ready';
const defaultPostDeployChecklist = '- [ ] Smoke test the main flows\n- [ ] Check logs and errors for 30 minutes\n- [ ] Tell users / clients if needed';

final class ChecklistItem {
  const ChecklistItem(this.line, this.text, this.done);

  /// Index of the line in the checklist text.
  final int line;
  final String text;
  final bool done;
}

/// Deployment lifecycle and checklists. Mirrors backend `ReleaseServices.cs` (DeploymentRules, DeploymentStats).
abstract final class DeploymentRules {
  static bool isFinished(String? s) => s == 'succeeded' || s == 'failed' || s == 'rolledBack';

  static void normalize(Json d, DateTime nowUtc) {
    final now = AppTime.isoUtc(nowUtc);
    switch (d['status'] ?? 'planned') {
      case 'planned':
        d['deployedAtUtc'] = null;
        d['finishedAtUtc'] = null;
      case 'cancelled':
        d['finishedAtUtc'] = null;
      case 'inProgress':
        d['deployedAtUtc'] ??= now;
        d['finishedAtUtc'] = null;
      default:
        d['deployedAtUtc'] ??= now;
        d['finishedAtUtc'] ??= now;
        final start = d.utc('deployedAtUtc'), end = d.utc('finishedAtUtc');
        if (start != null && end != null && end.isBefore(start)) d['finishedAtUtc'] = d['deployedAtUtc'];
    }
  }

  static final _item = RegExp(r'^[-*] \[([ xX])\]\s?(.*)$');

  static List<ChecklistItem> items(String? checklist) {
    final lines = (checklist ?? '').split('\n');
    return [
      for (var i = 0; i < lines.length; i++)
        if (_item.firstMatch(lines[i].trim()) case final m?) ChecklistItem(i, m[2]!.trim(), m[1] != ' '),
    ];
  }

  /// (done, total) – same counting as the server.
  static (int, int) progress(String? checklist) {
    final all = items(checklist);
    return (all.where((i) => i.done).length, all.length);
  }

  /// Ticks or unticks the item on [line], keeping every other line unchanged.
  static String toggle(String checklist, int line, bool done) {
    final lines = checklist.split('\n');
    if (line < 0 || line >= lines.length) return checklist;
    lines[line] = lines[line].replaceFirst(RegExp(r'\[[ xX]\]'), done ? '[x]' : '[ ]');
    return lines.join('\n');
  }
}

final class DeploymentStatsResult {
  const DeploymentStatsResult(this.total, this.succeeded, this.failed, this.rolledBack, this.successRatePercent, this.scheduled);

  final int total;
  final int succeeded;
  final int failed;
  final int rolledBack;

  /// Null when no deployment has finished yet.
  final int? successRatePercent;
  final int scheduled;
}

abstract final class DeploymentStats {
  static DeploymentStatsResult compute(Iterable<Json> deployments, DateTime nowUtc) {
    final list = deployments.where((d) => d['isDeleted'] != true).toList();
    int count(String s) => list.where((d) => (d['status'] ?? 'planned') == s).length;
    final ok = count('succeeded'), failed = count('failed'), rolledBack = count('rolledBack');
    final finished = ok + failed + rolledBack;
    return DeploymentStatsResult(list.length, ok, failed, rolledBack, finished == 0 ? null : ok * 100 ~/ finished,
        list.where((d) => (d['status'] ?? 'planned') == 'planned' && !(d.utc('scheduledAtUtc')?.isBefore(nowUtc) ?? true)).length);
  }
}
