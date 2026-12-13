import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_vm/simple_vm.dart';
import 'package:simple_vm_example/demo_models.dart';

void main() {
  testWidgets('two chat windows stream through repeated close and logout', (
    tester,
  ) async {
    const cycles = 40;
    const tokenBatches = 12;
    final session = DemoSession()..initialize();
    addTearDown(session.dispose);
    var liveWindows = 0;
    var liveReplies = 0;
    var cancellations = 0;

    for (var cycle = 0; cycle < cycles; cycle++) {
      await session.signIn('tester@example.org', () async {});
      final oldLogin = Completer<void>();
      final pendingLogin = session.signIn('stale@example.org', () {
        return oldLogin.future;
      });
      session.add((id: cycle, name: 'Product', price: 1));
      session.toggleNotifications();

      var leftCleanup = 0;
      var rightCleanup = 0;
      var reopenedCleanup = 0;
      var leftBuilds = 0;
      var rightBuilds = 0;
      _TrackedChatModel window(void Function() onClose) {
        liveWindows++;
        return _TrackedChatModel(session, () {
          liveWindows--;
          onClose();
        });
      }

      final leftModel = window(() => leftCleanup++);
      final rightModel = window(() => rightCleanup++);
      final left = _ChatWindow('left', leftModel, () => leftBuilds++);
      final right = _ChatWindow('right', rightModel, () => rightBuilds++);
      await tester.pumpWidget(_windows(left, right));

      final response = StreamController<String>(
        onListen: () => liveReplies++,
        onCancel: () {
          liveReplies--;
          cancellations++;
        },
      );
      var replySettled = false;
      unawaited(
        response.done.then((_) {
          replySettled = true;
        }),
      );
      leftModel.edit('keep-$cycle');
      rightModel.edit('send-$cycle');
      expect(rightModel.send((_) => response.stream), isTrue);
      expect(liveReplies, 1);
      expect(leftModel.draft, 'keep-$cycle');
      expect(rightModel.draft, isEmpty);

      var rendered = '';
      Future<void> sendBatch(int batch, {required bool rightVisible}) async {
        final token = '[$cycle:$batch]';
        final before = (leftBuilds, rightBuilds);
        response
          ..add(token)
          ..add('+');
        rendered += '$token+';
        await tester.idle();
        await tester.pump();
        expect(find.text('left $rendered'), findsOneWidget);
        expect(
          find.text('right $rendered'),
          rightVisible ? findsOneWidget : findsNothing,
        );
        expect(
          (leftBuilds, rightBuilds),
          (before.$1 + 1, before.$2 + (rightVisible ? 1 : 0)),
        );
      }

      for (var batch = 0; batch < tokenBatches ~/ 2; batch++) {
        await sendBatch(batch, rightVisible: true);
      }
      await tester.pumpWidget(_windows(left));
      expect((liveWindows, leftCleanup, rightCleanup), (1, 0, 1));
      expect(rightModel.isDisposed, isTrue);
      expect(() => rightModel.draft, throwsStateError);
      await sendBatch(tokenBatches ~/ 2, rightVisible: false);
      expect(liveReplies, 1);

      final reopened = window(() => reopenedCleanup++);
      await tester.pumpWidget(
        _windows(left, _ChatWindow('right', reopened, () => rightBuilds++)),
      );
      expect(find.text('right $rendered'), findsOneWidget);
      expect(reopened.draft, isEmpty);
      reopened.edit('new right draft');
      expect(leftModel.draft, 'keep-$cycle');
      for (var batch = tokenBatches ~/ 2 + 1; batch < tokenBatches; batch++) {
        await sendBatch(batch, rightVisible: true);
      }

      // An event already queued for delivery must not re-populate a logged-out
      // session. The pending login also belongs to the old generation.
      response.add('stale token');
      session.signOut();
      expect(
        (response.hasListener, liveReplies, cancellations),
        (false, 0, cycle + 1),
      );
      response.add('token produced after logout');
      if (cycle.isEven) {
        oldLogin.complete();
      } else {
        oldLogin.completeError(StateError('stale login'));
      }
      var loginSettled = false;
      unawaited(
        pendingLogin.then((_) {
          loginSettled = true;
        }),
      );
      await tester.idle();
      expect((loginSettled, replySettled), (true, true));
      unawaited(response.close());
      await tester.pump();

      expect((liveReplies, cancellations), (0, cycle + 1));
      expect(session.login, isA<SignedOut>());
      expect(session.profile, initialProfile);
      expect(session.cart, isEmpty);
      expect(session.messages, isEmpty);
      expect(session.streaming, isFalse);
      expect(session.streamError, isNull);
      expect(find.byType(_ChatWindow), findsNothing);
      expect(
        (liveWindows, leftCleanup, rightCleanup, reopenedCleanup),
        (0, 1, 1, 1),
      );
      expect(() => leftModel.draft, throwsStateError);
      expect(() => reopened.draft, throwsStateError);
      expect(tester.takeException(), isNull, reason: 'chat cycle $cycle');
    }
    await tester.pumpWidget(const SizedBox());
  });
}

Widget _windows(_ChatWindow left, [_ChatWindow? right]) => Directionality(
  textDirection: TextDirection.ltr,
  child: _SessionWindows(left.model.session, left, right),
);

class _SessionWindows extends SimpleView<DemoSession> {
  const _SessionWindows(super.model, this.left, this.right) : super.borrowed();

  final _ChatWindow left;
  final _ChatWindow? right;

  @override
  Widget build(BuildContext context, DemoSession vm) {
    if (vm.login is SignedOut) return const SizedBox();
    return Column(children: [left, ?right]);
  }
}

class _TrackedChatModel extends ChatWindowModel {
  _TrackedChatModel(super.session, this.onClose);

  final void Function() onClose;

  @override
  void onInit() {
    super.onInit();
    onCleanup(onClose);
  }
}

class _ChatWindow extends SimpleView<ChatWindowModel> {
  _ChatWindow(this.label, this.model, this.onBuild)
    : super(key: ValueKey(label));

  final String label;
  final ChatWindowModel model;
  final void Function() onBuild;

  @override
  ChatWindowModel create() => model;

  @override
  Widget build(BuildContext context, ChatWindowModel vm) {
    onBuild();
    final messages = vm.session.messages;
    return Text('$label ${messages.isEmpty ? '' : messages.last.text}');
  }
}
