"""Daily cleaner routes. All times are minutes from midnight in Malaysia."""

from collections import defaultdict
from ortools.sat.python import cp_model


def travel(left, right):
    if left["facility_id"] == right["facility_id"]:
        return 0
    if left["building_id"] != right["building_id"]:
        return 15
    return 5 if left["level_id"] == right["level_id"] else 10


def merge(spans):
    result = []
    for start, end in sorted(spans):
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
            if start - cursor >= duration:
                starts.append((cursor, start - duration))
            cursor = max(cursor, end)
        if stop - cursor >= duration:
            starts.append((cursor, stop - duration))
    return starts


def optimize(snapshot, time_limit=18):
    jobs, workers = snapshot["tasks"], snapshot["workers"]
    job_counts = defaultdict(int)
    for job in jobs:
        for worker_id in job["eligible"]:
            job_counts[worker_id] += 1
    if sum(count * count for count in job_counts.values()) > 200_000:
        raise ValueError("This draft is too large. Select fewer buildings and generate separate drafts.")
    model = cp_model.CpModel()
    chosen = defaultdict(list)
    space_intervals = defaultdict(list)
    equipment_intervals = defaultdict(list)
    all_travel = []
    used = []
    now = snapshot["now_minute"]
    for item in snapshot["space_busy"]:
        space_intervals[item["facility_id"]].append((item["start"], item["end"]))

    occupied_spaces = {
        space: merge(intervals) for space, intervals in space_intervals.items()
    }
    space_intervals.clear()
    for worker in workers:
        worker_id = worker["id"]
        busy = worker["busy"]
        booked = sum(end - start for start, end, booked in busy if booked)
        blocked = merge([(720, 780), *[(start, end) for start, end, _ in busy]])
        options = []
        travel_options = {}
        for index, job in enumerate(jobs):
            equipment = job["equipment"]
            if worker_id not in job["eligible"] or (
                equipment and not snapshot["equipment"].get(equipment)
            ):
                continue
            windows = available(
                worker["availability"],
                merge(blocked + occupied_spaces.get(job["facility_id"], [])),
                job["duration"],
                max(now, job["earliest"]),
                job["cutoff"],
            )
            if not windows or booked + job["duration"] > worker["capacity"]:
                continue
            alias = f"{worker_id}:{index}"
            present = model.new_bool_var(alias)
            slot = model.new_int_var_from_domain(
                cp_model.Domain.from_intervals(windows), f"start:{alias}"
            )
            interval = model.new_optional_fixed_size_interval_var(
                slot, job["duration"], present, f"work:{alias}"
            )
            chosen[index].append((worker, present, slot))
            space_intervals[job["facility_id"]].append(interval)
            if equipment:
                equipment_intervals[equipment].append(interval)
            options.append((job, present, slot, min(a for a, _ in windows), max(b for _, b in windows)))

        if not options:
            continue
        employed = model.new_bool_var(f"used:{worker_id}")
        used.append(employed)
        arcs = [(0, 0, employed.Not())]
        moves = []
        for i, (job, present, starts, earliest, _) in enumerate(options, 1):
            arcs.extend([
                (i, i, present.Not()),
                (0, i, model.new_bool_var(f"first:{worker_id}:{i}")),
                (i, 0, model.new_bool_var(f"last:{worker_id}:{i}")),
            ])
            model.add_implication(present, employed)
            for j, (next_job, _, next_starts, _, latest) in enumerate(options, 1):
                if i == j:
                    continue
                minutes = travel(job, next_job)
                if earliest + job["duration"] + minutes > latest:
                    continue
                if minutes and minutes not in travel_options:
                    travel_options[minutes] = available(worker["availability"], blocked, minutes, now)
                if minutes and not travel_options[minutes]:
                    continue
                follows = model.new_bool_var(f"move:{worker_id}:{i}:{j}")
                arcs.append((i, j, follows))
                if minutes:
                    departure = model.new_int_var_from_domain(
                        cp_model.Domain.from_intervals(travel_options[minutes]),
                        f"depart:{worker_id}:{i}:{j}",
                    )
                    model.add(departure >= starts + job["duration"]).only_enforce_if(follows)
                    model.add(next_starts >= departure + minutes).only_enforce_if(follows)
                    moves.append(minutes * follows)
                else:
                    model.add(next_starts >= starts + job["duration"]).only_enforce_if(follows)
        model.add_circuit(arcs)
        model.add(sum(job["duration"] * present for job, present, *_ in options)
                  + sum(moves) + booked <= worker["capacity"])
        all_travel.extend(moves)

    for alternatives in chosen.values():
        model.add_at_most_one(present for _, present, _ in alternatives)
    # When both standard checklists are due for the same space and occurrence,
    # avoid mopping before the planned sweep.
    sweeps = {
        (job["facility_id"], job.get("occurrence", job["earliest"])): index
        for index, job in enumerate(jobs) if job["title"].strip().lower() == "sweep floor"
    }
    for index, job in enumerate(jobs):
        if job["title"].strip().lower() != "mop floor":
            continue
        sweep = sweeps.get((job["facility_id"], job.get("occurrence", job["earliest"])))
        if sweep is None:
            continue
        model.add(sum(present for _, present, _ in chosen[index])
                  <= sum(present for _, present, _ in chosen[sweep]))
        for _, mop_present, mop_starts in chosen[index]:
            for _, sweep_present, sweep_starts in chosen[sweep]:
                model.add(mop_starts >= sweep_starts + jobs[sweep]["duration"]).only_enforce_if(
                    [mop_present, sweep_present]
                )
    for intervals in space_intervals.values():
        if len(intervals) > 1:
            model.add_no_overlap(intervals)

    for name, intervals in equipment_intervals.items():
        capacity = snapshot["equipment"][name]
        events = defaultdict(int)
        for item in snapshot["equipment_busy"]:
            if item["name"] == name:
                events[item["start"]] += 1
                events[item["end"]] -= 1
        fixed, demands, count, previous = [], [], 0, 0
        for minute in sorted(events):
            if count > 0 and minute > previous:
                fixed.append(model.new_fixed_size_interval_var(previous, minute - previous, f"{name}:{previous}"))
                demands.append(min(count, capacity))
            count += events[minute]
            previous = minute
        model.add_cumulative(intervals + fixed, [1] * len(intervals) + demands, capacity)

    # A full route has at most one travel leg per job. The weights prioritize
    # covering tasks, then fewer routes, then travel and earlier starts.
    travel_weight = 1440 * len(jobs) + 1
    route_weight = travel_weight * (15 * len(jobs) + 1)
    coverage_weight = route_weight * (len(used) + 1)
    stops = [present for choices in chosen.values() for _, present, _ in choices]
    starts_cost = []
    for choices in chosen.values():
        for _, present, starts in choices:
            cost = model.new_int_var(0, 1440, "")
            model.add(cost == starts).only_enforce_if(present)
            model.add(cost == 0).only_enforce_if(present.Not())
            starts_cost.append(cost)
    model.maximize(coverage_weight * sum(stops) - route_weight * sum(used)
                   - travel_weight * sum(all_travel) - sum(starts_cost))
    solver = cp_model.CpSolver()
    solver.parameters.max_time_in_seconds = time_limit
    solver.parameters.num_search_workers = 4
    status = solver.solve(model)
    if status not in (cp_model.FEASIBLE, cp_model.OPTIMAL):
        raise ValueError("The solver did not find a draft. Try fewer buildings or review the shift windows.")

    assignments, unassigned = [], []
    for index, job in enumerate(jobs):
        match = next(((worker, solver.value(slot)) for worker, present, slot in chosen.get(index, [])
                      if solver.boolean_value(present)), None)
        if match is None:
            if not job["eligible"]:
                reason = "No eligible cleaner for this checklist"
            elif job["equipment"] and not snapshot["equipment"].get(job["equipment"]):
                reason = "Equipment capacity has not been set"
            else:
                reason = "No available slot within the task window and shift capacity"
            unassigned.append({"title": job["title"], "path": job["path"], "reason": reason})
        else:
            worker, starts = match
            assignments.append({
                "task_id": job["id"], "worker_id": worker["id"], "worker_name": worker["name"],
                "starts": starts, "ends": starts + job["duration"], "title": job["title"],
                "path": job["path"], "job": job,
            })
    assignments.sort(key=lambda row: (row["worker_name"], row["worker_id"], row["starts"]))
    previous = {}
    for row in assignments:
        worker = row["worker_id"]
        job = row.pop("job")
        row["travel"] = travel(previous[worker], job) if worker in previous else 0
        previous[worker] = job
    return {
        "revision": snapshot["revision"], "assignments": assignments, "unassigned": unassigned,
        "optimal": status == cp_model.OPTIMAL,
    }
