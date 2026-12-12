import 'dart:async';

import 'package:simple_vm/simple_vm.dart';

sealed class Login {
  const Login();
}

final class SignedOut extends Login {
  const SignedOut();
}

final class SigningIn extends Login {
  const SigningIn();
}

final class SignedIn extends Login {
  const SignedIn(this.email);

  final String email;
}

final class LoginFailed extends Login {
  const LoginFailed(this.error, this.stack);

  final Object error;
  final StackTrace stack;
}

typedef Profile = ({String name, bool notifications});
typedef Message = ({String author, String text});
typedef Product = ({int id, String name, int price});

const initialProfile = (name: 'Guest', notifications: true);

class DemoSession extends SimpleViewModel {
  final _login = state<Login>(const SignedOut());
  final _profile = state(initialProfile);
  final _cart = state<Map<Product, int>>(const {});
  final _messages = state<List<Message>>(const []);
  final _streaming = state(false);
  final _streamError = state<({Object error, StackTrace stack})?>(null);
  StreamSubscription<String>? _reply;
  int _generation = 0;

  Login get login => _login.value;
  Profile get profile => _profile.value;
  Map<Product, int> get cart => _cart.value;
  List<Message> get messages => _messages.value;
  bool get streaming => _streaming.value;
  Object? get streamError => _streamError.value?.error;

  @override
  void onInit() {
    own(_login);
    own(_profile);
    own(_cart);
    own(_messages);
    own(_streaming);
    own(_streamError);
    onCleanup(() => unawaited(_cancelReply()));
  }

  Future<void> signIn(
    String email,
    Future<void> Function() authenticate,
  ) async {
    final request = ++_generation;
    _login.value = const SigningIn();
    try {
      await authenticate();
      if (isDisposed || request != _generation) return;
      _profile.value = (name: email.split('@').first, notifications: true);
      _login.value = SignedIn(email);
    } catch (error, stack) {
      if (isDisposed || request != _generation) return;
      _login.value = LoginFailed(error, stack);
    }
  }

  void toggleNotifications() {
    _profile.update(
      (profile) => (name: profile.name, notifications: !profile.notifications),
    );
  }

  void add(Product product) {
    _cart.update(
      (cart) => Map.unmodifiable({...cart, product: (cart[product] ?? 0) + 1}),
    );
  }

  void clearCart() => _cart.value = const {};

  void send(String text, Stream<String> response) {
    final message = text.trim();
    if (message.isEmpty || streaming) return;
    _streaming.value = true;
    _streamError.value = null;
    _messages.update(
      (messages) => List.unmodifiable([
        ...messages,
        (author: 'You', text: message),
        (author: 'Assistant', text: ''),
      ]),
    );
    _reply = response.listen(
      (token) {
        if (isDisposed) return;
        _messages.update(
          (messages) => List.unmodifiable([
            ...messages.take(messages.length - 1),
            (author: 'Assistant', text: messages.last.text + token),
          ]),
        );
      },
      onError: (Object error, StackTrace stack) {
        if (isDisposed) return;
        _streamError.value = (error: error, stack: stack);
        _streaming.value = false;
        _reply = null;
      },
      onDone: () {
        if (isDisposed) return;
        _reply = null;
        _streaming.value = false;
      },
      cancelOnError: true,
    );
  }

  void signOut() {
    _generation++;
    unawaited(_cancelReply());
    _streaming.value = false;
    _streamError.value = null;
    _messages.value = const [];
    clearCart();
    _profile.value = initialProfile;
    _login.value = const SignedOut();
  }

  Future<void> _cancelReply() async {
    final subscription = _reply;
    _reply = null;
    if (subscription == null) return;
    try {
      await subscription.cancel();
    } catch (error, stack) {
      // Cancellation can fail after this model is disposed.
      Zone.current.handleUncaughtError(error, stack);
    }
  }
}

class DashboardModel extends SimpleViewModel {
  DashboardModel(this.session);

  final DemoSession session;
  final _count = state(0);
  final _showCart = state(true);

