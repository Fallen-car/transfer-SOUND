import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sound_modem/app.dart';

void main() {
  testWidgets('Home opens Send, Receive, and Text Chat', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SoundModemApp());

    expect(find.text('Move data.\nBy sound.'), findsOneWidget);
    expect(find.text('AUDIO LINK NOT CONNECTED'), findsOneWidget);
    final sendLabel = find.text('SEND').first;
    expect(
      tester.widget<Text>(sendLabel).style?.color,
      Theme.of(tester.element(sendLabel)).colorScheme.onPrimary,
    );

    await tester.tap(find.text('SEND'));
    await tester.pumpAndSettle();
    expect(find.text('Prepare a message'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('RECEIVE'));
    await tester.pumpAndSettle();
    expect(find.text('Ready when the audio link is.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('TEXT CHAT'));
    await tester.pumpAndSettle();
    expect(find.text('Short messages, sent by sound.'), findsOneWidget);
  });

  testWidgets('Send estimate reacts to payload and transfer mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const SoundModemApp());
    await tester.tap(find.text('SEND'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('send-message')),
      List<String>.filled(1500, 'a').join(),
    );
    await tester.pump();
    expect(find.text('1500 B'), findsOneWidget);
    expect(find.text('~14 sec'), findsOneWidget);

    await tester.tap(find.text('Safe'));
    await tester.pump();
    expect(find.text('200 bit/s'), findsOneWidget);
    expect(find.text('~1 min'), findsOneWidget);

    final startButton = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('send-start')),
    );
    expect(startButton.onPressed, isNull);
    expect(find.text('AUDIO LINK NOT READY'), findsOneWidget);
  });

  testWidgets('Over-limit UTF-8 input is rejected without partial corruption', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const SoundModemApp());
    await tester.tap(find.text('SEND'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('send-message')),
      List<String>.filled(2049, '🙂').join(),
    );
    await tester.pump();
    expect(find.text('0 B'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('send-message')),
      List<String>.filled(1024, '🙂').join(),
    );
    await tester.pump();
    expect(find.text('4096 B'), findsOneWidget);
    expect(find.text('4096 / 4096 bytes'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('send-message')),
      List<String>.filled(1025, '🙂').join(),
    );
    await tester.pump();
    expect(find.text('4096 B'), findsOneWidget);
  });

  testWidgets('History and settings navigation work on compact widths', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SoundModemApp());
    await tester.tap(find.text('History').last);
    await tester.pumpAndSettle();
    expect(find.text('No transfers yet'), findsOneWidget);

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);

    await tester.tap(find.text('Paper'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(
        tester.element(find.text('Settings').first),
      ).colorScheme.brightness,
      Brightness.light,
    );
  });

  testWidgets('Expanded layout uses a navigation rail', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SoundModemApp());

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });
}
