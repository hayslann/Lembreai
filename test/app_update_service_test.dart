import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../lib/app_update_service.dart';

Map<String,dynamic> release({int build=6,String? url,String? digest}) => {
  'tag_name':'teste-android',
  'draft':false,
  'body':'LembreAI beta. LEMBREAI_VERSION_NAME=0.6.0 '
    'LEMBREAI_VERSION_CODE=$build. O Android requer a mesma assinatura.',
  'assets':[
    {'name':'LembreAI.apk',
     'browser_download_url':url??AppUpdateService.trustedDownload,
     'size':45000000,
     'digest':digest ?? ('sha256:' + 'a'.padRight(64, 'a'))}
  ],
};

void main(){
  test('tem atualizacao apenas se versao remota maior',(){
    expect(AppUpdateService.parseRelease(release(),5)?.versionCode,6);
    expect(AppUpdateService.parseRelease(release(),6),isNull);
    expect(AppUpdateService.parseRelease(release(),7),isNull);
  });
  test('nunca baixa um APK fora do repositorio oficial',(){
    expect(AppUpdateService.parseRelease(
      release(url:'https://evil.example/LembreAI.apk'),5),isNull);
  });
  test('rejeita digest ausente ou invalido',(){
    expect(AppUpdateService.parseRelease(release(digest:'sha256:123'),5),isNull);
    expect(AppUpdateService.parseRelease({'body':'outdated','assets':[]},5),isNull);
  });
  test('não informa versão atual quando o APK já não tem digest válido', () {
    final result = AppUpdateService.classifyRelease(release(digest:'sha256:123'), 6);
    expect(result.status, AppUpdateStatus.invalidMetadata);
    expect(result.update, isNull);
  });
  test('marcadores ambíguos, incorretos ou APK duplicado impedem a oferta', () {
    for (final body in [
      'LEMBREAI_VERSION_CODE=6.2 LEMBREAI_VERSION_NAME=0.6.0',
      'LEMBREAI_VERSION_CODE=6 LEMBREAI_VERSION_NAME=0.6.0-beta',
      'LEMBREAI_VERSION_CODE= LEMBREAI_VERSION_CODE=6 LEMBREAI_VERSION_NAME=0.6.0',
    ]) {
      expect(AppUpdateService.classifyRelease(release()..['body'] = body, 5).status,
        AppUpdateStatus.invalidMetadata);
    }
    final raw = release();
    (raw['assets'] as List).add((raw['assets'] as List).first);
    expect(AppUpdateService.classifyRelease(raw, 5).status, AppUpdateStatus.invalidMetadata);
  });
  test('oferece v19 ao código 18 usando o canal oficial', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), AppUpdateService.releaseApi);
      expect(request.headers['accept'], 'application/vnd.github+json');
      return http.Response(jsonEncode(release(build: 19)), 200);
    });
    addTearDown(client.close);
    final result = await AppUpdateService.checkStatus(currentBuild: 18, client: client);
    expect(result.status, AppUpdateStatus.available);
    expect(result.update?.versionCode, 19);
  });
  test('a publicação válida da v19 informa que o código 19 já está atual', () async {
    final client = MockClient((_) async => http.Response(jsonEncode(release(build: 19)), 200));
    addTearDown(client.close);
    final result = await AppUpdateService.checkStatus(currentBuild: 19, client: client);
    expect(result.status, AppUpdateStatus.current);
    expect(result.update, isNull);
  });
  test('200 com metadados incompletos ou JSON inválido não indica versão atual', () async {
    for (final body in ['{', jsonEncode({'body': 'Processando…', 'assets': []})]) {
      final client = MockClient((_) async => http.Response(body, 200, headers: {'content-type':'application/json; charset=utf-8'}));
      addTearDown(client.close);
      final result = await AppUpdateService.checkStatus(currentBuild: 19, client: client);
      expect(result.status, AppUpdateStatus.invalidMetadata);
      expect(result.update, isNull);
    }
  });
  test('falha de conexão ou resposta 503 fica distinta de metadados inválidos', () async {
    final offline = MockClient((_) async => throw http.ClientException('offline'));
    final busy = MockClient((_) async => http.Response('Servidor indisponível', 503, headers: {'content-type':'text/plain; charset=utf-8'}));
    addTearDown(offline.close);
    addTearDown(busy.close);
    for (final client in [offline, busy]) {
      final result = await AppUpdateService.checkStatus(currentBuild: 19, client: client);
      expect(result.status, AppUpdateStatus.unavailable);
      expect(result.update, isNull);
    }
  });
}