  int get count => _count.value;
  int get doubled => count * 2;
  bool get showCart => _showCart.value;
  int get selectedTotal => showCart
      ? session.cart.values.fold(0, (total, count) => total + count)
      : session.messages.length;

  @override
  void onInit() {
    own(_count);
    own(_showCart);
  }

  void increment() => _count.value++;
  void toggleMetric() => _showCart.value = !_showCart.value;
}

sealed class Payment {
  const Payment();
}

final class PaymentIdle extends Payment {
  const PaymentIdle();
}

final class PaymentProcessing extends Payment {
  const PaymentProcessing();
}

final class PaymentSuccess extends Payment {
  const PaymentSuccess(this.total);

  final int total;
}

final class PaymentFailure extends Payment {
  const PaymentFailure(this.error, this.stack);

  final Object error;
  final StackTrace stack;
}

class ShopModel extends SimpleViewModel {
  ShopModel(this.session, this.catalog);

  final DemoSession session;
  final List<Product> catalog;
  final _query = state('');
  final _matches = state<List<Product>>(const []);
  final _limit = state(pageSize);
  final _searching = state(false);
  final _searchError = state<({Object error, StackTrace stack})?>(null);
  final _payment = state<Payment>(const PaymentIdle());
  final _catalogTotal = state<int?>(null);
  int _request = 0;

  static const pageSize = 20;
  String get query => _query.value;
  bool get searching => _searching.value;
  Object? get searchError => _searchError.value?.error;
  List<Product> get visible => _matches.value.take(_limit.value).toList();
  bool get hasMore => _matches.value.length > _limit.value;
  Payment get payment => _payment.value;
  int? get catalogTotal => _catalogTotal.value;
  int get cartTotal => session.cart.entries.fold(
    0,
    (sum, item) => sum + item.key.price * item.value,
  );

  @override
  void onInit() {
    own(_query);
    own(_matches);
    own(_limit);
    own(_searching);
    own(_searchError);
    own(_payment);
    own(_catalogTotal);
    _matches.value = List.unmodifiable(catalog);
  }

  Future<void> search(
    String query,
    Future<List<Product>> Function(String query) lookup,
  ) async {
    final request = ++_request;
    _query.value = query;
    _limit.value = pageSize;
    _searching.value = true;
    _searchError.value = null;
    try {
      final results = List<Product>.unmodifiable(await lookup(query));
      if (isDisposed || request != _request) return;
      _matches.value = results;
    } catch (error, stack) {
      if (isDisposed || request != _request) return;
      _searchError.value = (error: error, stack: stack);
    } finally {
      if (!isDisposed && request == _request) _searching.value = false;
    }
  }

  void loadMore() {
    if (hasMore) _limit.value += pageSize;
  }

  Future<void> pay(Future<void> Function(int total) charge) async {
    final total = cartTotal;
    if (total == 0 || payment is PaymentProcessing) return;
    final cart = session.cart;
    _payment.value = const PaymentProcessing();
    try {
      await charge(total);
      if (isDisposed || session.isDisposed) return;
      if (identical(cart, session.cart)) session.clearCart();
      _payment.value = PaymentSuccess(total);
    } catch (error, stack) {
      if (isDisposed) return;
      _payment.value = PaymentFailure(error, stack);
    }
  }

  Future<void> summarize(Future<int> Function(List<Product>) calculate) async {
    final result = await calculate(catalog);
    if (!isDisposed) _catalogTotal.value = result;
  }
}

class ChatWindowModel extends SimpleViewModel {
  ChatWindowModel(this.session);

  final DemoSession session;
  final _draft = state('');

  String get draft => _draft.value;

  @override
  void onInit() => own(_draft);

  void edit(String value) => _draft.value = value;

  bool send(Stream<String> Function(String prompt) reply) {
    final text = draft.trim();
    if (text.isEmpty || session.streaming) return false;
    session.send(text, reply(text));
    _draft.value = '';
    return true;
  }
}

int sumProductPrices(List<Product> items) =>
    items.fold(0, (sum, item) => sum + item.price);
