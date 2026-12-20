//! Fixture B (logic regression): checks whether a value lies in an inclusive range.

/// Returns `true` when `value` is within the inclusive range `start..=end`.
pub fn in_inclusive_range(value: i32, start: i32, end: i32) -> bool {
    value >= start && value <= end
}

/// Counts how many readings fall inside the inclusive range `start..=end`.
pub fn count_in_range(readings: &[i32], start: i32, end: i32) -> usize {
    readings
        .iter()
        .filter(|&&v| in_inclusive_range(v, start, end))
        .count()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn interior_and_start_are_included() {
        assert!(in_inclusive_range(10, 10, 20));
        assert!(in_inclusive_range(15, 10, 20));
    }

    #[test]
    fn outside_values_are_excluded() {
        assert!(!in_inclusive_range(9, 10, 20));
        assert!(!in_inclusive_range(21, 10, 20));
    }

    // Regression test for the bug report: the upper bound itself must count.
    #[test]
    fn upper_bound_is_included() {
        assert!(in_inclusive_range(20, 10, 20));
    }

    #[test]
    fn counts_readings_including_upper_bound() {
        assert_eq!(count_in_range(&[9, 10, 15, 20, 21], 10, 20), 3);
    }
}
