import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_vm/simple_vm.dart';

import 'demo_models.dart';

void main() => runApp(const SimpleVmExample());

class SimpleVmExample extends StatelessWidget {
  const SimpleVmExample({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'SimpleVM',
    theme: ThemeData(colorSchemeSeed: const Color(0xFF176B65)),
    home: const _Home(),
  );
}

class _Home extends SimpleView<DemoSession> {
  const _Home();

  @override
  DemoSession create() => DemoSession();

  @override
  Widget build(BuildContext context, DemoSession vm) => Scaffold(
    appBar: AppBar(title: const Text('SimpleVM')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const _Account(),
        ListTile(
          title: const Text('Dashboard'),
          subtitle: const Text('Counter, profile, and shared metrics'),
          onTap: () => _open(context, _Dashboard(vm)),
        ),
        ListTile(
          title: const Text('Shop'),
          subtitle: const Text('Search, cart, and checkout'),
          onTap: () => _open(context, _Shop(vm)),
        ),
        ListTile(
          title: const Text('Chat'),
          subtitle: const Text('Streaming replies shared by two windows'),
          onTap: () => _open(context, _Chat(vm)),
        ),
      ],
    ),
  );
}

void _open(BuildContext context, Widget screen) {
  unawaited(
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => screen)),
  );
}

class _Account extends SimpleComponent<DemoSession> {
  const _Account();

  @override
  Widget build(BuildContext context, DemoSession vm) => switch (vm.login) {
    SignedOut() => _LoginForm(vm),
    SigningIn() => const LinearProgressIndicator(),
    SignedIn(:final email) => ListTile(
      title: Text(vm.profile.name),
      subtitle: Text(email),
      trailing: TextButton(
        onPressed: vm.signOut,
        child: const Text('Sign out'),
      ),
    ),
    LoginFailed(:final error) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Text('Sign-in failed. $error'), _LoginForm(vm)],
    ),
  };
}

class _LoginForm extends StatefulWidget {
  const _LoginForm(this.session);

  final DemoSession session;

  @override
  State<_LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<_LoginForm> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Demo email'),
          validator: (value) =>
              RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                  .hasMatch(value?.trim() ?? '')
              ? null
              : 'Enter a valid email address',
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            final email = _email.text.trim();
            unawaited(
              widget.session.signIn(email, () async {
                await Future<void>.delayed(const Duration(milliseconds: 180));
                if (email.startsWith('fail@')) {
                  throw const FormatException('Use a different demo email.');
                }
              }),
            );
          },
          child: const Text('Sign in'),
        ),
      ],
    ),
  );
}

class _Dashboard extends SimpleView<DashboardModel> {
  const _Dashboard(this.session);

  final DemoSession session;

  @override
  DashboardModel create() => DashboardModel(session);

  @override
  Widget build(BuildContext context, DashboardModel vm) => Scaffold(
    appBar: AppBar(title: const Text('Dashboard')),
    body: const Padding(
      padding: EdgeInsets.all(16),
      child: Column(children: [_Counter(), _Metric(), _Profile()]),
    ),
  );
}

class _Counter extends SimpleComponent<DashboardModel> {
  const _Counter();

  @override
  Widget build(BuildContext context, DashboardModel vm) => ListTile(
    title: Text('Count ${vm.count}'),
    subtitle: Text('Doubled ${vm.doubled}'),
    trailing: TextButton(
      onPressed: vm.increment,
      child: const Text('Increment'),
    ),
  );
}

class _Metric extends SimpleComponent<DashboardModel> {
  const _Metric();

  @override
  Widget build(BuildContext context, DashboardModel vm) => SwitchListTile(
    title: Text(vm.showCart ? 'Cart units' : 'Messages'),
    subtitle: Text('${vm.selectedTotal}'),
    value: vm.showCart,
    onChanged: (_) => vm.toggleMetric(),
  );
}

class _Profile extends SimpleComponent<DashboardModel> {
  const _Profile();

  @override
  Widget build(BuildContext context, DashboardModel vm) => SwitchListTile(
    title: Text('${vm.session.profile.name} notifications'),
    value: vm.session.profile.notifications,
    onChanged: (_) => vm.session.toggleNotifications(),
  );
}

final _catalog = List<Product>.unmodifiable(
  List.generate(
    10000,
    (id) => (id: id, name: 'Product ${id + 1}', price: 4 + id % 20),
  ),
);

class _Shop extends SimpleView<ShopModel> {
  const _Shop(this.session);

  final DemoSession session;

  @override
  ShopModel create() => ShopModel(session, _catalog);

  @override
  Widget build(BuildContext context, ShopModel vm) => Scaffold(
    appBar: AppBar(title: const Text('Shop')),
    body: const Padding(
      padding: EdgeInsets.all(16),
      child: Column(
        children: [
          _ShopSearch(),
          Expanded(child: _ProductList()),
          _CartLink(),
        ],
      ),
    ),
  );
}

class _ShopSearch extends SimpleComponent<ShopModel> {
  const _ShopSearch();

  @override
  Widget build(BuildContext context, ShopModel vm) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextField(
        decoration: const InputDecoration(labelText: 'Find products'),
        onChanged: (query) => unawaited(
          vm.search(query, (query) async {
            await Future<void>.delayed(
              Duration(milliseconds: query.length < 3 ? 300 : 100),
            );
            final needle = query.trim().toLowerCase();
            return vm.catalog
                .where((item) => item.name.toLowerCase().contains(needle))
                .toList();
          }),
        ),
      ),
      if (vm.searching) const LinearProgressIndicator(),
      if (vm.searchError case final error?) Text('Search failed. $error'),
      if (!vm.searching && vm.query.isNotEmpty && vm.visible.isNotEmpty)
        Text('First match: ${vm.visible.first.name}'),
      TextButton(
        onPressed: () => unawaited(
          vm.summarize((products) => compute(sumProductPrices, products)),
        ),
        child: Text(switch (vm.catalogTotal) {
          final total? => 'Catalog value: \$$total',
          null => 'Calculate catalog value',
        }),
      ),
    ],
  );
}

