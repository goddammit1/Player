import { HttpError } from "./http";

/**
 * Двухуровневый лимит: сначала клиент, затем общий бюджет Worker.
 *
 * Порядок важен: отклонённый клиент не расходует общий счётчик, поэтому
 * один источник не может выжечь бюджет всех остальных. Если общий бюджет
 * исчерпан, отказ получает каждый, но это уже защита от распределённой
 * нагрузки, а не от одного IP.
 */
export async function enforceRateLimits(
  perClient: RateLimit,
  global: RateLimit,
  clientKey: string,
  globalKey: string,
  message: string,
): Promise<void> {
  const client = await perClient.limit({ key: clientKey });
  if (!client.success) throw tooMany(message);
  const shared = await global.limit({ key: globalKey });
  if (!shared.success) throw tooMany(message);
}

/**
 * Retries with an already-seen publication id count against the Worker
 * budget but not against the client's publication quota: the atomic dedupe
 * limit charged the client once for that publication.
 */
export async function enforceGlobalLimit(
  global: RateLimit,
  globalKey: string,
  message: string,
): Promise<void> {
  const shared = await global.limit({ key: globalKey });
  if (!shared.success) throw tooMany(message);
}

/** Same 429 contract for the Durable Object admission path. */
export function tooMany(message: string): HttpError {
  return new HttpError(429, message, { "retry-after": "60" });
}
