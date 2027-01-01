import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:super_sliver_list_fork/super_sliver_list_fork.dart";

/// Rows of 100 in a 600 viewport. Row [_kResizing] starts at 275.
const _kResizing = 10;

class _Harness {
  _Harness({bool hold = true}) {
    list.holdVisibleContent = hold;
  }

  final scroll = ScrollController();
  final list = ListController();
  final height = ValueNotifier(275.0);
  final lastHeight = ValueNotifier(100.0);
  final target = ValueNotifier<StickTarget?>(null);

  Future<void> pump(WidgetTester tester, {int count = 60}) async {
    addTearDown(scroll.dispose);
    addTearDown(list.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder(
          valueListenable: target,
          builder: (_, value, _) => StickToTarget(
            scrollController: scroll,
            listController: list,
            target: value,
            child: CustomScrollView(
              controller: scroll,
              physics: const SuperRangeMaintainingScrollPhysics(),
              slivers: [
                SuperSliverList.builder(
                  listController: list,
                  itemCount: count,
                  itemBuilder: (_, i) => switch (i) {
                    _kResizing => _row(i, height),
                    _ when i == count - 1 => _row(i, lastHeight),
                    _ => SizedBox(key: ValueKey(i), height: 100),
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(int i, ValueNotifier<double> height) => ValueListenableBuilder(
    valueListenable: height,
    builder: (_, value, _) => SizedBox(key: ValueKey(i), height: value),
  );
}

double _top(WidgetTester tester, int row) =>
    tester.getTopLeft(find.byKey(ValueKey(row))).dy;

/// The height changes of a real canvas, one per frame.
final _heights = [
  for (var i = 1; i <= 24; i++) 275 + 553 * i / 24,
  for (var i = 1; i <= 24; i++) 828 - 556 * i / 24,
];

void main() {
  testWidgets("off by default: content below moves", (tester) async {
    expect(ListController().holdVisibleContent, isFalse);
    final h = _Harness(hold: false);
    await h.pump(tester);
    h.scroll.jumpTo(1300);
    await tester.pumpAndSettle();
    final before = _top(tester, 13);
    h.height.value = 375;
    await tester.pump();
    expect(_top(tester, 13), before + 100);
  });

  for (final atEnd in [true, false]) {
    testWidgets("an item above changes size, atEnd: $atEnd", (tester) async {
      final h = _Harness();
      await h.pump(tester, count: atEnd ? 20 : 60);
      h.scroll.jumpTo(atEnd ? h.scroll.position.maxScrollExtent : 1300);
      await tester.pumpAndSettle();
      final before = _top(tester, 16);
      for (final height in _heights) {
        h.height.value = height;
        await tester.pump(const Duration(milliseconds: 8));
        expect(_top(tester, 16), moreOrLessEquals(before, epsilon: 0.01));
      }
      if (atEnd) expect(h.scroll.position.extentAfter, closeTo(0, 0.01));
    });
  }

  testWidgets("one change larger than the cache area", (tester) async {
    final h = _Harness();
    h.height.value = 3000;
    await h.pump(tester);
    h.list.jumpToItem(index: 12, scrollController: h.scroll, alignment: 0);
    await tester.pumpAndSettle();
    final before = _top(tester, 13);
    for (final height in [100.0, 5000.0]) {
      h.height.value = height;
      await tester.pump();
      expect(_top(tester, 13), moreOrLessEquals(before, epsilon: 0.01));
    }
  });

  testWidgets("a fling and a drag continue", (tester) async {
    Future<List<double>> run({required bool resize, required bool drag}) async {
      final h = _Harness();
      await tester.pumpWidget(const SizedBox());
      await h.pump(tester);
      h.scroll.jumpTo(1350);
      await tester.pumpAndSettle();
      TestGesture? gesture;
      if (drag) {
        gesture = await tester.startGesture(const Offset(300, 300));
        await gesture.moveBy(const Offset(0, -30));
      } else {
        await tester.fling(
          find.byType(CustomScrollView),
          const Offset(0, -30),
          300,
        );
      }
      await tester.pump();
      final tops = <double>[];
      for (final height in _heights.take(20)) {
        if (resize) h.height.value = height;
        await gesture?.moveBy(const Offset(0, -2));
        await tester.pump(const Duration(milliseconds: 8));
        tops.add(_top(tester, 16));
      }
      await gesture?.up();
      await tester.pumpAndSettle();
      return tops;
    }

    for (final drag in [true, false]) {
      final expected = await run(resize: false, drag: drag);
      final actual = await run(resize: true, drag: drag);
      var worst = 0.0;
      for (var i = 0; i < expected.length; i++) {
        final difference = (expected[i] - actual[i]).abs();
        if (difference > worst) worst = difference;
      }
      expect(worst, lessThan(3), reason: "drag: $drag");
    }
  });

  testWidgets("a visible item grows at its end, also at the end of the list", (
    tester,
  ) async {
    final h = _Harness();
    await h.pump(tester, count: 14);
    h.scroll.jumpTo(h.scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final before = _top(tester, _kResizing);
    final pixels = h.scroll.offset;
    h.height.value = 500;
    await tester.pump();
    expect(_top(tester, _kResizing), before);
    expect(h.scroll.offset, pixels);
  });

  group("with StickToTarget", () {
    testWidgets("no target: growth at the end is not followed", (tester) async {
      final h = _Harness();
      await h.pump(tester, count: 20);
      h.scroll.jumpTo(h.scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final before = _top(tester, 16);
      h.lastHeight.value = 400;
      await tester.pumpAndSettle();
      expect(_top(tester, 16), before);
      expect(h.scroll.position.extentAfter, 300);
    });

    testWidgets("bottom target: both grow, the end stays in view", (
      tester,
    ) async {
      final h = _Harness();
      await h.pump(tester, count: 20);
      h.scroll.jumpTo(h.scroll.position.maxScrollExtent);
      h.target.value = const StickTarget.bottom();
      await tester.pumpAndSettle();
      for (final height in _heights) {
        h.height.value = height;
        h.lastHeight.value += 10;
        await tester.pump(const Duration(milliseconds: 8));
        expect(h.scroll.position.extentAfter, closeTo(0, 0.01));
      }
    });

    testWidgets("a pressed pointer pauses following, not holding", (
      tester,
    ) async {
      final h = _Harness();
      await h.pump(tester, count: 20);
      h.scroll.jumpTo(h.scroll.position.maxScrollExtent);
      h.target.value = const StickTarget.bottom();
      await tester.pumpAndSettle();
      final before = _top(tester, 16);
      final gesture = await tester.startGesture(const Offset(300, 300));
      for (final height in _heights.take(10)) {
        h.height.value = height;
        h.lastHeight.value += 10;
        await tester.pump(const Duration(milliseconds: 8));
        expect(_top(tester, 16), moreOrLessEquals(before, epsilon: 0.01));
      }
      expect(h.scroll.position.extentAfter, closeTo(100, 0.01));
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(h.scroll.position.extentAfter, closeTo(0, 0.01));
    });

    testWidgets("item target stays in place in every frame", (tester) async {
      final h = _Harness();
      await h.pump(tester);
      h.scroll.jumpTo(1400);
      h.target.value = const StickTarget(
        index: 16,
        alignment: 0.1,
        rect: Rect.fromLTWH(0, 0, 0, 1),
      );
      await tester.pumpAndSettle();
      final before = _top(tester, 16);
      for (final height in _heights) {
        h.height.value = height;
        await tester.pump(const Duration(milliseconds: 8));
        expect(_top(tester, 16), moreOrLessEquals(before, epsilon: 0.01));
      }
    });
  });

  testWidgets("a jump to an item has priority", (tester) async {
    final h = _Harness();
    await h.pump(tester);
    h.scroll.jumpTo(1400);
    await tester.pumpAndSettle();
    h.height.value = 800;
    h.list.jumpToItem(index: 40, scrollController: h.scroll, alignment: 0);
    await tester.pumpAndSettle();
    expect(_top(tester, 40), closeTo(0, 0.01));
  });
}
