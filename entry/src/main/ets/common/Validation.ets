export enum ValidationSeverity { ERROR = 'ERROR', WARNING = 'WARNING' }

export class ValidationIssue {
  code: string;
  field: string;
  message: string;
  severity: ValidationSeverity;

  constructor(code: string, field: string, message: string,
    severity: ValidationSeverity = ValidationSeverity.ERROR) {
    this.code = code;
    this.field = field;
    this.message = message;
    this.severity = severity;
  }
}

export class ValidationResult {
  issues: ValidationIssue[] = [];

  get isValid(): boolean {
    return !this.issues.some((issue: ValidationIssue): boolean => issue.severity === ValidationSeverity.ERROR);
  }

  add(code: string, field: string, message: string,
    severity: ValidationSeverity = ValidationSeverity.ERROR): void {
    this.issues.push(new ValidationIssue(code, field, message, severity));
  }
}
