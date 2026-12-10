import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// Atualiza o APK distribuido fora da Play Store, com confirmacao do Android.
/// O APK precisa manter o mesmo packageName E assinatura para preservar dados.
class AppUpdate {
  final String version;
  final int versionCode;
  final String downloadUrl;
  final String sha256Hex;
  final int sizeBytes;

  const AppUpdate({
    required this.version,
    required this.versionCode,
    required this.downloadUrl,
    required this.sha256Hex,
    required this.sizeBytes,
  });
}

enum AppUpdateStatus { available, current, invalidMetadata, unavailable }

class AppUpdateCheck {
  final AppUpdateStatus status;
  final AppUpdate? update;

  const AppUpdateCheck._(this.status, [this.update]);
}

class AppUpdateService {
  static const releaseApi =
    'https://api.github.com/repos/hayslann/Lembreai/releases/tags/teste-android';
  static const trustedDownload =
    'https://github.com/hayslann/Lembreai/releases/download/teste-android/LembreAI.apk';
  static const _maxSize = 350 * 1024 * 1024;
  static const _maxReleaseBytes = 500000;
  static const _maxBuild = 2147483647;

  static final _buildMarker = RegExp(r'(?:^|\s)LEMBREAI_VERSION_CODE=(\S*)');
  static final _nameMarker = RegExp(r'(?:^|\s)LEMBREAI_VERSION_NAME=(\S*)');
  static final _buildToken = RegExp(r'^[0-9]+$');
  static final _nameToken = RegExp(r'^[0-9]+\.[0-9]+\.[0-9]+$');
  static final _digestToken = RegExp(r'^sha256:[0-9a-fA-F]{64}$');
  static final _notePunctuation = RegExp(r'[.,;]$');

  static String? _value(String notes, RegExp marker, RegExp format) {
    final matches = marker.allMatches(notes).toList();
    if (matches.length != 1) return null;
    // O fluxo de publicação termina VERSION_CODE com ponto final.
    final value = matches.single.group(1)!.replaceFirst(_notePunctuation, '');
    return format.hasMatch(value) ? value : null;
  }

  /// Valida a publicação inteira antes de afirmar que não há atualização.
  static AppUpdateCheck classifyRelease(Object? raw, int currentBuild) {
    const invalid = AppUpdateCheck._(AppUpdateStatus.invalidMetadata);
    if (raw is! Map || currentBuild < 1 || currentBuild > _maxBuild ||
        raw['draft'] == true ||
        (raw.containsKey('tag_name') && raw['tag_name'] != 'teste-android')) {
      return invalid;
    }
    final notes = raw['body'];
    final assets = raw['assets'];
    if (notes is! String || assets is! List) return invalid;
    final build = int.tryParse(_value(notes, _buildMarker, _buildToken) ?? '');
    final name = _value(notes, _nameMarker, _nameToken);
    if (build == null || build < 1 || build > _maxBuild || name == null) {
      return invalid;
    }
    final matches = assets.whereType<Map>().where(
      (asset) => asset['name'] == 'LembreAI.apk',
    ).toList();
    if (matches.length != 1) return invalid;
    final apk = matches.single;
    final digest = apk['digest'];
    final size = apk['size'];
    if (apk['browser_download_url'] != trustedDownload ||
        digest is! String || !_digestToken.hasMatch(digest) ||
        size is! int || size < 1000000 || size > _maxSize) {
      return invalid;
    }
    if (build <= currentBuild) {
      return const AppUpdateCheck._(AppUpdateStatus.current);
    }
    return AppUpdateCheck._(
      AppUpdateStatus.available,
      AppUpdate(
        version: name,
        versionCode: build,
        downloadUrl: trustedDownload,
        sha256Hex: digest.substring(7).toLowerCase(),
        sizeBytes: size,
      ),
    );
  }

  /// Compatibilidade com os consumidores que só utilizam atualizações válidas.
  static AppUpdate? parseRelease(Object? raw, int currentBuild) =>
    classifyRelease(raw, currentBuild).update;

  static Future<AppUpdate?> check() async {
    final result = await checkStatus();
    if (result.status == AppUpdateStatus.unavailable ||
        result.status == AppUpdateStatus.invalidMetadata) {
      throw StateError('Não consegui consultar a versão agora.');
    }
    return result.update;
  }

  static Future<AppUpdateCheck> checkStatus({
    int? currentBuild,
    http.Client? client,
  }) async {
    const unavailable = AppUpdateCheck._(AppUpdateStatus.unavailable);
    const invalid = AppUpdateCheck._(AppUpdateStatus.invalidMetadata);
    late final int? installed;
    try {
      installed = currentBuild ??
        int.tryParse((await PackageInfo.fromPlatform()).buildNumber);
    } catch (_) {
      return invalid;
    }
    if (installed == null || installed < 1 || installed > _maxBuild) return invalid;

    late final http.Response response;
    try {
      final uri = Uri.parse(releaseApi);
      const headers = {'Accept': 'application/vnd.github+json'};
      response = await (client == null
        ? http.get(uri, headers: headers)
        : client.get(uri, headers: headers)).timeout(const Duration(seconds: 15));
    } catch (_) {
      return unavailable;
    }
    if (response.statusCode != 200) return unavailable;
    if (response.bodyBytes.length >= _maxReleaseBytes) return invalid;
    try {
      return classifyRelease(jsonDecodeRelease(utf8.decode(response.bodyBytes)), installed);
    } on FormatException {
      return invalid;
    }
  }

  // Dart:convert mantido em funcao especifica para teste puro.
  static Object? jsonDecodeRelease(String text) => jsonDecode(text);

  /// Baixa na pasta temporaria privada, verifica SHA256 antes de instalar.
  /// Usa streaming, sem carregar centenas de MB na memoria.
  static Future<void> downloadAndInstall(AppUpdate version, {
    void Function(double)? onProgress,
  }) async {
    if(version.downloadUrl!=trustedDownload) {
      throw StateError('Origem da atualização não confiável.');
    }
    final folder=await getTemporaryDirectory();
    final file=File('${folder.path}/lembreai-${version.versionCode}.apk');
    if(await file.exists()) await file.delete();
    final client=http.Client();
    try {
      final request=http.Request('GET', Uri.parse(trustedDownload));
      final response=await client.send(request).timeout(const Duration(seconds:30));
      if(response.statusCode!=200) {
        throw StateError('Não consegui baixar a atualização.');
      }
      final sink=file.openWrite();
      var received=0;
      try {
        await for(final part in response.stream.timeout(
            const Duration(seconds:60))) {
          received+=part.length;
          if(received>_maxSize) throw StateError('APK acima do limite.');
          sink.add(part);
          onProgress?.call((received/version.sizeBytes).clamp(0.0,1.0).toDouble());
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      if(received!=version.sizeBytes) {
        throw StateError('O download ficou incompleto.');
      }
      final actual=(await sha256.bind(file.openRead()).first).toString();
      if(actual!=version.sha256Hex) {
        throw StateError('A verificação de segurança do APK falhou.');
      }
      onProgress?.call(1.0);
      final result=await OpenFilex.open(file.path,
        type:'application/vnd.android.package-archive');
      if(result.type!=ResultType.done) {
        throw StateError('O Android não abriu o instalador. '
          'Detalhe: ${result.message}. Confira a permissão para instalar '
          'aplicativos dessa origem.');
      }
    } finally {
      client.close();
      // Nao apagamos aqui porque o instalador abre o arquivo depois.
    }
  }
}
