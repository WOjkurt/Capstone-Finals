import 'package:clock/clock.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_student_app/views/widgets/idle_sign_out.dart';

/// SEC-013 failed on the live site: a student left idle past 15 minutes stayed signed in.
/// The old widget was a countdown, which stops while the computer sleeps and starts again
/// when the browser reloads the tab. These tests hold the clock-based check to the cases a
/// countdown misses.
class _MemoryStore implements LastActivityStore {
  DateTime? value;
  _MemoryStore([this.value]);
  @override
  Future<DateTime?> read() async => value;
  @override
  Future<void> write(DateTime at) async => value = at;
}

Widget _app({
  required VoidCallback onTimeout,
  LastActivityStore? store,
  bool restored = false,
  Duration checkEvery = const Duration(seconds: 1),
}) =>
    MaterialApp(
      home: IdleSignOut(
        timeout: const Duration(seconds: 10),
        checkEvery: checkEvery,
        store: store,
        restored: restored,
        onTimeout: onTimeout,
        child: const Scaffold(body: SizedBox.expand()),
      ),
    );

void main() {
  testWidgets('coming back to the tab after the limit signs out, even if no check ran meanwhile',
      (tester) async {
    var signedOut = 0;
    // A check every hour stands in for a sleeping computer: the clock moves, the timer does not fire.
    await tester.pumpWidget(_app(onTimeout: () => signedOut++, checkEvery: const Duration(hours: 1)));
    await tester.pump(const Duration(seconds: 11));
    expect(signedOut, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(signedOut, 1);
  });

  testWidgets('the first tap after the limit signs out instead of counting as activity', (tester) async {
    var signedOut = 0;
    await tester.pumpWidget(_app(onTimeout: () => signedOut++, checkEvery: const Duration(hours: 1)));
    await tester.pump(const Duration(seconds: 11));
    await tester.tapAt(const Offset(50, 50));
    expect(signedOut, 1);
  });

  testWidgets('moving the mouse after the limit signs out, but before it does not count as activity',
      (tester) async {
    var signedOut = 0;
    await tester.pumpWidget(_app(onTimeout: () => signedOut++, checkEvery: const Duration(hours: 1)));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    await tester.pump(const Duration(seconds: 6));
    await mouse.moveTo(const Offset(40, 40));
    await tester.pump(const Duration(seconds: 5));
    expect(signedOut, 0);
    await mouse.moveTo(const Offset(80, 80));
    expect(signedOut, 1, reason: 'the hover at 11 s must not have restarted the wait at 6 s');
    await mouse.removePointer();
  });

  testWidgets('the check runs every second by default', (tester) async {
    var signedOut = 0;
    await tester.pumpWidget(MaterialApp(
      home: IdleSignOut(
        timeout: const Duration(seconds: 10),
        onTimeout: () => signedOut++,
        child: const Scaffold(body: SizedBox.expand()),
      ),
    ));
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 1));
    expect(signedOut, 1);
  });

  testWidgets('a reloaded tab whose last activity is past the limit signs out at once', (tester) async {
    var signedOut = 0;
    final store = _MemoryStore(clock.now().subtract(const Duration(minutes: 20)));
    await tester.pumpWidget(_app(onTimeout: () => signedOut++, store: store, restored: true));
    await tester.pump();
    expect(signedOut, 1);
  });

  testWidgets('a reloaded tab keeps the earlier activity time, so a reload does not restart the wait',
      (tester) async {
    var signedOut = 0;
    final store = _MemoryStore(clock.now().subtract(const Duration(seconds: 7)));
    await tester.pumpWidget(_app(onTimeout: () => signedOut++, store: store, restored: true));
    await tester.pump(const Duration(seconds: 2));
    expect(signedOut, 0);
    await tester.pump(const Duration(seconds: 2));
    expect(signedOut, 1);
  });

  testWidgets('a fresh sign-in ignores an old stored time and records a new one', (tester) async {
    var signedOut = 0;
    final old = clock.now().subtract(const Duration(days: 1));
    final store = _MemoryStore(old);
    await tester.pumpWidget(_app(onTimeout: () => signedOut++, store: store));
    await tester.pump(const Duration(seconds: 5));
    expect(signedOut, 0);
    expect(store.value!.isAfter(old), isTrue);
  });

  testWidgets('activity is stored, so a reload later knows about it', (tester) async {
    final store = _MemoryStore();
    await tester.pumpWidget(_app(onTimeout: () {}, store: store));
    final start = store.value!;
    await tester.pump(const Duration(seconds: 8));
    await tester.tapAt(const Offset(50, 50));
    expect(store.value!.difference(start), const Duration(seconds: 8));
  });

  group('asks before signing out', () {
    var timedOut = 0;
    var left = 0;
    Future<void> open(WidgetTester tester) async {
      timedOut = left = 0;
      await tester.pumpWidget(MaterialApp(
        home: IdleSignOut(
          timeout: const Duration(minutes: 15),
          warnBefore: const Duration(minutes: 1),
          onTimeout: () => timedOut++,
          onSignOut: () => left++,
          child: const Scaffold(body: SizedBox.expand()),
        ),
      ));
      await tester.pump(const Duration(minutes: 13, seconds: 59));
      expect(find.byKey(const ValueKey('idle_warning')), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('idle_warning')), findsOneWidget);
    }

    testWidgets('one minute before, and staying starts the 15 minutes again', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('idle_stay_button')));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.byKey(const ValueKey('idle_warning')), findsNothing);
      await tester.pump(const Duration(minutes: 13));
      expect((timedOut, left), (0, 0));
    });

    testWidgets('no answer signs out and closes the question', (tester) async {
      await open(tester);
      await tester.pump(const Duration(seconds: 61));
      await tester.pump(const Duration(milliseconds: 300));
      expect((timedOut, left), (1, 0));
      expect(find.byKey(const ValueKey('idle_warning')), findsNothing);
    });

    testWidgets('choosing Sign out is not reported as a timeout', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('idle_sign_out_button')));
      await tester.pump(const Duration(milliseconds: 300));
      expect((timedOut, left), (0, 1));
    });
  });
}
