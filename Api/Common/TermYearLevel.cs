namespace Api.Common;

/// <summary>
/// Works out which year level a term belonged to for one student, for terms recorded before the
/// system began stamping it onto the enrollment itself.
///
/// <para>
/// This is a reading of the evidence, not a record. The only per-term trace an old enrollment
/// leaves is the curriculum year of the subjects taken, so that is what gets counted. It is
/// right for a student who took a normal block and wrong for one whose whole term was back
/// subjects -- a third year repeating nothing but first year units reads as a first year here.
/// There is no data that would say otherwise, which is why a stamped value always wins and this
/// is only consulted when there is none.
/// </para>
/// </summary>
public static class TermYearLevel
{
    /// <summary>
    /// The year level holding the most units, or null when no subject carries one.
    ///
    /// <para>
    /// Weighted by units rather than counted by subject so that one stray back subject cannot
    /// outvote a full block. Ties go to the higher level: back subjects come from years already
    /// passed, so the highest year present is the better guess at where the student stands.
    /// </para>
    /// </summary>
    public static int? FromSubjects(IEnumerable<(int? YearLevel, decimal Units)> subjects)
    {
        var byLevel = new Dictionary<int, decimal>();
        foreach (var (level, units) in subjects)
        {
            if (level is not int l || l <= 0) continue;
            // A subject with no units on file still evidences the year; count it as a token 1.
            byLevel[l] = byLevel.GetValueOrDefault(l) + (units > 0 ? units : 1m);
        }

        if (byLevel.Count == 0) return null;

        int best = byLevel.Keys.First();
        foreach (var kv in byLevel)
        {
            if (kv.Value > byLevel[best] || (kv.Value == byLevel[best] && kv.Key > best))
            {
                best = kv.Key;
            }
        }
        return best;
    }
}
