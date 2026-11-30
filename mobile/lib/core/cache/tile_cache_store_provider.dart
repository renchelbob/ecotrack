import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';

abstract interface class TileCacheStoreProvider() {
  CacheStore get tileCacheStore;
}
