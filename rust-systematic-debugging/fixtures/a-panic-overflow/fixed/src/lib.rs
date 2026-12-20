//! Fixture A (panic / overflow): returns the last `n` readings.

/// Returns the last `n` readings, or all of them if there are fewer than `n`.
pub fn last_n(readings: &[u32], n: usize) -> &[u32] {
    let start = readings.len().saturating_sub(n);
    &readings[start..]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn returns_last_two() {
        assert_eq!(last_n(&[3, 1, 4, 1, 5], 2), &[1, 5]);
    }

    #[test]
    fn zero_returns_empty() {
        assert_eq!(last_n(&[3, 1, 4], 0), &[] as &[u32]);
    }

    // Regression test for the bug report: asking for more readings than exist panics.
    #[test]
    fn n_larger_than_len_returns_all() {
        assert_eq!(last_n(&[7, 8], 5), &[7, 8]);
    }
}
