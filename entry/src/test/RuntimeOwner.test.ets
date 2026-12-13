import { describe, expect, it } from '@ohos/hypium';
import { RuntimeHandle, RuntimeOwner } from '../main/ets/services/AppRuntime';
import { CommandType, LineCommand } from '../main/ets/models/LineCommand';
import { LineStatus } from '../main/ets/models/Enums';
import { SortingLineController } from '../main/ets/services/SortingLineController';
import { ManualClock, MemoryControllerStorage } from './SimulationFixtures';

class FakeRuntimeHandle implements RuntimeHandle {
  starts: number = 0;
  closes: number = 0;
  failClose: boolean = false;
  waitForClose: boolean = false;
  finishClose: () => void = (): void => {};

  runClock(): void { this.starts++; }

  async close(): Promise<void> {
    this.closes++;
    if (this.failClose) { throw new Error('save failed'); }
    if (this.waitForClose) {
      await new Promise<void>((resolve: () => void): void => { this.finishClose = resolve; });
    }
  }
}

export default function runtimeOwnerTest() {
  describe('RuntimeOwner', () => {
    it('new_open_waits_for_prior_close_to_finish', 0, async (): Promise<void> => {
      const owner = new RuntimeOwner<FakeRuntimeHandle>();
      const first = new FakeRuntimeHandle(); first.waitForClose = true;
      const second = new FakeRuntimeHandle();
      let opens = 0;
      const open = async (): Promise<FakeRuntimeHandle> => {
        opens++;
        return opens === 1 ? first : second;
      };
      await owner.acquire(open);
      const closing = owner.release();
      const next = owner.acquire(open);
      await Promise.resolve();
      expect(first.closes).assertEqual(1);
      expect(opens).assertEqual(1);
      first.finishClose();
      await closing;
      expect((await next) === second).assertTrue();
      expect(opens).assertEqual(2);
      await owner.release();
    });

    it('failed_close_keeps_original_controller_for_retry', 0, async (): Promise<void> => {
      const owner = new RuntimeOwner<FakeRuntimeHandle>();
      const first = new FakeRuntimeHandle();
      let opens = 0;
      const open = async (): Promise<FakeRuntimeHandle> => { opens++; return first; };
      await owner.acquire(open);
      first.failClose = true;
      let failed = false;
      try { await owner.release(); } catch (_) { failed = true; }
      expect(failed).assertTrue();
      expect((await owner.get()) === first).assertTrue();
      expect((await owner.acquire(open)) === first).assertTrue();
      expect(opens).assertEqual(1);
      expect(first.starts).assertEqual(2);
      first.failClose = false;
      await owner.release();
      expect(first.closes).assertEqual(2);
    });

    it('failed_open_can_be_retried', 0, async (): Promise<void> => {
      const owner = new RuntimeOwner<FakeRuntimeHandle>();
      let failed = false;
      try {
        await owner.acquire(async (): Promise<FakeRuntimeHandle> => { throw new Error('open failed'); });
      } catch (_) { failed = true; }
      expect(failed).assertTrue();
      const retry = new FakeRuntimeHandle();
      expect((await owner.acquire(async (): Promise<FakeRuntimeHandle> => retry)) === retry).assertTrue();
      await owner.release();
    });

    it('controller_close_save_failure_retains_retryable_site', 0, async (): Promise<void> => {
      const owner = new RuntimeOwner<SortingLineController>();
      const storage = new MemoryControllerStorage();
      const clock = new ManualClock();
      let opens = 0;
      const open = async (): Promise<SortingLineController> => {
        opens++;
        return SortingLineController.create(storage, clock);
      };
      const controller = await owner.acquire(open);
      controller.stopClock();
      expect((await controller.execute(new LineCommand(CommandType.START))).accepted).assertTrue();
      storage.failuresRemaining = 1;
      let failed = false;
      try { await owner.release(); } catch (_) { failed = true; }
      expect(failed).assertTrue();
      expect((await owner.get()) === controller).assertTrue();
      expect(controller.snapshot().storageBlocked).assertTrue();
      const resumed = await owner.acquire(open);
      resumed.stopClock();
      expect(resumed === controller).assertTrue();
      expect(opens).assertEqual(1);
      expect((await resumed.execute(new LineCommand(CommandType.RETRY_SAVE))).accepted).assertTrue();
      expect(resumed.snapshot().checkpoint.stateDto.lineStatus).assertEqual(LineStatus.PAUSED);
      await owner.release();
      expect(storage.closed).assertTrue();
    });

    it('release_after_rapid_reopen_closes_new_controller', 0, async (): Promise<void> => {
      const owner = new RuntimeOwner<FakeRuntimeHandle>();
      const first = new FakeRuntimeHandle(); first.waitForClose = true;
      const second = new FakeRuntimeHandle();
      let opens = 0;
      const open = async (): Promise<FakeRuntimeHandle> => { opens++; return opens === 1 ? first : second; };
      await owner.acquire(open);
      const closeFirst = owner.release();
      const reopen = owner.acquire(open);
      const closeSecond = owner.release();
      await Promise.resolve();
      expect(opens).assertEqual(1);
      first.finishClose();
      await closeFirst;
      expect((await reopen) === second).assertTrue();
      await closeSecond;
      expect(second.closes).assertEqual(1);
      let unavailable = false;
      try { await owner.get(); } catch (_) { unavailable = true; }
      expect(unavailable).assertTrue();
    });
  });
}
