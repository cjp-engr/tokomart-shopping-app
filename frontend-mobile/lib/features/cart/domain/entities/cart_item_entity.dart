import 'dart:math';

import 'package:equatable/equatable.dart';
import '../../../products/domain/entities/product_entity.dart';

final _lineIdRandom = Random.secure();

/// A new id for a cart line. The server uses it to tell the line the buyer checked out with from one added again
/// later, so it is made when a line is added and never reused.
String newCartLineId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-'
    '${_lineIdRandom.nextInt(1 << 32).toRadixString(36)}-'
    '${_lineIdRandom.nextInt(1 << 32).toRadixString(36)}';

class CartItemEntity extends Equatable {
  /// The id of this line in the cart: kept while the line stays (a new quantity, a selection), new for a line that
  /// was removed and added again. Not part of equality, as it says nothing about what the line holds.
  final String? cartLineId;
  final ProductEntity product;
  final int quantity;
  final ProductVariant? selectedVariant;
  final bool isSelected;

  const CartItemEntity({
    this.cartLineId,
    required this.product,
    required this.quantity,
    this.selectedVariant,
    this.isSelected = true,
  });

  /// Identifies this cart line: the product id, plus the variant label when a variant was chosen.
  /// Two variants of one product are two lines with the same product id, so selection is kept by
  /// this key. A plain product's key is just its id.
  String get lineKey =>
      selectedVariant == null ? product.id : '${product.id}|${selectedVariant!.label}';

  double get rawPrice => selectedVariant?.price ?? product.price;

  double get effectivePrice {
    final v = selectedVariant;
    if (v != null) {
      final d = v.discount;
      return d != null && d > 0 ? v.price * (1 - d / 100) : v.price;
    }
    final d = product.discount;
    if (d == null || d <= 0) return product.price;
    return product.price * (1 - d / 100);
  }

  bool get hasDiscount => (rawPrice - effectivePrice).abs() > 0.001;
  int get effectiveStock => selectedVariant?.stock ?? product.stock;
  double get subtotal => effectivePrice * quantity;

  CartItemEntity copyWith({int? quantity, ProductVariant? selectedVariant, bool? isSelected}) =>
      CartItemEntity(
        cartLineId: cartLineId,
        product: product,
        quantity: quantity ?? this.quantity,
        selectedVariant: selectedVariant ?? this.selectedVariant,
        isSelected: isSelected ?? this.isSelected,
      );

  @override
  List<Object?> get props => [product.id, selectedVariant?.label, quantity, isSelected];
}
