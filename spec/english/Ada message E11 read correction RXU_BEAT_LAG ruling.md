Remove RXU_BEAT_LAG. No check may depend on when a read word reaches its
beat; the pins already judge the bytes.
