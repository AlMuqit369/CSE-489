import '../models/geo.dart';
import '../models/product.dart';
import 'api_client.dart';

/// The shop catalogue (/api/products). Tests swap in a fake implementation.
abstract class ProductApi {
  /// Listed products of verified shops. [near] adds distances (and sorts
  /// nearest first unless [sort] says otherwise).
  Future<List<Product>> search({
    String query = '',
    ProductCategory? category,
    int? garageId,
    GeoPoint? near,
    double? maxKm,
    bool onSale = false,
    ProductSort? sort,
  });

  Future<Product> details(int id, {GeoPoint? near});
}

class HttpProductApi implements ProductApi {
  HttpProductApi(this._client);

  final ApiClient _client;

  Map<String, String> _near(GeoPoint? p) =>
      p == null ? const {} : {'lat': '${p.latitude}', 'lng': '${p.longitude}'};

  @override
  Future<List<Product>> search({
    String query = '',
    ProductCategory? category,
    int? garageId,
    GeoPoint? near,
    double? maxKm,
    bool onSale = false,
    ProductSort? sort,
  }) async {
    final data = await _client.get('/products', query: {
      'search': query.trim(),
      'category': category?.apiValue ?? '',
      'garage_id': garageId == null ? '' : '$garageId',
      ..._near(near),
      'max_km': maxKm == null ? '' : '$maxKm',
      'on_sale': onSale ? '1' : '',
      'sort': sort?.apiValue ?? '',
    });
    return (data['products'] as List? ?? const [])
        .map((p) => Product.fromJson(p as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<Product> details(int id, {GeoPoint? near}) async {
    final data = await _client.get('/products/$id', query: _near(near));
    return Product.fromJson(data['product'] as Map<String, dynamic>);
  }
}
