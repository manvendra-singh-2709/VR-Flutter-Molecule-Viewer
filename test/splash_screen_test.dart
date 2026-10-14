import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vr_molecular_view/screens/splash_screen.dart';

void main() {
  testWidgets('splash shows the three credits, then "by Khan Lab"', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        initialRoute: '/splash',
        routes: <String, WidgetBuilder>{
          '/': (BuildContext context) => const SizedBox(),
          '/splash': (BuildContext context) => const SplashScreen(),
        },
      ),
    );

    double opacityOf(Finder finder) =>
        tester.widget<Opacity>(find.ancestor(of: finder, matching: find.byType(Opacity)).first).opacity;

    final Finder khanLab = find.textContaining('Khan Lab', findRichText: true);
    expect(find.text('Flutter'), findsOneWidget);
    expect(find.text('Dart'), findsOneWidget);
    expect(find.text('Flutter Scene'), findsOneWidget);
    expect(find.text('Game Engine'), findsOneWidget);
    expect(opacityOf(khanLab), 0);

    // Late in the sequence every credit and the Khan Lab line are visible.
    // Timings are fractions of the splash length, so follow minimumDuration.
    await tester.pump(SplashScreen.minimumDuration * 0.92);
    expect(opacityOf(find.text('Flutter Scene')), greaterThan(0.99));
    expect(opacityOf(khanLab), greaterThan(0.99));

    // Let the minimum duration finish so no timers are left pending.
    await tester.pump(SplashScreen.minimumDuration * 0.1);
  });
}
