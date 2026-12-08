import { DecisionStatus, ExitId } from './Enums';

export class RuleDecision {
  status: DecisionStatus = DecisionStatus.UNDECIDED;
  ruleId: string = '';
  ruleNameSnapshot: string = '';
  ruleSetVersion: number = 0;
  conditionSummary: string = '';
  targetExit: ExitId = ExitId.NONE;
  isDefault: boolean = false;
  reason: string = '';
  decidedAtMs: number = 0;
}
