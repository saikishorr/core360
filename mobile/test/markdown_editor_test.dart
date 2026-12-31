import 'package:core360/core/db/app_database.dart';
import 'package:core360/core/db/local_store.dart';
import 'package:core360/core/domain/knowledge.dart';
import 'package:core360/core/domain/markdown_edit.dart';
import 'package:core360/core/entities/entity_types.dart';
import 'package:core360/core/forms/form_engine.dart';
import 'package:core360/core/utils/formatters.dart';
import 'package:core360/core/widgets/markdown_view.dart';
import 'package:core360/features/forms/entity_forms.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screen_checks.dart';

void main() {
  setUpAll(AppTime.init);

  /// `|` marks the cursor, or both ends of the selection.
  TextEdit at(String marked) {
    final a = marked.indexOf('|'), b = marked.lastIndexOf('|');
    return (text: marked.replaceAll('|', ''), start: a, end: a == b ? a : b - 1);
  }

  String show(TextEdit e) => e.start == e.end ? e.text.replaceRange(e.start, e.start, '|') : e.text.replaceRange(e.end, e.end, '|').replaceRange(e.start, e.start, '|');

  test('bold, italic and code are put around the selection and removed again', () {
    TextEdit wrap(String marked, String mark) => MarkdownEdit.wrap(at(marked).text, at(marked).start, at(marked).end, mark);
    expect(show(wrap('a |word| b', '**')), 'a **|word|** b');
    expect(show(wrap('a **|word|** b', '**')), 'a |word| b');
    expect(show(wrap('a |**word**| b', '**')), 'a |word| b');
    expect(show(wrap('a |', '`')), 'a `|`');
    expect(MarkdownEdit.wrap('no focus', -1, -1, '*').text, 'no focus**');
  });

  test('list marks apply to every selected line and replace each other', () {
    TextEdit prefix(String marked, String mark) => MarkdownEdit.prefix(at(marked).text, at(marked).start, at(marked).end, mark);
    expect(prefix('one\nt|wo\nth|ree\nfour', '- ').text, 'one\n- two\n- three\nfour');
    expect(prefix('- |two\n- three|', '- ').text, 'two\nthree');
    expect(prefix('- |two\n1. three|', '- [ ] ').text, '- [ ] two\n- [ ] three');
    expect(prefix('  - |two', '> ').text, '  > two');
    expect(show(prefix('titl|e', '## ')), '## titl|e');
    expect(prefix('# titl|e', '## ').text, '## title');
    expect(show(prefix('|', '- ')), '- |');
  });

  test('Enter continues a list and ends it after an empty item', () {
    String? enter(String marked) {
      final e = at(marked);
      final r = MarkdownEdit.continueList(e.text.replaceRange(e.start, e.start, '\n'), e.start + 1);
      return r == null ? null : show(r);
    }

    expect(enter('- one|'), '- one\n- |');
    expect(enter('9. nine|'), '9. nine\n10. |');
    expect(enter('  - [x] done|\nnext'), '  - [x] done\n  - [ ] |\nnext');
    expect(enter('- one\n- |'), '- one\n|');
    expect(enter('plain|'), isNull);
    expect(enter('```\n- code|'), isNull, reason: 'code keeps its line breaks');
    expect(enter('```\ncode\n```\n- after|'), '```\ncode\n```\n- after\n- |');
  });

  test('checklists: the tapped item changes, code blocks are not touched', () {
    const text = '- [ ] a\n```\n- [ ] in code\n```\n  * [x] b\n- plain\n- [ ] c';
    expect(MarkdownEdit.toggleCheck(text, 0), text.replaceFirst('[ ] a', '[x] a'));
    expect(MarkdownEdit.toggleCheck(text, 1), text.replaceFirst('[x] b', '[ ] b'));
    expect(MarkdownEdit.toggleCheck(text, 2), text.replaceFirst('[ ] c', '[x] c'));
    expect(MarkdownEdit.toggleCheck(text, 3), text);
    final checks = parseMarkdown(text).where((b) => b.kind == MdKind.check).toList();
    expect([for (final c in checks) (c.text, c.level, c.indent)], [('a', 0, 0), ('b', 1, 1), ('c', 0, 0)]);
  });

  test('tables need a heading row and a line of dashes', () {
    final t = parseMarkdown('Before\n| Port | Use |\n|---|:-:|\n| 443 | HTTPS |\n| 22 | SSH |\n\nAfter | not a table');
    expect([for (final b in t) b.kind], [MdKind.paragraph, MdKind.table, MdKind.paragraph]);
    expect(t[1].cells, [['Port', 'Use'], ['443', 'HTTPS'], ['22', 'SSH']]);
    expect(parseMarkdown('| a | b |\ntext').map((b) => b.kind), isNot(contains(MdKind.table)));
  });

  testWidgets('the note form has the editor with preview, and saves what the buttons wrote', (tester) async {
    tester.view.physicalSize = const Size(700, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final store = LocalStore(db);
    await tester.runAsync(() => store.save(EntityType.note, {'kind': 'note', 'title': 'Container basics', 'content': 'x'}));
    await showScreen(tester, db, store, EntityFormScreen(type: EntityType.note, definition: entityForms[EntityType.note]!));

    final field = find.widgetWithText(TextFormField, 'Content');
    await tester.enterText(field, 'Plan');
    await tester.tap(find.byTooltip('Checklist'));
    await tester.pump();
    TextEditingController text() => tester.widget<EditableText>(find.descendant(of: field, matching: find.byType(EditableText))).controller;
    expect(text().text, '- [ ] Plan');
    // Enter on the keyboard starts the next item.
    tester.testTextInput.updateEditingValue(const TextEditingValue(text: '- [ ] Plan\n', selection: TextSelection.collapsed(offset: 11)));
    await tester.pump();
    expect(text().text, '- [ ] Plan\n- [ ] ');

    await tester.tap(find.byTooltip('Link to a note'));
    await settle(tester);
    await tester.tap(find.text('Container basics'));
    await settle(tester);
    expect(text().text, '- [ ] Plan\n- [ ] [[Container basics]]');

    await tester.tap(find.text('Preview'));
    await tester.pump();
    expect(find.byType(MarkdownView), findsOneWidget);
    await tester.tap(find.text('Plan'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle(tester);
    final notes = (await tester.runAsync(() => store.all(EntityType.note)))!;
    expect(notes.where((n) => n['title'] == null).single['content'], '- [x] Plan\n- [ ] [[Container basics]]');
    await closeScreen(tester);
  });
}
