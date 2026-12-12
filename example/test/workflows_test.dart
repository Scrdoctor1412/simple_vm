import 'dart:async';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_vm_example/demo_models.dart';
import 'package:simple_vm_example/main.dart';

const _keyboard = (id: 1, name: 'Keyboard', price: 35);
const _monitor = (id: 2, name: 'Monitor', price: 80);

void main() {
  testWidgets('form validation, sign-in, profile, toggle, and counter', (
    tester,
  ) async {
    await tester.pumpWidget(const SimpleVmExample());
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    expect(find.text('Enter a valid email address'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'sam@example.org');
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.text('sam@example.org'), findsOneWidget);

    await tester.tap(find.text('Dashboard'));
    await tester.pumpAndSettle();
    expect(find.text('sam notifications'), findsOneWidget);
    await tester.tap(find.text('Increment'));
    await tester.pump();
    expect(find.text('Count 1'), findsOneWidget);
    expect(find.text('Doubled 2'), findsOneWidget);
    await tester.tap(find.text('Cart units'));
    await tester.pumpAndSettle();
    expect(find.text('Messages'), findsOneWidget);
  });

  testWidgets('shop searches, adds a product, and pays on another route', (
    tester,
  ) async {
    await tester.pumpWidget(const SimpleVmExample());
    await tester.tap(find.text('Shop'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Product 12');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('First match: Product 12'), findsOneWidget);

    await tester.tap(find.text('Add').first);
    await tester.pump();
    expect(find.text('Checkout · \$15'), findsOneWidget);
    await tester.tap(find.text('Checkout · \$15'));
    await tester.pumpAndSettle();
    expect(find.text('Product 12'), findsOneWidget);
    await tester.tap(find.text('Pay \$15'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Paid \$15'), findsOneWidget);
  });

  testWidgets('closing a chat window preserves the other draft and stream', (
    tester,
  ) async {
    await tester.pumpWidget(const SimpleVmExample());
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();
    final first = find.widgetWithText(TextField, 'Window 1 draft');
    final second = find.widgetWithText(TextField, 'Window 2 draft');
    await tester.enterText(first, 'A shared message');
    await tester.enterText(second, 'My other draft');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send').first);
    await tester.pump();
    expect(find.text('A shared message'), findsNWidgets(2));
    await tester.tap(find.text('Close window 2'));
    await tester.pump();
    expect(second, findsNothing);
    for (var tick = 0; tick < 12; tick++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('local streamed reply'), findsOneWidget);
    await tester.tap(find.text('Open window 2'));
    await tester.pump();
    expect(find.textContaining('local streamed reply'), findsNWidgets(2));
    expect(tester.widget<TextField>(second).controller?.text, isEmpty);
  });

  test(
    'latest search wins and late results cannot change a disposed model',
    () async {
      final session = DemoSession()..initialize();
      final shop = ShopModel(session, [_keyboard, _monitor])..initialize();
      addTearDown(session.dispose);
      expect(shop.visible, [_keyboard, _monitor]);
      final slow = Completer<List<Product>>();
      final fast = Completer<List<Product>>();
      final slowSearch = shop.search('keyboard', (_) => slow.future);
      final fastSearch = shop.search('monitor', (_) => fast.future);
      fast.complete([_monitor]);
      await fastSearch;
      slow.complete([_keyboard]);
      await slowSearch;
      expect(shop.visible, [_monitor]);
      final late = Completer<List<Product>>();
      final lateSearch = shop.search('nearly closed', (_) => late.future);
      shop.dispose();
      late.complete([_keyboard]);
      await lateSearch;
      expect(shop.isDisposed, isTrue);
    },
  );

  test(
    'pagination and native isolate computation return immutable results',
    () async {
      final catalog = List<Product>.generate(
        50,
        (id) => (id: id, name: 'Item $id', price: id + 1),
      );
      final session = DemoSession()..initialize();
      final shop = ShopModel(session, catalog)..initialize();
      addTearDown(session.dispose);
      addTearDown(shop.dispose);
      expect(shop.visible.length, ShopModel.pageSize);
      shop.loadMore();
      shop.loadMore();
      expect(shop.visible.length, catalog.length);
      expect(shop.hasMore, isFalse);
      await shop.summarize(_computeInIsolate);
      expect(shop.catalogTotal, 1275);
    },
    skip: identical(0, 0.0),
  );

  test(
    'logout clears session resources and supersedes a pending login',
    () async {
      var cancelled = false;
      final stream = StreamController<String>(onCancel: () => cancelled = true);
      final session = DemoSession()..initialize();
      addTearDown(session.dispose);
      final pending = Completer<void>();
      final login = session.signIn('sam@example.org', () => pending.future);
      session.add(_monitor);
      session.send('hello', stream.stream);
      expect(session.streaming, isTrue);
      session.signOut();
      pending.complete();
      await login;
      await stream.close();
      expect(cancelled, isTrue);
      expect(session.login, isA<SignedOut>());
      expect(session.profile, initialProfile);
      expect(session.cart, isEmpty);
      expect(session.messages, isEmpty);
      expect(session.streaming, isFalse);
    },
  );

  test('stream and payment errors remain visible in sealed state', () async {
    final session = DemoSession()..initialize();
    final shop = ShopModel(session, [_monitor])..initialize();
    addTearDown(session.dispose);
    addTearDown(shop.dispose);
    session.add(_monitor);
    final error = StateError('service unavailable');
    await shop.pay((_) async => throw error);
    expect(shop.payment, isA<PaymentFailure>());
    expect((shop.payment as PaymentFailure).error, same(error));
    expect((shop.payment as PaymentFailure).stack, isA<StackTrace>());
    expect(session.cart, {_monitor: 1});

    session.send('hello', Stream.error(error));
    await Future<void>.delayed(Duration.zero);
    expect(session.streamError, same(error));
    expect(session.streaming, isFalse);
  });
}

Future<int> _computeInIsolate(List<Product> catalog) =>
    Isolate.run(() => sumProductPrices(catalog));
