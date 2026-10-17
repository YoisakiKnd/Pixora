import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:pixora/src/api/client/dio_factory.dart';
import 'package:test/test.dart';

/// 只记录 close 调用方式的假传输层。
class _ClosingAdapter implements HttpClientAdapter {
  final List<bool> closes = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => throw UnimplementedError();

  @override
  void close({bool force = false}) => closes.add(force);
}

/// 回归测试：切换代理不能强制断开进行中的请求。
///
/// 此前 `updateProxy` 用 `close(force: true)`，切代理那一刻所有进行中的
/// 原图下载都会直接失败。
void main() {
  test('切换代理时旧连接池优雅关闭，并换上新连接池', () async {
    final clients = buildPixivClients(throttleInterval: Duration.zero);
    addTearDown(clients.dispose);
    final dios = [clients.oauthDio, clients.apiDio, clients.imageDio];
    final old = [for (final _ in dios) _ClosingAdapter()];
    for (var i = 0; i < dios.length; i++) {
      dios[i].httpClientAdapter = old[i];
    }

    clients.updateProxy('127.0.0.1:7890');

    for (var i = 0; i < dios.length; i++) {
      expect(old[i].closes, [false], reason: '不能 force 关闭进行中的请求');
      expect(dios[i].httpClientAdapter, isNot(same(old[i])));
    }
  });
}
