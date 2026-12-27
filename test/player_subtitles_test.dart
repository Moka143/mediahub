import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mediahub/design/app_theme.dart';
import 'package:mediahub/models/subtitle_style.dart';
import 'package:mediahub/providers/player_provider.dart';
import 'package:mediahub/providers/settings_provider.dart';
import 'package:mediahub/providers/subtitle_provider.dart';
import 'package:mediahub/widgets/player/player_subtitles.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_test_fakes.dart';

/// The subtitles over the picture follow what mpv says and what the user set.
void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  late FakePlayer player;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    player = FakePlayer();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        playerProvider.overrideWithValue(player),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await player.dispose();
  });

  Future<void> pumpOverlay(WidgetTester tester) => tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildDarkTheme(),
        home: const Stack(
          fit: StackFit.expand,
          children: [PlayerSubtitles(), SubtitleDelayHint()],
        ),
      ),
    ),
  );

  Future<void> say(WidgetTester tester, String text) async {
    player.subtitle.add([text, '']);
    await tester.pump();
    await tester.pump();
  }

  testWidgets('a line shows while mpv says it, then goes', (tester) async {
    await pumpOverlay(tester);
    await say(tester, 'Hello there.');
    expect(find.text('Hello there.'), findsOneWidget);
    await say(tester, '');
    expect(find.byType(Text), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Arabic is laid out right to left', (tester) async {
    await pumpOverlay(tester);
    await say(tester, 'مرحبا بك.');
    expect(
      tester.widget<Text>(find.byType(Text)).textDirection,
      TextDirection.rtl,
    );
    await say(tester, 'Hello.');
    expect(
      tester.widget<Text>(find.byType(Text)).textDirection,
      TextDirection.ltr,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('size and position take effect on the line showing', (
    tester,
  ) async {
    await pumpOverlay(tester);
    await say(tester, 'Hello.');
    final before = tester.getRect(find.text('Hello.'));

    await container
        .read(subtitleStyleProvider.notifier)
        .set(const SubtitleStyle(sizePercent: 200, heightPercent: 50));
    await tester.pump();
    final after = tester.getRect(find.text('Hello.'));
    expect(after.height, closeTo(before.height * 2, 1));
    // Half of the 600 px test screen further up.
    expect(after.bottom, closeTo(before.bottom - 300, 1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a shift is announced, briefly', (tester) async {
    await pumpOverlay(tester);
    container
        .read(subtitleDelayProvider.notifier)
        .shift(const Duration(milliseconds: -300));
    await tester.pump();
    expect(find.text('Subtitles: 0.3 s earlier'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('Subtitles:'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
