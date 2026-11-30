import assetLinks from "../assetlinks.json";

/**
 * Android Digital Asset Links для публичного адреса share-server.
 *
 * Canonical source: share-server/assetlinks.json. The file is also parsed by
 * tools/release_id_guard.ps1 and tools/check_applinks.ps1, so the Worker, the
 * build guard and the live check validate the same bytes.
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
export const ASSET_LINKS = assetLinks;

export const PLAYER_PACKAGE_NAME = ASSET_LINKS[0].target.package_name;

export const PLAYER_RELEASE_CERT_SHA256 =
  ASSET_LINKS[0].target.sha256_cert_fingerprints[0];
