import { LineGeometry, WorldPoint } from '../common/LineGeometry';
import { Cargo } from '../models/Cargo';
import { CargoColor, LineStatus, RouteId } from '../models/Enums';
import { SimulationState } from '../models/SimulationState';

class ScreenPoint {
  x: number;
  y: number;
  constructor(x: number, y: number) { this.x = x; this.y = y; }
}

// The Canvas is a view of the controller's snapshot. It never advances cargo
// positions and it has no independent timer or frame callback to clean up.
@Component
export struct ConveyorScene {
  @Prop @Watch('sceneChanged') state: SimulationState = new SimulationState();
  @Prop @Watch('sceneChanged') selectedCargoId: string = '';
  @Prop @Watch('sceneChanged') showLabels: boolean = true;
  onCargoSelected: (id: string) => void = (_id: string): void => {};

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private canvasReady: boolean = false;
  private canvasVisible: boolean = true;
  private widthVp: number = 0;
  private heightVp: number = 0;
  private sceneScale: number = 0;
  private originX: number = 0;
  private originY: number = 0;
  private beltWidth: number = 18;

  aboutToDisappear(): void {
    this.canvasReady = false;
  }

  private sceneChanged(): void {
    this.drawScene();
  }

  private projectPoint(route: RouteId, distanceMm: number): ScreenPoint {
    const point: WorldPoint = LineGeometry.point(route, distanceMm);
    return new ScreenPoint(this.originX + (point.x - point.y) * 0.8660254 * this.sceneScale,
      this.originY + (point.x + point.y) * 0.5 * this.sceneScale);
  }

  private line(from: ScreenPoint, to: ScreenPoint, color: string, width: number): void {
    this.context.beginPath();
    this.context.strokeStyle = color;
    this.context.lineWidth = width;
    this.context.lineCap = 'round';
    this.context.moveTo(from.x, from.y);
    this.context.lineTo(to.x, to.y);
    this.context.stroke();
  }

  private belt(from: ScreenPoint, to: ScreenPoint): void {
    this.line(new ScreenPoint(from.x, from.y + 4), new ScreenPoint(to.x, to.y + 4), '#07111C', this.beltWidth + 5);
    this.line(from, to, '#53728A', this.beltWidth + 4);
    this.line(from, to, '#263E50', this.beltWidth);

    const dx = to.x - from.x;
    const dy = to.y - from.y;
    const length = Math.sqrt(dx * dx + dy * dy);
    if (length < 1) { return; }
    const nx = -dy / length;
    const ny = dx / length;
    const count = Math.max(2, Math.floor(length / 15));
    for (let i = 1; i < count; i++) {
      const ratio = i / count;
      const x = from.x + dx * ratio;
      const y = from.y + dy * ratio;
      const half = this.beltWidth * 0.39;
      this.line(new ScreenPoint(x - nx * half, y - ny * half),
        new ScreenPoint(x + nx * half, y + ny * half), '#496477', 1);
    }
  }

  private text(value: string, point: ScreenPoint, color: string = '#AFC6D6', size: number = 10): void {
    this.context.fillStyle = color;
    // Canvas font sizes use physical pixels on the target device, while the
    // surrounding ArkUI text is sized in vp. Keep scene labels legible.
    this.context.font = `${Math.round(this.getUIContext().vp2px(size))}px sans-serif`;
    this.context.textAlign = 'center';
    this.context.fillText(value, point.x, point.y);
  }

  private circle(point: ScreenPoint, radius: number, color: string): void {
    this.context.beginPath();
    this.context.fillStyle = color;
    this.context.arc(point.x, point.y, radius, 0, Math.PI * 2);
    this.context.fill();
  }

  private drawStation(point: ScreenPoint, label: string, color: string): void {
    this.circle(point, this.beltWidth * 0.70, '#122C3D');
    this.circle(point, this.beltWidth * 0.42, color);
    this.circle(point, this.beltWidth * 0.19, '#D8F8FF');
    if (this.showLabels) {
      this.text(label, new ScreenPoint(point.x, point.y - this.beltWidth * 0.78 - 5), '#B9D1DE', 10);
    }
  }

  private drawExit(route: RouteId, name: string, color: string): void {
    const end = this.projectPoint(route, LineGeometry.BRANCH_LENGTH_MM);
    this.circle(end, 7, '#132A3B');
    this.circle(end, 4, color);
    if (this.showLabels) { this.text(name, new ScreenPoint(end.x + 13, end.y - 6), color, 10); }
  }

  private cargoColor(color: CargoColor): string {
    if (color === CargoColor.RED) { return '#F26663'; }
    if (color === CargoColor.BLUE) { return '#4CA3F2'; }
    if (color === CargoColor.YELLOW) { return '#F5C75C'; }
    return '#A5B6C5';
  }

  private polygon(points: ScreenPoint[], color: string): void {
    if (points.length === 0) { return; }
    this.context.beginPath();
    this.context.fillStyle = color;
    this.context.moveTo(points[0].x, points[0].y);
    for (let i = 1; i < points.length; i++) {
      this.context.lineTo(points[i].x, points[i].y);
    }
    this.context.closePath();
    this.context.fill();
  }

