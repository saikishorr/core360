import 'dart:io';
import 'dart:ui' as ui;

import 'package:core360/core/domain/architecture.dart';
import 'package:core360/core/theme/app_theme.dart';
import 'package:core360/core/widgets/diagram_view.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  bool hits(Rect r, Offset a, Offset b) {
    for (var t = 0.0; t <= 1; t += 0.02) {
      if (r.deflate(2).contains(Offset.lerp(a, b, t)!)) return true;
    }
    return false;
  }

  test('components never overlap and no connection runs through another component', () {
    for (final e in {...diagramTemplates, 'long': 'a -> b -> c -> d\na -> d: skip\nd -> a: back\nb -> b: retry\nx -> d\na -> c'}.entries) {
      final d = Diagram.parse(e.value);
      final g = DiagramGeometry.of(d);
      final rects = g.nodes.values.toList();
      for (var i = 0; i < rects.length; i++) {
        expect((Offset.zero & g.size).contains(rects[i].topLeft) && (Offset.zero & g.size).contains(rects[i].bottomRight), isTrue, reason: '${e.key}: inside');
        for (var k = i + 1; k < rects.length; k++) {
          expect(rects[i].overlaps(rects[k]), isFalse, reason: '${e.key}: overlap');
        }
      }
      for (final (i, p) in g.paths.indexed) {
        for (final n in g.nodes.entries.where((n) => n.key != d.edges[i].from && n.key != d.edges[i].to)) {
          for (var k = 0; k + 1 < p.points.length; k++) {
            expect(hits(n.value, p.points[k], p.points[k + 1]), isFalse, reason: '${e.key}: ${d.edges[i]} runs through ${n.key}');
          }
        }
      }
    }
  });

  test('a request and its response are drawn beside each other', () {
    final g = DiagramGeometry.of(Diagram.parse('web -> api: request\napi -> web: response'));
    expect((g.paths[0].points.first.dx - g.paths[1].points.first.dx).abs(), greaterThan(10));
    expect(g.paths[0].points.first.dy, lessThan(g.paths[0].points.last.dy));
    expect(g.paths[1].points.first.dy, greaterThan(g.paths[1].points.last.dy), reason: 'the arrow points up');
    expect(g.paths[0].labelAt.dy, isNot(closeTo(g.paths[1].labelAt.dy, 5)));
  });

  testWidgets('describes the diagram for screen readers and survives an empty text', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(theme: AppTheme.dark(), home: Scaffold(body: ListView(children: const [DiagramView('web -> api: HTTPS'), DiagramView('')]))));
    expect(find.bySemanticsLabel('Diagram. 2 components. web to api (HTTPS)'), findsOneWidget);
    expect(find.textContaining('Describe at least one component'), findsOneWidget);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  // Writes pictures for a visual check: flutter test test/diagram_view_test.dart --dart-define=DIAGRAM_OUT=<folder>
  // and --dart-define=FONTS=<Flutter SDK>/bin/cache/artifacts/material_fonts
  const out = String.fromEnvironment('DIAGRAM_OUT'), fonts = String.fromEnvironment('FONTS');
  testWidgets('renders pictures', skip: out.isEmpty, (tester) async {
    await tester.runAsync(() async {
      for (final (family, file) in const [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        final bytes = File('$fonts/$file').readAsBytesSync();
        await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
    });
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (name, dark, source) in [('request', false, diagramTemplates['requestLifecycle']!), ('system', true, diagramTemplates['system']!), ('cycle', true, 'web [client]: Browser\napi: API\nauth: Identity provider\ndb [database]: Users\nweb -> auth: sign in\nauth -> web: code\nweb -> api: code\napi -> auth: exchange\nauth -> api: tokens\napi -> db: load user\napi -> web: session')]) {
      final key = GlobalKey();
      await tester.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: dark ? AppTheme.dark() : AppTheme.light(), home: Scaffold(body: RepaintBoundary(key: key, child: Padding(padding: const EdgeInsets.all(20), child: DiagramView(source, key: ValueKey(name), height: 900))))));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$out/diagram_$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
  });
}