class _ProductList extends SimpleComponent<ShopModel> {
  const _ProductList();

  @override
  Widget build(BuildContext context, ShopModel vm) {
    final products = vm.visible;
    final hasMore = vm.hasMore;
    if (products.isEmpty) return const Center(child: Text('No products found'));
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 && notification.metrics.extentAfter < 120) {
          vm.loadMore();
        }
        return false;
      },
      child: ListView.builder(
        itemCount: products.length + (hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == products.length) {
            return TextButton(
              onPressed: vm.loadMore,
              child: const Text('Load more'),
            );
          }
          final product = products[index];
          return ListTile(
            title: Text(product.name),
            subtitle: Text('\$${product.price}'),
            trailing: TextButton(
              onPressed: () => vm.session.add(product),
              child: const Text('Add'),
            ),
          );
        },
      ),
    );
  }
}

class _CartLink extends SimpleComponent<ShopModel> {
  const _CartLink();

  @override
  Widget build(BuildContext context, ShopModel vm) => FilledButton(
    onPressed: vm.cartTotal == 0 ? null : () => _open(context, _Checkout(vm)),
    child: Text('Checkout · \$${vm.cartTotal}'),
  );
}

class _Checkout extends SimpleView<ShopModel> {
  const _Checkout(super.model) : super.borrowed();

  @override
  Widget build(BuildContext context, ShopModel vm) => Scaffold(
    appBar: AppBar(title: const Text('Checkout')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final item in vm.session.cart.entries)
          ListTile(
            title: Text(item.key.name),
            trailing: Text('×${item.value}'),
          ),
        switch (vm.payment) {
          PaymentIdle() => const SizedBox.shrink(),
          PaymentProcessing() => const LinearProgressIndicator(),
          PaymentSuccess(:final total) => Text('Paid \$$total'),
          PaymentFailure(:final error) => Text('Payment failed. $error'),
        },
        FilledButton(
          onPressed: vm.cartTotal == 0 || vm.payment is PaymentProcessing
              ? null
              : () => unawaited(
                  vm.pay(
                    (_) =>
                        Future<void>.delayed(const Duration(milliseconds: 250)),
                  ),
                ),
          child: Text('Pay \$${vm.cartTotal}'),
        ),
      ],
    ),
  );
}

class _Chat extends StatefulWidget {
  const _Chat(this.session);

  final DemoSession session;

  @override
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends State<_Chat> {
  bool _secondWindow = true;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Chat'),
      actions: [
        TextButton(
          onPressed: () => setState(() => _secondWindow = !_secondWindow),
          child: Text(_secondWindow ? 'Close window 2' : 'Open window 2'),
        ),
      ],
    ),
    body: Column(
      children: [
        Expanded(child: _ChatWindow(widget.session, 'Window 1')),
        if (_secondWindow) ...[
          const Divider(),
          Expanded(child: _ChatWindow(widget.session, 'Window 2')),
        ],
      ],
    ),
  );
}

class _ChatWindow extends SimpleView<ChatWindowModel> {
  const _ChatWindow(this.session, this.title);

  final DemoSession session;
  final String title;

  @override
  ChatWindowModel create() => ChatWindowModel(session);

  @override
  Widget build(BuildContext context, ChatWindowModel vm) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title),
        const Expanded(child: _Messages()),
        _Composer(vm: vm, title: title),
      ],
    ),
  );
}

class _Messages extends SimpleComponent<ChatWindowModel> {
  const _Messages();

  @override
  Widget build(BuildContext context, ChatWindowModel vm) {
    final messages = vm.session.messages;
    return ListView.builder(
      primary: false,
      itemCount: messages.length,
      itemBuilder: (_, index) {
        final message = messages[index];
        return ListTile(
          title: Text(message.author),
          subtitle: Text(message.text.isEmpty ? '…' : message.text),
        );
      },
    );
  }
}

class _Composer extends StatefulWidget {
  const _Composer({required this.vm, required this.title});

  final ChatWindowModel vm;
  final String title;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  late final _text = TextEditingController(text: widget.vm.draft);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _text,
    onChanged: widget.vm.edit,
    decoration: InputDecoration(
      labelText: '${widget.title} draft',
      suffixIcon: _SendButton(onSent: _text.clear),
    ),
  );
}

class _SendButton extends SimpleComponent<ChatWindowModel> {
  const _SendButton({required this.onSent});

  final VoidCallback onSent;

  @override
  Widget build(BuildContext context, ChatWindowModel vm) {
    final streaming = vm.session.streaming;
    final error = vm.session.streamError;
    return TextButton(
      onPressed: streaming || vm.draft.trim().isEmpty
          ? null
          : () {
              if (vm.send(_demoReply)) onSent();
            },
      child: Text(
        streaming
            ? 'Replying…'
            : error == null
            ? 'Send'
            : 'Resend',
      ),
    );
  }
}

Stream<String> _demoReply(String prompt) async* {
  for (final word in 'This is a local streamed reply to "$prompt".'.split(
    ' ',
  )) {
    await Future<void>.delayed(const Duration(milliseconds: 90));
    yield '$word ';
  }
}