  private drawCargo(cargo: Cargo): void {
    const point = this.projectPoint(cargo.routeId, cargo.distanceMm);
    const half = Math.max(6, this.beltWidth * 0.36);
    const rise = half * 0.8;
    const drop = half * 0.9;
    const left = new ScreenPoint(point.x - half, point.y - rise);
    const top = new ScreenPoint(point.x, point.y - rise - half * 0.45);
    const right = new ScreenPoint(point.x + half, point.y - rise);
    const front = new ScreenPoint(point.x, point.y - rise + half * 0.45);
    this.polygon([left, front, new ScreenPoint(front.x, front.y + drop),
      new ScreenPoint(left.x, left.y + drop)], '#6C7E8A');
    this.polygon([front, right, new ScreenPoint(right.x, right.y + drop),
      new ScreenPoint(front.x, front.y + drop)], '#3C5364');
    this.polygon([left, top, right, front], this.cargoColor(cargo.sourceColor));
    if (cargo.id === this.selectedCargoId) {
      this.context.beginPath();
      this.context.strokeStyle = '#FFFFFF';
      this.context.lineWidth = 1.5;
      this.context.arc(point.x, point.y - rise * 0.5, half * 1.5, 0, Math.PI * 2);
      this.context.stroke();
    }
  }

  private drawScene(): void {
    if (!this.canvasReady || !this.canvasVisible || this.widthVp <= 0 || this.heightVp <= 0) { return; }
    const width = this.widthVp;
    const height = this.heightVp;
    this.context.clearRect(0, 0, width, height);
    this.context.fillStyle = '#0D1D2C';
    this.context.fillRect(0, 0, width, height);

    // All route coordinates come from LineGeometry.point. Fit the full world
    // bounds while leaving room for station and exit labels.
    const worldWidth = (LineGeometry.DIVERTER_MM + 1100 + 900) * 0.8660254;
    const worldHeight = (LineGeometry.DIVERTER_MM + 1100 + 900) * 0.5;
    this.sceneScale = Math.max(0.001, Math.min((width - 68) / worldWidth, (height - 62) / worldHeight));
    this.originX = (width - worldWidth * this.sceneScale) * 0.5;
    this.originY = (height - worldHeight * this.sceneScale) * 0.5;
    this.beltWidth = Math.max(12, Math.min(24, width * 0.058));

    const start = this.projectPoint(RouteId.MAIN, 0);
    const sensor = this.projectPoint(RouteId.MAIN, LineGeometry.SENSOR_MM);
    const diverter = this.projectPoint(RouteId.MAIN, LineGeometry.DIVERTER_MM);
    // Draw farther branches first so overlaps at the junction remain legible.
    this.belt(diverter, this.projectPoint(RouteId.A, LineGeometry.BRANCH_LENGTH_MM));
    this.belt(diverter, this.projectPoint(RouteId.B, LineGeometry.BRANCH_LENGTH_MM));
    this.belt(diverter, this.projectPoint(RouteId.C, LineGeometry.BRANCH_LENGTH_MM));
    this.belt(diverter, this.projectPoint(RouteId.PENDING, LineGeometry.BRANCH_LENGTH_MM));
    this.belt(start, diverter);
    this.drawExit(RouteId.A, 'A', '#55DAB5');
    this.drawExit(RouteId.B, 'B', '#69BBFF');
    this.drawExit(RouteId.C, 'C', '#BB9AF8');
    this.drawExit(RouteId.PENDING, '待处理', '#F5C66E');
    const statusColor = this.state.lineStatus === LineStatus.FAULTED ? '#FA7272' :
      this.state.lineStatus === LineStatus.RUNNING ? '#57DCB0' : '#F6C76E';
    this.drawStation(sensor, '识别', '#4AB8D9');
    this.drawStation(diverter, '分流', statusColor);
    if (this.showLabels) {
      this.text('上料', new ScreenPoint(start.x, start.y - this.beltWidth * 0.7 - 5), '#AFC6D6', 10);
    }

    // Draw cargo by projected depth without mutating the business snapshot.
    const cargos: Cargo[] = this.state.cargos.slice();
    cargos.sort((a: Cargo, b: Cargo): number =>
      this.projectPoint(a.routeId, a.distanceMm).y - this.projectPoint(b.routeId, b.distanceMm).y);
    for (let i = 0; i < cargos.length; i++) { this.drawCargo(cargos[i]); }
    if (cargos.length === 0) {
      this.context.fillStyle = '#6E8B9F';
      this.context.font = `${Math.round(this.getUIContext().vp2px(10))}px sans-serif`;
      this.context.textAlign = 'left';
      this.context.fillText('暂无在途货物', 14, height - 12);
    }
  }

  private selectCargo(x: number, y: number): void {
    let selected = '';
    let nearest = Number.MAX_VALUE;
    for (let i = 0; i < this.state.cargos.length; i++) {
      const cargo = this.state.cargos[i];
      const point = this.projectPoint(cargo.routeId, cargo.distanceMm);
      const dx = point.x - x;
      const dy = point.y - this.beltWidth * 0.15 - y;
      const distance = dx * dx + dy * dy;
      if (distance < 24 * 24 && distance < nearest) {
        selected = cargo.id;
        nearest = distance;
      }
    }
    this.onCargoSelected(selected);
  }

  build() {
    Canvas(this.context)
      .width('100%')
      .height('100%')
      .onReady((): void => {
        this.canvasReady = true;
        this.drawScene();
      })
      .onAreaChange((_oldValue: Area, newValue: Area): void => {
        this.widthVp = Number(newValue.width);
        this.heightVp = Number(newValue.height);
        this.drawScene();
      })
      .onVisibleAreaChange([0, 0.01], (_expanding: boolean, ratio: number): void => {
        this.canvasVisible = ratio > 0;
        if (this.canvasVisible) { this.drawScene(); }
      })
      .onClick((event: ClickEvent): void => { this.selectCargo(event.x, event.y); })
      .accessibilityText('分拣线实时场景，点击货物查看详情')
  }
}
