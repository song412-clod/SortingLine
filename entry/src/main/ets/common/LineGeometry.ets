import { ExitId, RouteId } from '../models/Enums';

export class WorldPoint {
  x: number;
  y: number;
  constructor(x: number, y: number) { this.x = x; this.y = y; }
}

export class LineGeometry {
  static readonly STEP_MS: number = 20;
  static readonly MAX_PULSE_MS: number = 250;
  static readonly CHECKPOINT_MS: number = 2000;
  static readonly CARGO_LENGTH_MM: number = 120;
  static readonly SENSOR_MM: number = 1200;
  static readonly DIVERTER_MM: number = 2400;
  static readonly BRANCH_LENGTH_MM: number = 1400;

  static route(exit: ExitId): RouteId {
    switch (exit) {
      case ExitId.A: return RouteId.A;
      case ExitId.B: return RouteId.B;
      case ExitId.C: return RouteId.C;
      default: return RouteId.PENDING;
    }
  }

  static point(route: RouteId, distanceMm: number): WorldPoint {
    if (route === RouteId.MAIN) { return new WorldPoint(distanceMm, 0); }
    const offset = route === RouteId.A ? -900 : route === RouteId.B ? -300 : route === RouteId.C ? 300 : 900;
    const progress = Math.min(1, Math.max(0, distanceMm / LineGeometry.BRANCH_LENGTH_MM));
    return new WorldPoint(LineGeometry.DIVERTER_MM + progress * 1100, progress * offset);
  }
}
