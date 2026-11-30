/** Заголовок, который Yandex API Gateway добавляет/перезаписывает сам. */
const GATEWAY_IP_HEADER = "x-real-remote-address";
/** Секрет шлюза: его значение задаётся переменной спецификации. */
const GATEWAY_TOKEN_HEADER = "x-gateway-token";
/** Значения, означающие «защита на шлюзе ещё не настроена». */
const DISABLED_TOKENS = new Set(["", "unset"]);

export interface ClientIpEnv {
  /**
   * Общий секрет Worker и Yandex API Gateway. Пусто/`unset` — доверять
   * заголовкам шлюза нельзя, работаем по `CF-Connecting-IP` напрямую.
   */
  GATEWAY_TOKEN?: string;
}

/**
 * IP клиента для лимитеров.
 *
 * Напрямую Cloudflare видит реальный адрес в `CF-Connecting-IP`. За Yandex
 * API Gateway все запросы приходят с адреса шлюза, поэтому шлюз передаёт
 * исходный адрес в `X-Real-Remote-Address`. Этому заголовку можно верить
 * только вместе с секретом `X-Gateway-Token`: иначе любой клиент подставил бы
 * чужой IP и обошёл лимит.
 *
 * Если клиент сам прислал `X-Forwarded-For`, шлюз дописывает реальный адрес
 * последним, поэтому берём последнее значение, а не первое.
 */
export function clientIp(request: Request, env: ClientIpEnv): string {
  if (isTrustedGateway(request, env)) {
    const gatewayIp = lastAddress(request.headers.get(GATEWAY_IP_HEADER));
    if (gatewayIp !== null) return gatewayIp;
  }
  return normalizeIp(request.headers.get("cf-connecting-ip")) ?? "local";
}

/**
 * True only when the request carries the shared gateway secret and a valid
 * gateway-provided client address. Used to trust proxy-only headers such as
 * `X-Upload-Attempt` without letting direct clients spoof them.
 */
export function isTrustedGateway(request: Request, env: ClientIpEnv): boolean {
  const expected = (env.GATEWAY_TOKEN ?? "").trim();
  if (DISABLED_TOKENS.has(expected)) return false;
  const supplied = request.headers.get(GATEWAY_TOKEN_HEADER);
  if (supplied === null || !constantTimeEqual(supplied.trim(), expected)) return false;
  return lastAddress(request.headers.get(GATEWAY_IP_HEADER)) !== null;
}

function lastAddress(header: string | null): string | null {
  if (header === null) return null;
  const values = header.split(",");
  return normalizeIp(values[values.length - 1] ?? null);
}

/**
 * Принимает IPv4 и IPv6 без порта/зоны. Возвращает нормализованную строку
 * или null. Полная канонизация IPv6 не нужна: адрес приходит от шлюза в
 * одном и том же виде, а лимитер сравнивает строки.
 */
export function normalizeIp(raw: string | null | undefined): string | null {
  if (raw === null || raw === undefined) return null;
  const value = raw.trim();
  if (value.length === 0 || value.length > 45) return null;
  if (value.includes(":")) {
    if (/[[\]/]/.test(value)) return null;
    if (!/^[0-9a-fA-F:.]+$/.test(value)) return null;
    if ((value.match(/:/g)?.length ?? 0) < 2) return null;
    return value.toLowerCase();
  }
  const parts = value.split(".");
  if (parts.length !== 4) return null;
  for (const part of parts) {
    if (!/^\d{1,3}$/.test(part)) return null;
    if (Number(part) > 255) return null;
  }
  return value;
}

/**
 * Сравнение без раннего выхода по содержимому. Длина секрета не секрет,
 * поэтому отдельная проверка длины допустима.
 */
function constantTimeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
