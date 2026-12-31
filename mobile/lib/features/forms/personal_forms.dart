import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/architecture.dart';
import '../../core/domain/learning.dart';
import '../../core/domain/secrets.dart';
import '../../core/entities/entity_types.dart';
import '../../core/forms/form_engine.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/diagram_view.dart';
import 'entity_forms.dart';

String _today() => AppTime.isoDate(AppTime.today());
String _now() => AppTime.isoUtc(AppTime.nowUtc());

Map<String, String> _noSecrets(Json d, List<String> keys) => {
      for (final k in keys)
        if (hasCredentials(d.strOrNull(k)) || SecretScanner.hasSecrets(d.str(k))) k: 'Remove passwords and keys – keep them in a password manager',
    };

const assetKindLabels = {'deposit': 'Deposit given', 'receivable': 'Money owed to me', 'otherAsset': 'Other asset', 'otherLiability': 'Other liability (money I owe)'};
const libraryKinds = ['book', 'article', 'video', 'course', 'paper', 'documentation', 'other'];
const libraryStatusLabels = {'later': 'Read later', 'inProgress': 'In progress', 'finished': 'Finished', 'dropped': 'Dropped'};
const lifeEventKinds = ['achievement', 'milestone', 'importantDate', 'work', 'education', 'family', 'travel', 'home', 'other'];

