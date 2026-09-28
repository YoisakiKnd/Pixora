import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/src/api/auth/auth_callback_bus.dart';
import 'package:pixora/src/api/auth/authorization_launcher.dart';
import 'package:pixora/src/api/auth/pending_auth_store.dart';
import 'package:pixora/src/api/auth/secret_store.dart';
import 'package:pixora/src/api/client/dio_factory.dart';
import 'package:pixora/src/api/pixiv_api.dart';
import 'package:pixora/src/data/account_repository.dart';
import 'package:pixora/src/data/auth/auth_service.dart';
import 'package:pixora/src/data/auth/auth_state.dart';

void main() {
  test('应用内网页打开后立即进入等待授权状态', () async {
    final clients = buildPixivClients();
    final browser = _PendingLauncher();
    final service = AuthService(
      pixivApi: PixivApi(clients),
      repository: _UnusedAccountRepository(),
      pendingAuth: PendingAuthStore(InMemorySecretStore()),
      callbackBus: AuthCallbackBus(_EmptyCallbackSource()),
      browserLauncher: _PendingLauncher(),
    );
    try {
      final authorization = service.beginAuthorization(launcher: browser);
      await browser.opened.future;

      expect(browser.url?.host, 'app-api.pixiv.net');
      expect(service.attempt, isA<AuthAttemptInProgress>());
      expect(
        (service.attempt as AuthAttemptInProgress).stage,
        AuthAttemptStage.waitingForBrowser,
      );

      browser.complete(null);
      await authorization;
    } finally {
      await service.dispose();
      await clients.dispose();
    }
  });
}

class _PendingLauncher implements AuthorizationLauncher {
  final opened = Completer<void>();
  final _result = Completer<Uri?>();
  Uri? url;

  @override
  Future<Uri?> launch(Uri authorizeUrl) {
    url = authorizeUrl;
    opened.complete();
    return _result.future;
  }

  void complete(Uri? value) => _result.complete(value);

  @override
  Future<void> close() async {}
}

class _EmptyCallbackSource implements AuthCallbackSource {
  @override
  Stream<Uri> get uris => const Stream.empty();
}

class _UnusedAccountRepository implements AccountRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
