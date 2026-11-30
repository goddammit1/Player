import { DurableObject } from "cloudflare:workers";

/**
 * Одно решение о допуске повторяется всем попыткам публикации. Прокси
 * укладывает восемь попыток в 30 с шлюза, поэтому двух минут хватает с
 * запасом; после отказа клиент повторяет публикацию с новым upload id.
 */
export const ADMISSION_TTL_MS = 2 * 60_000;

export interface AdmissionEnv {
  UPLOAD_LIMITER: RateLimit;
}

interface Decision {
  allowed: boolean;
  expiresAt: number;
}

/**
 * Один объект на пару «IP клиента + id публикации».
 *
 * Rate Limiting API обновляет счётчики асинхронно: две проверки одного ключа
 * могут обе получить `success: true`, прежде чем встретятся. Прокси
 * использует один `x-upload-id` на все попытки, поэтому все они приходят в
 * один Durable Object. `blockConcurrencyWhile` сериализует решения: клиентский
 * лимитер вызывается ровно один раз, а результат — и допуск, и отказ —
 * сохраняется и повторяется даже если ответ Worker потерялся по пути.
 */
export class UploadAdmission extends DurableObject<AdmissionEnv> {
  async decide(ip: string): Promise<boolean> {
    return this.ctx.blockConcurrencyWhile(async () => {
      const now = Date.now();
      const stored = await this.ctx.storage.get<Decision>("decision");
      if (stored !== undefined && stored.expiresAt > now) return stored.allowed;

      const allowed = (await this.env.UPLOAD_LIMITER.limit({ key: ip })).success;
      await this.ctx.storage.put("decision", {
        allowed,
        expiresAt: now + ADMISSION_TTL_MS,
      } satisfies Decision);
      try {
        // Истёкшее решение больше не нужно: будильник освобождает хранилище,
        // чтобы по одному объекту на публикацию не копились записи.
        await this.ctx.storage.setAlarm(now + ADMISSION_TTL_MS);
      } catch (e) {
        console.error("[share] admission alarm failed", e);
      }
      return allowed;
    });
  }

  async alarm(): Promise<void> {
    await this.ctx.storage.deleteAll();
  }
}
