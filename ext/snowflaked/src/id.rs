use snowflaked::Snowflake;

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
    pub fn encode(self) -> Option<i64> {
        (self.timestamp < 1 << 41).then(|| i64::from_parts(self.timestamp, self.instance, self.sequence))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn last_millisecond_can_fill_all_signed_id_bits() {
        let parts = IdParts::from_parts((1 << 41) - 1, 1023, 4095);
        assert_eq!(parts.encode(), Some(i64::MAX));
    }

    #[test]
    fn first_millisecond_past_the_limit_cannot_wrap_to_zero() {
        let parts = IdParts::from_parts(1 << 41, 0, 0);
        assert_eq!(parts.encode(), None);
    }
}
