namespace Api.DTOs.Setup;

public class UnitLimitSettingsDto
{
    public decimal SummerMaxUnits { get; set; }
    public decimal GraduatingSummerMaxUnits { get; set; }
    public string? UpdatedBy { get; set; }
    public DateTime? UpdatedAt { get; set; }
}

public class SaveUnitLimitSettingsDto
{
    public decimal SummerMaxUnits { get; set; }
    public decimal GraduatingSummerMaxUnits { get; set; }
}

/// <summary>Setup → Dean's list rules. Units are always the student's regular study load.</summary>
public class DeansListRulesDto
{
    public decimal MaxGwa { get; set; }
    public decimal WorstGrade { get; set; }
    public string? UpdatedBy { get; set; }
    public DateTime? UpdatedAt { get; set; }
}

public class SaveDeansListRulesDto
{
    public decimal MaxGwa { get; set; }
    public decimal WorstGrade { get; set; }
}

/// <summary>The school's grading system, as the Grading System screen shows it.</summary>
public class GradingSystemDto
{
    public decimal MinGrade { get; set; }
    public decimal MaxGrade { get; set; }

    /// <summary>The highest mark that still passes.</summary>
    public decimal PassingGrade { get; set; }

    /// <summary>True when nobody has changed it and the DBTC default is in force.</summary>
    public bool IsDefault { get; set; }

    /// <summary>What marks may be recorded, in words.</summary>
    public required string Steps { get; set; }

    /// <summary>What passes and what fails, in words.</summary>
    public required string Passing { get; set; }

    public string? UpdatedBy { get; set; }
    public DateTime? UpdatedAt { get; set; }
}

public class SaveGradingSystemDto
{
    public decimal PassingGrade { get; set; }
}
