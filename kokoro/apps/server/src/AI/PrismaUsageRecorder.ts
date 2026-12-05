import type { Db } from '../db.ts';
import type { UsageEntry, UsageRecorder } from './GroqProvider.ts';

/** Journal de consommation IA en base : sert au budget quotidien et au suivi des coûts. */
export class PrismaUsageRecorder implements UsageRecorder {
  constructor(private readonly db: Db) {}

  async record(entry: UsageEntry): Promise<void> {
    await this.db.aiUsage.create({ data: entry });
  }

  /** Tokens consommés depuis minuit UTC. */
  async tokensToday(userId: string): Promise<number> {
    const since = new Date();
    since.setUTCHours(0, 0, 0, 0);
    const sum = await this.db.aiUsage.aggregate({
      where: { userId, createdAt: { gte: since } },
      _sum: { promptTokens: true, completionTokens: true },
    });
    return (sum._sum.promptTokens ?? 0) + (sum._sum.completionTokens ?? 0);
  }
}
