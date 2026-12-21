use std::hint;

#[derive(Debug, PartialEq, Eq)]
pub struct ClockRollback;

pub fn wait_past(last_ms: u64, now_ms: impl Fn() -> Option<u64>) -> Result<(), ClockRollback> {
    loop {
        match now_ms() {
            Some(now) if now > last_ms => return Ok(()),
            Some(now) if now == last_ms => hint::spin_loop(),
            _ => return Err(ClockRollback),
        }
    }
}

#[cfg(test)]
mod tests {
    use std::cell::RefCell;

    use super::*;

    fn wait_with(readings: &[Option<u64>]) -> Result<(), ClockRollback> {
        let readings = RefCell::new(readings.iter().copied());
        wait_past(10, || readings.borrow_mut().next().expect("wait_past must stop at the last reading"))
    }

    #[test]
    fn waits_until_the_next_millisecond() {
        assert_eq!(wait_with(&[Some(10), Some(10), Some(11)]), Ok(()));
    }

    #[test]
    fn fails_when_the_clock_goes_back_during_the_wait() {
        assert_eq!(wait_with(&[Some(10), Some(9)]), Err(ClockRollback));
    }

    #[test]
    fn fails_when_the_clock_goes_back_before_the_epoch() {
        assert_eq!(wait_with(&[None]), Err(ClockRollback));
    }
}
