use snowflaked::Snowflake;

/// First millisecond past the 41-bit timestamp field. `i64::from_parts` masks the timestamp
/// to 41 bits, so from here on IDs would wrap and repeat earlier ones.
const TIMESTAMP_LIMIT: u64 = 1 << 41;
const MAX_SEQUENCE: u64 = 4095;

pub struct IdParts {
    timestamp: u64,
    instance: u64,
    sequence: u64,
}

impl Snowflake for IdParts {
    fn from_parts(timestamp: u64, instance: u64, sequence: u64) -> Self {
        Self { timestamp, instance, sequence }
    }

    fn timestamp(&self) -> u64 {
        self.timestamp
    }

    fn instance(&self) -> u64 {
        self.instance
    }

    fn sequence(&self) -> u64 {
        self.sequence
    }
}

impl IdParts {
    pub fn is_last_in_millisecond(&self) -> bool {
        self.sequence == MAX_SEQUENCE
    }

    pub fn encode(self) -> Option<i64> {
        (self.timestamp < TIMESTAMP_LIMIT).then(|| i64::from_parts(self.timestamp, self.instance, self.sequence))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn last_millisecond_can_fill_all_signed_id_bits() {
        let parts = IdParts::from_parts(TIMESTAMP_LIMIT - 1, 1023, 4095);
        assert_eq!(parts.encode(), Some(i64::MAX));
    }

    #[test]
    fn first_millisecond_past_the_limit_cannot_wrap_to_zero() {
        let parts = IdParts::from_parts(TIMESTAMP_LIMIT, 0, 0);
        assert_eq!(parts.encode(), None);
    }
}
