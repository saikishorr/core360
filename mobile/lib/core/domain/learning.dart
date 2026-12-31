import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import 'snapshot.dart';

const learningAreas = [
  'aws', 'ec2', 'linux', 'networking', 'dns', 'http', 'webServers', 'databaseArchitecture', 'cloudArchitecture', 'systemDesign', //
  'deploymentArchitecture', 'applicationSecurity', 'ciCd', 'monitoring', 'programming', 'other',
];
const learningAreaLabels = {
  'aws': 'AWS',
  'ec2': 'EC2',
  'dns': 'DNS',
  'http': 'HTTP and HTTPS',
  'webServers': 'Web servers',
  'databaseArchitecture': 'Database architecture',
  'cloudArchitecture': 'Cloud architecture',
  'systemDesign': 'System design',
  'deploymentArchitecture': 'Deployment architecture',
  'applicationSecurity': 'Application security',
  'ciCd': 'CI/CD',
  'monitoring': 'Infrastructure monitoring',
};

/// The five steps of the learning method, in order. Each is stored as the day it was done.
enum LearningStage {
  understand('understoodOn', 'Understand', 'Read the concept and how it works inside.'),
  visualize('visualizedOn', 'Visualize', 'Draw the architecture.'),
  implement('implementedOn', 'Implement', 'Do a hands-on exercise.'),
  explain('explainedOn', 'Explain', 'Write it in your own words.'),
  revise('revisedOn', 'Revise', 'Test yourself after some days.');

  const LearningStage(this.field, this.label, this.hint);

  final String field;
  final String label;
  final String hint;
}

typedef Exercise = ({String text, bool done});

abstract final class Learning {
  static Set<LearningStage> done(Json topic) => {for (final s in LearningStage.values) if (topic.date(s.field) != null) s};

  /// The next step to do; null when all five are done.
  static LearningStage? next(Json topic) => LearningStage.values.where((s) => topic.date(s.field) == null).firstOrNull;

  /// Practical understanding needs the exercise and the explanation, not only reading.
  static bool isPractical(Json topic) => topic.date('implementedOn') != null && topic.date('explainedOn') != null;

  static List<Exercise> exercises(Json topic) => [
        for (final raw in topic.str('exercises').split('\n'))
          if (raw.trim().isNotEmpty) (text: raw.trim().replaceFirst(RegExp(r'^(?:[-*]\s*)?(?:\[[ xX]?\]\s*)?'), ''), done: RegExp(r'^(?:[-*]\s*)?\[[xX]\]').hasMatch(raw.trim())),
      ];

  static String writeExercises(List<Exercise> items) => items.map((e) => '[${e.done ? 'x' : ' '}] ${e.text}').join('\n');

  /// Next revision: 3 days after a score below 60, otherwise twice the time since the last revision (3 to 120 days).
  static DateTime nextRevision(DateTime today, DateTime? last, int score) {
    final gap = last == null ? 0 : _days(last, today);
    final days = score < 60 ? 3 : (gap * 2).clamp(3, 120);
    return DateTime(today.year, today.month, today.day + days);
  }

  /// Topics and "What I learned" entries whose revision date has come, oldest first.
  static List<(EntityType, Json)> dueForRevision(DataSnapshot s, DateTime today) => [
        for (final type in const [EntityType.learningTopic, EntityType.learningEntry])
          for (final r in s[type])
            if (r.date('nextRevisionDate') case final d? when !d.isAfter(today)) (type, r),
      ]..sort((a, b) => a.$2.str('nextRevisionDate').compareTo(b.$2.str('nextRevisionDate')));

  /// Recorded study minutes in `[from, until)` about [term]: sessions whose skill, roadmap, topic or notes contain it.
  static int minutesOn(DataSnapshot s, String term, {DateTime? from, DateTime? until}) {
    final t = term.trim().toLowerCase();
    final names = <String, String>{
      for (final r in s[EntityType.skill]) r.id: r.str('name'),
      for (final r in s[EntityType.learningRoadmap]) r.id: r.str('title'),
      for (final r in s[EntityType.roadmapTopic]) r.id: r.str('title'),
      for (final r in s[EntityType.syllabusTopic]) r.id: r.str('title'),
      for (final r in s[EntityType.exam]) r.id: r.str('name'),
    };
    var sum = 0;
    for (final x in s[EntityType.studySession]) {
      final at = x.utc('startUtc');
      if (at == null) continue;
      final day = AppTime.dateOnly(AppTime.local(at));
      if ((from != null && day.isBefore(from)) || (until != null && !day.isBefore(until))) continue;
      final text = [x.str('notes'), for (final v in x.values) if (v is String && names.containsKey(v)) names[v]!].join(' ').toLowerCase();
      if (t.isEmpty || text.contains(t)) sum += x.integer('durationMinutes');
    }
    return sum;
  }

