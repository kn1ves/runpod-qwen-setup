# Bug report

Calling is_expired() without an explicit `now` raises TypeError: can't compare offset-naive and offset-aware datetimes. The server hits this on every default call.
