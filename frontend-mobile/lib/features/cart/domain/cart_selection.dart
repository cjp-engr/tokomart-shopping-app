import 'entities/cart_item_entity.dart';

/// The cart lines that go to checkout: those whose [CartItemEntity.lineKey] is in [selectedKeys],
/// in cart order. An empty selection means the whole cart.
List<CartItemEntity> linesForCheckout(List<CartItemEntity> items, Set<String> selectedKeys) =>
    selectedKeys.isEmpty
        ? items
        : items.where((i) => selectedKeys.contains(i.lineKey)).toList();
