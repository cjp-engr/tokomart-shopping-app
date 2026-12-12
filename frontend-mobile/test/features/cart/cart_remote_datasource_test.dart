import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toko_mart/features/cart/data/cart_remote_datasource.dart';
import 'package:toko_mart/features/cart/domain/entities/cart_item_entity.dart';

import '../../support/shop_fixtures.dart';

/// Answers every request with one JSON body and remembers what it was sent.
class _Server implements HttpClientAdapter {
  _Server(this.body);
  final Map<String, dynamic> body;
  final sent = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    sent.add(options);
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> serverLine({String? cartLineId}) => {
      if (cartLineId != null) 'cartLineId': cartLineId,
      'product': {'_id': 'p1', 'name': 'Mug', 'price': 20, 'stock': 5, 'images': <String>[], 'category': 'Home'},
      'price': 20,
      'quantity': 2,
      'isSelected': true,
    };

// The cart API from the app's side: the id of each line goes to the server with every sync and comes back with
// every load, so the line keeps its identity across devices.
void main() {
  CartRemoteDataSource sourceFor(_Server server) =>
      CartRemoteDataSource(Dio(BaseOptions(baseUrl: 'http://cart.test'))..httpClientAdapter = server);

  test('sends the id of every line with the whole cart', () async {
    final server = _Server({'success': true, 'sellers': <dynamic>[]});

    await sourceFor(server).syncCart([
      CartItemEntity(cartLineId: 'line-a', product: product(stock: 5), quantity: 2),
      cartLine(p: product(id: 'b', stock: 5)), // a line without an id sends none
    ]);

    final items = (server.sent.single.data as Map)['items'] as List;
    expect(items.map((i) => (i as Map)['cartLineId']), ['line-a', null]);
    expect((items.first as Map)['productId'], 'p1');
  });

  test('keeps the id the server holds for a line', () async {
    final server = _Server({'success': true, 'sellers': [{'sellerId': 's1', 'items': [serverLine(cartLineId: 'line-a')]}]});

    final lines = await sourceFor(server).getCart();

    expect(lines.single.cartLineId, 'line-a');
  });

  test('does not make up an id for a line the server holds without one: the server makes the ids of lines it saved earlier', () async {
    final server = _Server({'success': true, 'sellers': [{'sellerId': 's1', 'items': [serverLine(), serverLine()]}]});

    final lines = await sourceFor(server).getCart();

    // An id made here would be one the server never saw, and it would not accept it for a line it already has.
    expect(lines.map((l) => l.cartLineId), everyElement(isNull));
  });
}
