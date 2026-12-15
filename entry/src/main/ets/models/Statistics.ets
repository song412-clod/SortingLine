export class StatisticsBucket {
  startAtMs: number = 0;
  completed: number = 0;
  pending: number = 0;
  failed: number = 0;
  cancelled: number = 0;
}

export class StatisticsSnapshot {
  completedA: number = 0;
  completedB: number = 0;
  completedC: number = 0;
  pendingCount: number = 0;
  failedCount: number = 0;
  cancelledCount: number = 0;
  activeCount: number = 0;
  runDurationMs: number = 0;
  timeBuckets: StatisticsBucket[] = [];
}
