"""Timing rules shared by the cleaning draft models."""


def travel(left, right):
    if left["facility_id"] == right["facility_id"]:
        return 0
    if left["building_id"] != right["building_id"]:
        return 15
    return 5 if left["level_id"] == right["level_id"] else 10


def merge(spans):
    result = []
    for start, end in sorted(spans, key=lambda span: (span[0], span[1])):
        if result and start <= result[-1][1]:
            result[-1][1] = max(end, result[-1][1])
        else:
            result.append([start, end])
    return result


def available(windows, blocked, duration, earliest=0, deadline=1440):
    """Return inclusive start ranges for a contiguous interval."""
    starts = []
    for opens, closes in windows:
        cursor, stop = max(opens, earliest), min(closes, deadline)
        for start, end in blocked:
            if end <= cursor:
                continue
            if start >= stop:
                break
            if cursor + duration <= start:
                starts.append((cursor, start - duration))
            cursor = max(cursor, end)
        if cursor + duration <= stop:
            starts.append((cursor, stop - duration))
    return starts


def sweep_predecessors(jobs):
    def occurrence(job):
        return job["facility_id"], job.get("occurrence", job["earliest"]), job.get("allow_space_overlap", False)

    sweeps = {occurrence(job): index for index, job in enumerate(jobs)
              if job["title"].strip().lower() == "sweep floor"}
    return {index: sweeps[occurrence(job)] for index, job in enumerate(jobs)
            if job["title"].strip().lower() == "mop floor" and occurrence(job) in sweeps}
