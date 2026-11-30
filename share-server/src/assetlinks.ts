/**
 * Android Digital Asset Links для публичного адреса share-server.
 *
 * Android при установке запрашивает
 * `https://<host>/.well-known/assetlinks.json` и связывает https intent-filter
 * приложения с сертификатом подписи. Хост должен совпадать с
 * `PUBLIC_BASE_URL` (wrangler.jsonc) и с `android:host` в AndroidManifest.xml.
 *
 * Отпечаток — SHA-256 релизного сертификата
 * (android/app/player-release.jks, alias `player`). Debug-сертификат сюда не
 * входит: иначе любую debug-сборку с тем же package id можно было бы выдать
 * за обработчика ссылок.
 */
export const PLAYER_PACKAGE_NAME = "io.github.goddammit1.player";

export const PLAYER_RELEASE_CERT_SHA256 =
  "42:C1:33:E7:8E:8E:AF:F3:93:11:8B:63:9F:AA:9A:D9:90:0C:FD:E1:0C:72:AE:31:2D:14:09:C6:44:78:EE:08";

export const ASSET_LINKS = [
  {
    relation: ["delegate_permission/common.handle_all_urls"],
    target: {
      namespace: "android_app",
      package_name: PLAYER_PACKAGE_NAME,
      sha256_cert_fingerprints: [PLAYER_RELEASE_CERT_SHA256],
    },
  },
];
