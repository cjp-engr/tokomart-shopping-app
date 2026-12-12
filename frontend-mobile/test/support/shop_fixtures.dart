import 'package:toko_mart/features/auth/domain/entities/user_entity.dart';
import 'package:toko_mart/features/cart/domain/entities/cart_item_entity.dart';
import 'package:toko_mart/features/follow/domain/entities/public_user_entity.dart';
import 'package:toko_mart/features/products/domain/entities/product_entity.dart';

/// A product with just enough set for the bloc tests.
ProductEntity product({
  String id = 'p1',
  String name = 'Desk Lamp',
  double price = 20,
  int stock = 5,
  double? discount,
  String? sellerId = 's1',
  String? sellerName = 'Shop One',
  String? shippingFee,
  List<ProductVariantAttribute> variantAttributes = const [],
  List<ProductVariant> variants = const [],
}) =>
    ProductEntity(
      id: id,
      name: name,
      description: 'A product',
      price: price,
      category: 'Books',
      image: 'i.png',
      stock: stock,
      rating: 4,
      reviews: 0,
      createdAt: '2026-01-01T00:00:00.000Z',
      discount: discount,
      sellerId: sellerId,
      sellerName: sellerName,
      shippingFee: shippingFee,
      variantAttributes: variantAttributes,
      variants: variants,
    );

/// A variant. By default it has one attribute, Size; pass `attributes` for others (for example Size and Color).
ProductVariant variant({
  String size = 'M',
  Map<String, String>? attributes,
  double price = 30,
  int stock = 3,
  double? discount,
}) =>
    ProductVariant(
      variantId: 'v-${attributes?.values.join('-') ?? size}',
      attributes: attributes ?? {'Size': size},
      price: price,
      stock: stock,
      discount: discount,
    );

CartItemEntity cartLine({
  ProductEntity? p,
  int quantity = 1,
  ProductVariant? v,
  bool isSelected = true,
  String? cartLineId,
}) =>
    CartItemEntity(
      cartLineId: cartLineId,
      product: p ?? product(),
      quantity: quantity,
      selectedVariant: v,
      isSelected: isSelected,
    );

UserEntity user({String id = 'u1', String role = 'buyer'}) => UserEntity(
      id: id,
      email: 'ana@example.com',
      firstName: 'Ana',
      lastName: 'Cruz',
      role: role,
      createdAt: '2026-01-01T00:00:00.000Z',
    );

PublicUserEntity publicUser({String id = 'seller-1', bool isFollowing = false, int followers = 3}) =>
    PublicUserEntity(
      id: id,
      firstName: 'Sam',
      lastName: 'Seller',
      role: 'seller',
      followersCount: followers,
      followingCount: 0,
      isFollowing: isFollowing,
    );