  static int _days(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
}

typedef SkillRow = ({Json skill, int gap, int practicalTopics, int jobs, int? idleDays, List<String> reasons});

abstract final class SkillMatrix {
  /// Skills by how much they need attention: distance to the target, then demand in open job applications, then time
  /// since the last practice.
  static List<SkillRow> rows(DataSnapshot s, DateTime today) {
    final open = s[EntityType.jobApplication].where((a) => !const {'rejected', 'withdrawn', 'accepted'}.contains(a['stage'])).toList();
    final rows = <SkillRow>[
      for (final k in s[EntityType.skill])
        () {
          final gap = k.integer('targetProficiency') - k.integer('proficiency');
          final practical = s[EntityType.learningTopic].where((t) => t['skillId'] == k.id && Learning.isPractical(t)).length;
          final jobs = open.where((a) => mentionsTerm('${a.str('requiredSkills')} ${a.str('jobDescription')}', k.str('name'))).length;
          final last = k.date('lastPracticedOn');
          final idle = last == null ? null : Learning._days(last, today);
          return (
            skill: k,
            gap: gap < 0 ? 0 : gap,
            practicalTopics: practical,
            jobs: jobs,
            idleDays: idle,
            reasons: [
              if (gap > 0) '$gap level${gap == 1 ? '' : 's'} below target',
              if (jobs > 0) 'asked for in $jobs open application${jobs == 1 ? '' : 's'}',
              if (idle != null && idle > 30) 'not practised for $idle days',
              if (gap > 0 && practical == 0) 'no hands-on topic yet',
            ],
          );
        }(),
    ];
    return rows
      ..sort((a, b) {
        var c = b.gap.compareTo(a.gap);
        if (c == 0) c = b.jobs.compareTo(a.jobs);
        if (c == 0) c = (b.idleDays ?? 0).compareTo(a.idleDays ?? 0);
        return c != 0 ? c : a.skill.str('name').compareTo(b.skill.str('name'));
      });
  }
}

/// Whether [text] contains [term] as a word of its own ("Java" is not found in "JavaScript", "C" not in "C#").
bool mentionsTerm(String text, String term) =>
    term.trim().isNotEmpty && RegExp('(?<![A-Za-z0-9])${RegExp.escape(term.trim())}(?![A-Za-z0-9+#])', caseSensitive: false).hasMatch(text);

/// Technologies recognised in a job description, with the other spellings they appear under.
const _knownSkills = <String, List<String>>{
  'C#': [], 'C++': [], 'Java': [], 'JavaScript': ['js'], 'TypeScript': [], 'Python': [], 'Golang': [], 'Rust': [], 'Kotlin': [], 'Swift': [], 'PHP': [], 'Ruby': [], 'Dart': [], 'SQL': [], //
  '.NET': ['dotnet', '.net core', 'asp.net', 'asp.net core'], 'Spring Boot': ['spring'], 'Node.js': ['node', 'nodejs'], 'React': ['react.js', 'reactjs'], 'Angular': [], 'Vue': ['vue.js', 'vuejs'], 'Flutter': [], 'Django': [], //
  'FastAPI': [], 'Entity Framework': ['ef core'], 'PostgreSQL': ['postgres'], 'MySQL': [], 'SQL Server': ['mssql'], 'Oracle': [], 'MongoDB': [], 'Redis': [], 'Elasticsearch': [], 'DynamoDB': [], 'Kafka': [], 'RabbitMQ': [], //
  'AWS': ['amazon web services'], 'Azure': [], 'GCP': ['google cloud'], 'EC2': [], 'S3': [], 'Lambda': [], 'VPC': [], 'IAM': [], 'Docker': [], 'Kubernetes': ['k8s'], 'Terraform': [], 'Ansible': [], 'Jenkins': [], //
  'GitHub Actions': [], 'GitLab CI': [], 'CI/CD': ['cicd', 'ci cd'], 'Linux': ['ubuntu', 'rhel'], 'Bash': ['shell scripting'], 'PowerShell': [], 'Nginx': [], 'IIS': [], 'DNS': [], 'TCP/IP': [], 'HTTP': ['https'], //
  'Networking': [], 'REST': ['restful'], 'GraphQL': [], 'gRPC': [], 'Microservices': [], 'System design': [], 'OAuth': ['oauth2', 'openid connect'], 'Prometheus': [], 'Grafana': [], 'CloudWatch': [], 'Splunk': [], 'ELK': [], //
  'Git': [], 'Agile': ['scrum'], 'Jira': [], 'ServiceNow': [], 'ITIL': [], 'Unit testing': ['xunit', 'junit'], 'Data structures': ['dsa'], 'Machine learning': [], 'Power BI': [],
};

/// [strong]: level 3 or higher. [weak]: listed in your skills below level 3. [missing]: not in your skills.
typedef JobMatch = ({List<String> strong, List<String> weak, List<String> missing, int? coveragePercent, String? experience});

/// Word matching on the device against your own skill list. It finds named technologies, not the meaning of the text.
JobMatch analyseJob(String text, Iterable<Json> skills) {
  final own = {for (final k in skills) if (k.str('name').trim().isNotEmpty) k.str('name').trim(): k.integer('proficiency')};
  final strong = <String>{};
  final weak = <String>{};
  final missing = <String>[];
  void add(String name, int level) => (level >= 3 ? strong : weak).add(name);

  for (final e in own.entries) {
    if (mentionsTerm(text, e.key)) add(e.key, e.value);
  }
  for (final e in _knownSkills.entries) {
    final names = [e.key, ...e.value];
    if (!names.any((n) => mentionsTerm(text, n))) continue;
    final mine = own.entries.where((o) => names.any((n) => n.toLowerCase() == o.key.toLowerCase())).firstOrNull;
    mine == null ? missing.add(e.key) : add(mine.key, mine.value);
  }
  final total = strong.length + weak.length + missing.length;
  final years = RegExp(r'(\d{1,2})\s*(?:\+|(?:-|–|to)\s*\d{1,2})?\s*(?:\+\s*)?years?', caseSensitive: false).firstMatch(text)?[0];
  return (
    strong: strong.toList()..sort(),
    weak: weak.toList()..sort(),
    missing: missing,
    coveragePercent: total == 0 ? null : (strong.length * 100 / total).round(),
    experience: years,
  );
}
