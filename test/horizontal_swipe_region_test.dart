import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:routine_app/community/horizontal_swipe_region.dart';
import 'package:routine_app/locked_in_screen.dart';

void main() {
  group('HorizontalSwipeRegion & Locked In Navigation Tests', () {
    testWidgets('Detects deliberate horizontal forward and backward swipes', (tester) async {
      int forwardCount = 0;
      int backwardCount = 0;
      final exclusion = SwipeExclusionController();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HorizontalSwipeRegion(
              exclusionController: exclusion,
              onSwipeForward: () => forwardCount++,
              onSwipeBackward: () => backwardCount++,
              child: const SizedBox.expand(
                child: ColoredBox(color: Colors.black12),
              ),
            ),
          ),
        ),
      );

      await tester.drag(find.byType(HorizontalSwipeRegion), const Offset(-140, 0));
      await tester.pump();
      expect(forwardCount, equals(1));
      expect(backwardCount, equals(0));

      await tester.drag(find.byType(HorizontalSwipeRegion), const Offset(140, 0));
      await tester.pump();
      expect(forwardCount, equals(1));
      expect(backwardCount, equals(1));

      await tester.drag(find.byType(HorizontalSwipeRegion), const Offset(10, -160));
      await tester.pump();
      expect(forwardCount, equals(1));
      expect(backwardCount, equals(1));
    });

    testWidgets('Suppresses outer horizontal swipe when touch starts inside excluded region', (tester) async {
      int forwardCount = 0;
      int backwardCount = 0;
      final exclusion = SwipeExclusionController();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HorizontalSwipeRegion(
              exclusionController: exclusion,
              onSwipeForward: () => forwardCount++,
              onSwipeBackward: () => backwardCount++,
              child: Column(
                children: [
                  const Expanded(
                    child: SizedBox(
                      key: ValueKey('outer_area'),
                      width: double.infinity,
                      child: ColoredBox(color: Colors.blueGrey),
                    ),
                  ),
                  HorizontalSwipeExclusion(
                    controller: exclusion,
                    child: const SizedBox(
                      key: ValueKey('excluded_area'),
                      height: 200,
                      width: double.infinity,
                      child: ColoredBox(color: Colors.green),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.drag(find.byKey(const ValueKey('excluded_area')), const Offset(-180, 0));
      await tester.pump();
      await tester.drag(find.byKey(const ValueKey('excluded_area')), const Offset(180, 0));
      await tester.pump();
      expect(forwardCount, equals(0));
      expect(backwardCount, equals(0));

      await tester.drag(find.byKey(const ValueKey('outer_area')), const Offset(-150, 0));
      await tester.pump();
      expect(forwardCount, equals(1));
    });

    test('Locked In 4-stage horizontal navigation steps forward and back one-by-one', () {
      expect(stepLockedInNavForward(0, 0), equals((tab: 1, subTab: 0)));
      expect(stepLockedInNavForward(1, 0), equals((tab: 1, subTab: 1)));
      expect(stepLockedInNavForward(1, 1), equals((tab: 1, subTab: 2)));
      expect(stepLockedInNavForward(1, 2), isNull);

      expect(stepLockedInNavBackward(1, 2), equals((tab: 1, subTab: 1)));
      expect(stepLockedInNavBackward(1, 1), equals((tab: 1, subTab: 0)));
      expect(stepLockedInNavBackward(1, 0), equals((tab: 0, subTab: 0)));
      expect(stepLockedInNavBackward(0, 0), isNull);
    });
  });
}
