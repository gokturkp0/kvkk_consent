// Layout and accessibility checks: large text on a small phone, dark theme,
// and Flutter's accessibility guidelines.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kvkk_consent/kvkk_consent.dart';

KvkkConsentController _controller() => KvkkConsentController(
  config: KvkkConfig(
    noticeText: 'Aydınlatma metni. ' * 200,
    noticeVersion: '1',
    consentVersion: '1',
    purposes: const [
      ConsentPurpose(
        id: 'marketing',
        title: 'Ticari elektronik ileti',
        description: 'Kampanya ve duyuruların e-posta ile gönderilmesi.',
      ),
      ConsentPurpose(
        id: 'personalization',
        title: 'Kişiselleştirilmiş öneriler',
        description:
            'Uygulama içi kullanımınıza göre size özel içerik ve '
            'kampanya önerileri sunulması.',
      ),
    ],
  ),
  store: InMemoryConsentStore(),
);

/// A small phone (320x640) with the given text scale and brightness.
Future<void> _pumpSmallPhone(
  WidgetTester tester,
  Widget page, {
  required double textScale,
  required Brightness brightness,
}) async {
  tester.view
    ..physicalSize = const Size(320, 640)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        size: const Size(320, 640),
        textScaler: TextScaler.linear(textScale),
      ),
      child: MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  // A RenderFlex overflow is reported as a test failure, so pumping is the
  // assertion here.
  for (final textScale in [1.0, 1.5, 2.0]) {
    for (final brightness in Brightness.values) {
      final name = 'x$textScale ${brightness.name}';

      testWidgets('notice page fits a small phone ($name)', (tester) async {
        final c = _controller();
        await c.load();
        await _pumpSmallPhone(
          tester,
          KvkkNoticePage(controller: c, strings: KvkkStrings.tr),
          textScale: textScale,
          brightness: brightness,
        );
        expect(find.text(KvkkStrings.tr.noticeContinue), findsOneWidget);
      });

      testWidgets('consent page fits a small phone ($name)', (tester) async {
        final c = _controller();
        await c.load();
        await _pumpSmallPhone(
          tester,
          KvkkConsentPage(controller: c, strings: KvkkStrings.tr),
          textScale: textScale,
          brightness: brightness,
        );
        expect(find.text(KvkkStrings.tr.rejectAll), findsOneWidget);
      });
    }
  }

  testWidgets('consent page meets accessibility guidelines', (tester) async {
    final semantics = tester.ensureSemantics();
    final c = _controller();
    await c.load();
    await tester.pumpWidget(
      MaterialApp(
        home: KvkkConsentPage(controller: c, strings: KvkkStrings.tr),
      ),
    );

    // Screen readers announce each switch with its purpose.
    expect(
      find.bySemanticsLabel(RegExp('Ticari elektronik ileti')),
      findsWidgets,
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });

  testWidgets('notice page meets accessibility guidelines', (tester) async {
    final semantics = tester.ensureSemantics();
    final c = _controller();
    await c.load();
    await tester.pumpWidget(
      MaterialApp(
        home: KvkkNoticePage(controller: c, strings: KvkkStrings.tr),
      ),
    );

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });
}