/// Editors of the personal, learning, asset and architecture records. Same rules as the server's PersonalOsRules.
final Map<EntityType, FormDefinition> personalForms = {
  EntityType.decisionEntry: FormDefinition(
    title: 'decision',
    defaults: () => {'decidedOn': _today(), 'reviewOn': AppTime.isoDate(AppTime.today().add(const Duration(days: 90)))},
    validate: (d) => {
      if (d.date('reviewOn') != null && d.date('decidedOn') != null && d.date('reviewOn')!.isBefore(d.date('decidedOn')!)) 'reviewOn': 'The review cannot be before the decision',
    },
    beforeSave: (d) => d..['reviewedOn'] = d.strOrNull('actualOutcome') == null ? null : d['reviewedOn'] ?? _today(),
    fields: const [
      TextSpec('title', 'Decision', required: true, hint: 'e.g. Change to the platform team?'),
      DateSpec('decidedOn', 'Decided on', required: true),
      TextSpec('context', 'Situation', lines: 3, maxLength: 20000),
      TextSpec('options', 'Options considered', lines: 3, maxLength: 20000, hint: 'one per line'),
      TextSpec('choice', 'What I decided', required: true, lines: 2, maxLength: 4000),
      TextSpec('reasoning', 'Why', lines: 3, maxLength: 20000),
      TextSpec('expectedOutcome', 'What I expect to happen', lines: 2, maxLength: 20000),
      SliderSpec('confidence', 'Confidence (1-5)', min: 1, max: 5),
      DateSpec('reviewOn', 'Review on', helper: 'You get a reminder in the briefing on that day.'),
      TextSpec('actualOutcome', 'What actually happened', lines: 3, maxLength: 20000, helper: 'Fill this in when you review the decision.'),
      SliderSpec('outcomeRating', 'Outcome compared with expectation (1-5)', min: 1, max: 5),
      RefSpec('goalId', 'Goal', EntityType.goal),
      RefSpec('projectId', 'Project', EntityType.project),
      TextSpec('tags', 'Tags', hint: 'comma separated'),
    ],
  ),
  EntityType.lifeEvent: FormDefinition(
    title: 'life event',
    defaults: () => {'kind': 'achievement', 'eventDate': _today(), 'repeatsYearly': false},
    fields: const [
      TextSpec('title', 'What happened', required: true),
      EnumSpec('kind', 'Type', lifeEventKinds),
      DateSpec('eventDate', 'Date', required: true),
      BoolSpec('repeatsYearly', 'Repeats every year', helper: 'Birthdays and anniversaries.'),
      TextSpec('description', 'Details', lines: 4, maxLength: 20000),
      RefSpec('goalId', 'Goal', EntityType.goal),
      TextSpec('tags', 'Tags', hint: 'comma separated'),
    ],
  ),
  EntityType.periodReview: const FormDefinition(
    title: 'review',
    fields: [
      TextSpec('wentWell', 'What worked?', lines: 3, maxLength: 20000),
      TextSpec('didNotWork', 'What did not work?', lines: 3, maxLength: 20000),
      TextSpec('improved', 'What improved?', lines: 2, maxLength: 20000),
      TextSpec('unfinished', 'What is still unfinished?', lines: 2, maxLength: 20000),
      TextSpec('timeWasted', 'Where was time wasted?', lines: 2, maxLength: 20000),
      TextSpec('nextChanges', 'What should change next?', lines: 3, maxLength: 20000),
      SliderSpec('rating', 'How was this period? (1-5)', min: 1, max: 5),
    ],
  ),
  EntityType.libraryItem: FormDefinition(
    title: 'library item',
    defaults: () => {'kind': 'book', 'status': 'later'},
    validate: (d) => {
      if (d.intOrNull('totalUnits') != null && d.integer('currentUnit') > d.integer('totalUnits')) 'currentUnit': 'Must not be more than the total',
    },
    beforeSave: (d) {
      if (d['status'] == 'inProgress') d['startedOn'] ??= _today();
      if (d['status'] == 'finished') {
        d['finishedOn'] ??= _today();
        d['currentUnit'] = d['totalUnits'] ?? d['currentUnit'];
      }
      return d;
    },
    fields: const [
      TextSpec('title', 'Title', required: true),
      TextSpec('author', 'Author or source'),
      EnumSpec('kind', 'Type', libraryKinds),
      EnumSpec('status', 'Status', ['later', 'inProgress', 'finished', 'dropped'], labels: libraryStatusLabels),
      TextSpec('url', 'Link', keyboard: TextInputType.url, maxLength: 2000),
      IntSpec('totalUnits', 'Pages, chapters or lessons', min: 1),
      IntSpec('currentUnit', 'Done so far', min: 0),
      DateSpec('startedOn', 'Started'),
      DateSpec('finishedOn', 'Finished'),
      SliderSpec('rating', 'Rating (1-5)', min: 1, max: 5),
      RefSpec('skillId', 'Skill', EntityType.skill),
      TextSpec('notes', 'Notes and takeaways', lines: 5, maxLength: 20000, markdown: true),
      TextSpec('tags', 'Tags', hint: 'comma separated'),
    ],
  ),
  EntityType.learningTopic: FormDefinition(
    title: 'learning topic',
    defaults: () => {'area': 'aws', 'sortOrder': 0},
    fields: [
      const TextSpec('title', 'Topic', required: true, hint: 'e.g. How a TLS handshake works'),
      const EnumSpec('area', 'Area', learningAreas, labels: learningAreaLabels),
      const TextSpec('concept', 'Concept', lines: 4, maxLength: 50000, markdown: true, hint: 'What is it and which problem does it solve?'),
      const TextSpec('howItWorks', 'How it works inside', lines: 4, maxLength: 50000, markdown: true),
      const TextSpec('architecture', 'Architecture', lines: 4, maxLength: 50000, hint: 'web -> api: HTTPS', helper: 'Lines such as "a -> b: label" are drawn as a diagram.', preview: DiagramView.new),
      const TextSpec('examples', 'Practical examples', lines: 3, maxLength: 50000, markdown: true),
      const TextSpec('exercises', 'Hands-on exercises', lines: 3, maxLength: 20000, hint: 'one per line'),
      const TextSpec('ownExplanation', 'Explained in my own words', lines: 4, maxLength: 50000, markdown: true),
      const TextSpec('notes', 'Notes', lines: 3, maxLength: 20000, markdown: true),
      const DateSpec('nextRevisionDate', 'Next revision'),
      const RefSpec('skillId', 'Skill', EntityType.skill),
      const RefSpec('roadmapId', 'Roadmap', EntityType.learningRoadmap),
      const RefSpec('projectId', 'Project', EntityType.project),
    ],
  ),
  EntityType.learningEntry: FormDefinition(
    title: 'what I learned',
    defaults: () => {'learnedOn': _today(), 'nextRevisionDate': AppTime.isoDate(AppTime.today().add(const Duration(days: 7)))},
    fields: const [
      TextSpec('topic', 'What did I learn?', required: true),
      DateSpec('learnedOn', 'Date', required: true),
      TextSpec('details', 'Explanation', lines: 5, maxLength: 20000, markdown: true),
      TextSpec('whyItMatters', 'Why it matters', lines: 2, maxLength: 20000),
      TextSpec('practicalUse', 'Where I can use it', lines: 2, maxLength: 20000),
      TextSpec('examples', 'Examples', lines: 3, maxLength: 50000, markdown: true),
      TextSpec('relatedConcepts', 'Related concepts', maxLength: 4000, hint: 'comma separated'),
      SliderSpec('selfAssessment', 'How well do I know it? (1-5)', min: 1, max: 5),
      DateSpec('nextRevisionDate', 'Revise on'),
      RefSpec('learningTopicId', 'Learning topic', EntityType.learningTopic),
      RefSpec('skillId', 'Skill', EntityType.skill),
      RefSpec('projectId', 'Project', EntityType.project),
    ],
  ),
  EntityType.assetItem: FormDefinition(
    title: 'asset or liability',
    defaults: () => {'kind': 'property', 'currency': 'INR', 'valuedOn': _today(), 'includeInNetWorth': true, 'isClosed': false},
    fields: const [
      TextSpec('name', 'Name', required: true),
      EnumSpec('kind', 'Type', ['property', 'vehicle', 'gold', 'electronics', 'deposit', 'receivable', 'otherAsset', 'otherLiability'], labels: assetKindLabels),
      MoneySpec('valueMinor', 'Current value', required: true, allowZero: true, helper: 'Your own estimate. Do not add what is already listed under accounts, investments or loans.'),
      DateSpec('valuedOn', 'Valued on', required: true),
      MoneySpec('purchaseCostMinor', 'Purchase cost'),
      DateSpec('purchasedOn', 'Bought on'),
      RefSpec('loanId', 'Loan that financed it', EntityType.loan),
      BoolSpec('includeInNetWorth', 'Include in net worth'),
      BoolSpec('isClosed', 'Sold or settled'),
      TextSpec('notes', 'Notes', lines: 2, maxLength: 20000, markdown: true),
    ],
  ),
  EntityType.architectureDiagram: FormDefinition(
    title: 'diagram',
    defaults: () => {'kind': 'system', 'diagramText': diagramTemplates['system']},
    validate: (d) => {
      ..._noSecrets(d, const ['diagramText', 'notes']),
      if (Diagram.parse(d.str('diagramText')).nodes.isEmpty) 'diagramText': 'Describe at least one component, e.g. "web -> api"',
    },
    fields: const [
      TextSpec('title', 'Title', required: true),
      EnumSpec('kind', 'Type', diagramKinds, labels: diagramKindLabels),
      TextSpec('diagramText', 'Diagram', required: true, lines: 12, maxLength: 50000, helper: 'One connection per line: "web -> api: HTTPS". Set a type with "db [database]: Orders DB".', preview: DiagramView.new),
      RefSpec('projectId', 'Project', EntityType.project),
      RefSpec('infraAssetId', 'Server or service', EntityType.infraAsset),
      TextSpec('notes', 'Notes', lines: 3, maxLength: 20000, markdown: true),
    ],
  ),
  EntityType.serviceIncident: FormDefinition(
    title: 'incident',
    defaults: () => {'severity': 'medium', 'status': 'investigating', 'startedAtUtc': _now()},
    validate: (d) => {
      ..._noSecrets(d, const ['impact', 'timeline', 'rootCause', 'resolution', 'prevention']),
      if (d.utc('resolvedAtUtc') != null && d.utc('startedAtUtc') != null && d.utc('resolvedAtUtc')!.isBefore(d.utc('startedAtUtc')!)) 'resolvedAtUtc': 'Resolved before it started',
    },
    beforeSave: (d) => d..['resolvedAtUtc'] = d['status'] == 'resolved' ? d['resolvedAtUtc'] ?? _now() : null,
    fields: [
      const TextSpec('title', 'What is wrong?', required: true),
      const EnumSpec('severity', 'Severity', ['low', 'medium', 'high', 'critical']),
      const EnumSpec('status', 'Status', ['investigating', 'identified', 'monitoring', 'resolved']),
      const DateTimeSpec('startedAtUtc', 'Started', required: true),
      DateTimeSpec('resolvedAtUtc', 'Resolved', visibleWhen: (d) => d['status'] == 'resolved'),
      const RefSpec('projectId', 'Project', EntityType.project),
      const RefSpec('infraAssetId', 'Server or service', EntityType.infraAsset),
      RefSpec('deploymentId', 'Caused by deployment', EntityType.deployment, display: (r) => r.str('versionName'), filter: (r, form) => form['projectId'] == null || r['projectId'] == form['projectId']),
      const TextSpec('impact', 'Impact', lines: 2, maxLength: 4000),
      const TextSpec('timeline', 'Timeline', lines: 4, maxLength: 20000, hint: '10:05 alert received'),
      const TextSpec('rootCause', 'Root cause', lines: 3, maxLength: 20000),
      const TextSpec('resolution', 'Resolution', lines: 3, maxLength: 20000),
      const TextSpec('prevention', 'How to prevent it', lines: 3, maxLength: 20000),
    ],
  ),
  EntityType.clientInteraction: FormDefinition(
    title: 'client conversation',
    defaults: () => {'channel': 'call', 'occurredAtUtc': _now(), 'followUpDone': false},
    fields: [
      const RefSpec('clientId', 'Client', EntityType.client, required: true),
      const RefSpec('projectId', 'Project', EntityType.project),
      const EnumSpec('channel', 'Channel', ['call', 'email', 'meeting', 'message', 'other']),
      const DateTimeSpec('occurredAtUtc', 'When', required: true),
      const TextSpec('summary', 'Summary', required: true, lines: 4, maxLength: 20000),
      const TextSpec('agreed', 'What was agreed', lines: 3, maxLength: 20000),
      const DateSpec('followUpOn', 'Follow up on'),
      BoolSpec('followUpDone', 'Follow-up done', visibleWhen: (d) => d['followUpOn'] != null),
    ],
  ),
};
