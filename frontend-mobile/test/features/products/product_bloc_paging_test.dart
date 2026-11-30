import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:toko_mart/features/products/domain/entities/product_entity.dart';
import 'package:toko_mart/features/products/domain/repositories/product_repository.dart';
import 'package:toko_mart/features/products/presentation/bloc/product_bloc.dart';
import 'package:toko_mart/features/products/presentation/bloc/product_event.dart';
import 'package:toko_mart/features/products/presentation/bloc/product_state.dart';

import '../../support/shop_fixtures.dart';

class MockProductRepository extends Mock implements ProductRepository {}

// Paging on the product list (REQ-CAT-11; TC-621, TC-624). A page holds 20 products, and a page
// shorter than that is the last one.
void main() {
  late MockProductRepository repo;

  List<ProductEntity> page(int count, {String prefix = 'p'}) =>
      List.generate(count, (i) => product(id: '$prefix$i'));

  /// Answers every request with `pages[pageNumber]`, or an empty page when there is none.
  void serve(Map<int, List<ProductEntity>> pages, {Duration delay = Duration.zero}) {
    when(() => repo.getProducts(
          search: any(named: 'search'),
          category: any(named: 'category'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
          limit: any(named: 'limit'),
        )).thenAnswer((i) async {
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      return pages[i.namedArguments[#page] as int] ?? <ProductEntity>[];
    });
  }

  setUp(() => repo = MockProductRepository());

  ProductBloc build() => ProductBloc(repo);

  group('the first page decides whether there is a next one (TC-621)', () {
    for (final c in [(19, false), (20, true), (0, false)]) {
      blocTest<ProductBloc, ProductState>(
        '${c.$1} products on page 1: hasMore is ${c.$2}',
        setUp: () => serve({1: page(c.$1)}),
        build: build,
        act: (bloc) => bloc.add(ProductsLoadRequested()),
        verify: (bloc) {
          expect(bloc.state.status, ProductStatus.success);
          expect(bloc.state.products, hasLength(c.$1));
          expect(bloc.state.hasMore, c.$2);
          expect(bloc.state.currentPage, 1);
        },
      );
    }

    blocTest<ProductBloc, ProductState>(
      'asks for page 1 with a limit of 20, and passes the filters on',
      setUp: () => serve({1: page(3)}),
      build: build,
      act: (bloc) => bloc.add(ProductsLoadRequested(search: 'lamp', category: 'Home', sortBy: 'price_asc')),
      verify: (bloc) {
        verify(() => repo.getProducts(search: 'lamp', category: 'Home', sort: 'price_asc', page: 1, limit: 20)).called(1);
        expect(bloc.state.activeCategory, 'Home');
        expect(bloc.state.searchQuery, 'lamp');
        expect(bloc.state.activeSortBy, 'price_asc');
      },
    );

    blocTest<ProductBloc, ProductState>(
      'a failed load reports the error and keeps no stale paging flags',
      setUp: () => when(() => repo.getProducts(
            search: any(named: 'search'),
            category: any(named: 'category'),
            sort: any(named: 'sort'),
            page: any(named: 'page'),
            limit: any(named: 'limit'),
          )).thenAnswer((_) async => throw 'No internet connection.'),
      build: build,
      act: (bloc) => bloc.add(ProductsLoadRequested()),
      verify: (bloc) {
        expect(bloc.state.status, ProductStatus.failure);
        expect(bloc.state.errorMessage, 'No internet connection.');
      },
    );
  });

  group('loading more (TC-621, TC-624)', () {
    blocTest<ProductBloc, ProductState>(
      'scrolling to the end appends page 2 after page 1 and moves on to page 2',
      setUp: () => serve({1: page(20), 2: page(20, prefix: 'q')}),
      build: build,
      act: (bloc) async {
        bloc.add(ProductsLoadRequested());
        await Future<void>.delayed(Duration.zero);
        bloc.add(ProductsLoadMoreRequested());
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        expect(bloc.state.products, hasLength(40));
        expect(bloc.state.products.first.id, 'p0');
        expect(bloc.state.products[20].id, 'q0');
        expect(bloc.state.currentPage, 2);
        expect(bloc.state.hasMore, isTrue);
        expect(bloc.state.isLoadingMore, isFalse);
      },
    );

    blocTest<ProductBloc, ProductState>(
      'keeps the search, category and sort of the first page when it loads the next one',
      setUp: () => serve({1: page(20), 2: page(5, prefix: 'q')}),
      build: build,
      act: (bloc) async {
        bloc.add(ProductsLoadRequested(search: 'lamp', category: 'Home', sortBy: 'price_asc'));
        await Future<void>.delayed(Duration.zero);
        bloc.add(ProductsLoadMoreRequested());
      },
      wait: const Duration(milliseconds: 50),
      verify: (_) =>
          verify(() => repo.getProducts(search: 'lamp', category: 'Home', sort: 'price_asc', page: 2, limit: 20)).called(1),
    );

    blocTest<ProductBloc, ProductState>(
      'a last page shorter than 20 ends the paging, and a later scroll does not ask again (TC-624)',
      setUp: () => serve({1: page(20), 2: page(7, prefix: 'q')}),
      build: build,
      act: (bloc) async {
        bloc.add(ProductsLoadRequested());
        await Future<void>.delayed(Duration.zero);
        bloc.add(ProductsLoadMoreRequested());
        await Future<void>.delayed(const Duration(milliseconds: 20));
        bloc.add(ProductsLoadMoreRequested());
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        expect(bloc.state.products, hasLength(27));
        expect(bloc.state.hasMore, isFalse);
        verifyNever(() => repo.getProducts(
              search: any(named: 'search'),
              category: any(named: 'category'),
              sort: any(named: 'sort'),
              page: 3,
              limit: any(named: 'limit'),
            ));
      },
    );

    blocTest<ProductBloc, ProductState>(
      'does nothing when the first page was already the last',
      setUp: () => serve({1: page(3)}),
      build: build,
      seed: () => ProductState(status: ProductStatus.success, products: page(3), hasMore: false),
      act: (bloc) => bloc.add(ProductsLoadMoreRequested()),
      expect: () => <ProductState>[],
      verify: (_) => verifyNever(() => repo.getProducts(
            search: any(named: 'search'),
            category: any(named: 'category'),
            sort: any(named: 'sort'),
            page: any(named: 'page'),
            limit: any(named: 'limit'),
          )),
    );

    blocTest<ProductBloc, ProductState>(
      'two quick scrolls ask for the next page once, not twice',
      setUp: () => serve({2: page(20, prefix: 'q')}, delay: const Duration(milliseconds: 10)),
      build: build,
      seed: () => ProductState(status: ProductStatus.success, products: page(20)),
      act: (bloc) => bloc
        ..add(ProductsLoadMoreRequested())
        ..add(ProductsLoadMoreRequested()),
      wait: const Duration(milliseconds: 60),
      verify: (bloc) {
        verify(() => repo.getProducts(
              search: any(named: 'search'),
              category: any(named: 'category'),
              sort: any(named: 'sort'),
              page: 2,
              limit: any(named: 'limit'),
            )).called(1);
        expect(bloc.state.products, hasLength(40));
      },
    );

    blocTest<ProductBloc, ProductState>(
      'a failed next page keeps the products already shown and lets the buyer scroll again',
      setUp: () => when(() => repo.getProducts(
            search: any(named: 'search'),
            category: any(named: 'category'),
            sort: any(named: 'sort'),
            page: any(named: 'page'),
            limit: any(named: 'limit'),
          )).thenAnswer((_) async => throw 'Server error'),
      build: build,
      seed: () => ProductState(status: ProductStatus.success, products: page(20)),
      act: (bloc) => bloc.add(ProductsLoadMoreRequested()),
      verify: (bloc) {
        expect(bloc.state.products, hasLength(20));
        expect(bloc.state.isLoadingMore, isFalse);
        expect(bloc.state.hasMore, isTrue);
        expect(bloc.state.currentPage, 1);
        expect(bloc.state.status, ProductStatus.success);
      },
    );
  });

  group('a new search or filter starts again from page 1 (TC-624)', () {
    blocTest<ProductBloc, ProductState>(
      'resets the page, the paging flags and the products',
      setUp: () => serve({1: page(4, prefix: 'n')}),
      build: build,
      seed: () => ProductState(
        status: ProductStatus.success,
        products: page(40),
        currentPage: 2,
        hasMore: false,
      ),
      act: (bloc) => bloc.add(ProductsLoadRequested(category: 'Books')),
      verify: (bloc) {
        expect(bloc.state.products.map((p) => p.id), ['n0', 'n1', 'n2', 'n3']);
        expect(bloc.state.currentPage, 1);
        expect(bloc.state.hasMore, isFalse); // 4 < 20, so this list has only one page
        expect(bloc.state.isLoadingMore, isFalse);
        expect(bloc.state.activeCategory, 'Books');
      },
    );
  });
}
