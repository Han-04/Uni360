"""Generate building routes for large drafts and select among them with CP-SAT."""

from collections import Counter, defaultdict
from dataclasses import dataclass

from ortools.sat.python import cp_model

from route_timing import available, merge, sweep_predecessors, travel


@dataclass(frozen=True)
class Stop:
    task: int
    start: int
    end: int
    walking: int


@dataclass(frozen=True)
class Route:
    worker: str
    stops: tuple[Stop, ...]

    @property
    def walking(self):
        return sum(stop.walking for stop in self.stops)


def equipment_usage(snapshot):
    usage = {name: [0] * 1440 for name in snapshot["equipment"]}
    for item in snapshot["equipment_busy"]:
        minutes = usage.get(item["name"])
        if minutes is not None:
            for minute in range(item["start"], item["end"]):
                minutes[minute] += 1
    return usage


def occupancy_spans(minutes, minimum):
    start = None
    for minute, quantity in enumerate([*minutes, 0]):
        if quantity >= minimum and start is None:
            start = minute
        elif quantity < minimum and start is not None:
            yield start, minute
            start = None


def build_routes(snapshot, predecessors, *, reverse_buildings=False, checklist_policy="split",
                 interchangeable=None, earliest_deadlines_first=False):
    jobs, now = snapshot["tasks"], snapshot["now_minute"]
    interchangeable = interchangeable or {}
    skills = [set(job["eligible"]) for job in jobs]
    equipment = snapshot["equipment"]
    usage = equipment_usage(snapshot)
    equipment_busy = {name: list(occupancy_spans(usage[name], limit))
                      for name, limit in equipment.items() if limit > 0}
    occupied = defaultdict(list)
    for item in snapshot["space_busy"]:
        occupied[item["facility_id"]].append((item["start"], item["end"]))
    for space, spans in occupied.items():
        occupied[space] = merge(spans)

    buildings = defaultdict(lambda: defaultdict(list))
    for index, job in enumerate(jobs):
        deadline = job["cutoff"] if earliest_deadlines_first else None
        space = job["id"] if job.get("allow_space_overlap") else job["facility_id"]
        buildings[job["building_id"]][(space, deadline)].append(index)
    ordered_buildings = sorted(buildings.values(), key=lambda spaces: min(
        jobs[space[0]]["path"] for space in spaces.values()), reverse=reverse_buildings)
    pending = []
    for spaces in ordered_buildings:
        for group in sorted(spaces.values(), key=lambda group: (jobs[group[0]]["path"], group[0])):
            pending.append(sorted(group, key=lambda index: (
                jobs[index]["earliest"], index in predecessors, jobs[index]["cutoff"], index)))
    if earliest_deadlines_first:
        # Finish work with narrower windows (such as the first toilet round)
        # while its shift is still available, then use the rest for flexible work.
        pending.sort(key=lambda group: jobs[group[0]]["cutoff"])
    routes = []
    planned_ends = {}
    worker_ids = set().union(*skills)
    # The first available window defines the shift. Keep each route across that
    # worker's windows so lunch and dinner do not reset walking or capacity.
    workers = sorted((worker for worker in snapshot["workers"]
                      if worker["id"] in worker_ids and worker["availability"]),
                     key=lambda worker: (worker["availability"][0][0],
                                         worker["availability"][-1][1], worker["id"]))
    for worker in workers:
        if not pending:
            break
        windows = worker["availability"]
        blocked = merge([(720, 780), *[(start, end) for start, end, _ in worker["busy"]]])
        remaining = worker["capacity"] - sum(end - start for start, end, booked in worker["busy"] if booked)
        previous, finished = None, now
        route = []
        for window in windows:
            while pending and remaining > 0:
                deferred = None
                deferred_rank = None
                for position, group in enumerate(pending):
                    tentative = []
                    freed = {}
                    cursor, cost = finished, 0
                    walking = travel(previous, jobs[group[0]]) if previous is not None else 0
                    if walking:
                        departures = available(windows, blocked, walking, finished, window[1])
                        if not departures:
                            continue
                        cursor = departures[0][0] + walking
                    for index in group:
                        job = jobs[index]
                        duration, name = job["duration"], job["equipment"]
                        if worker["id"] not in skills[index] or cost + walking + duration > remaining:
                            continue
                        if name and not equipment.get(name):
                            continue
                        sweep = predecessors.get(index) if index not in interchangeable else None
                        after_sweep = freed.get(sweep, planned_ends.get(sweep, now))
                        if sweep is not None and sweep not in freed and sweep not in planned_ends:
                            continue
                        space_busy = [] if job.get("allow_space_overlap") else occupied[job["facility_id"]]
                        busy = merge(blocked + space_busy + equipment_busy.get(name, []))
                        slots = available([window], busy, duration,
                                          max(now, cursor, job["earliest"], after_sweep), job["cutoff"])
                        if not slots:
                            continue
                        start = slots[0][0]
                        cursor = start + duration
                        tentative.append(Stop(index, start, cursor, walking))
                        freed[index] = cursor
                        cost += walking + duration
                        walking = 0
                    if not tentative:
                        continue
                    is_partial = len(tentative) < len(group)
                    if is_partial and (checklist_policy == "keep" or
                                       (checklist_policy == "break" and window == windows[-1])):
                        continue
                    wait = tentative[0].start - max(window[0], finished)
                    if wait <= 15 and (not is_partial or checklist_policy in ("split", "break")):
                        break
                    rank = wait > 15, is_partial, wait
                    if deferred_rank is None or rank < deferred_rank:
                        deferred_rank = rank
                        deferred = position, group, tentative, freed, cost
                else:
                    if deferred is None:
                        break
                    position, group, tentative, freed, cost = deferred

                route.extend(tentative)
                planned_ends.update(freed)
                remaining -= cost
                previous, finished = jobs[tentative[-1].task], tentative[-1].end
                leftover = [index for index in group if index not in freed]
                if leftover:
                    pending[position] = leftover
                else:
                    pending.pop(position)
                for stop in tentative:
                    job = jobs[stop.task]
                    space, name = job["facility_id"], job["equipment"]
                    if not job.get("allow_space_overlap"):
                        occupied[space] = merge([*occupied[space], (stop.start, stop.end)])
                    if name:
                        for minute in range(stop.start, stop.end):
                            usage[name][minute] += 1
                        equipment_busy[name] = list(occupancy_spans(usage[name], equipment[name]))
        if route:
            routes.append(Route(worker["id"], tuple(route)))
    return order_paired_stops(routes, interchangeable) if interchangeable else routes


def order_paired_stops(routes, interchangeable):
    starts = {stop.task: stop.start for route in routes for stop in route.stops}
    renamed = {}
    for mop, sweep in interchangeable.items():
        if mop in starts and (sweep not in starts or starts[mop] < starts[sweep]):
            renamed[mop], renamed[sweep] = sweep, mop
    if not renamed:
        return routes
    return [Route(route.worker, tuple(Stop(renamed.get(stop.task, stop.task), stop.start, stop.end, stop.walking)
                                      for stop in route.stops)) for route in routes]


def route_score(routes):
    return (sum(len(route.stops) for route in routes), -len(routes), -sum(route.walking for route in routes))


def select_routes(snapshot, predecessors, candidates, time_limit):
    # CP-SAT chooses complete feasible routes from several building passes.
    # The model grows with the candidate stops rather than every possible
    # task-to-task transition for every cleaner.
    baseline = max(candidates, key=route_score)
    routes = list(dict.fromkeys(route for plan in candidates for route in plan))
    if not routes or time_limit <= 0:
        return baseline
    model = cp_model.CpModel()
    selected = [model.new_bool_var(f"route:{index}") for index in range(len(routes))]
    tasks, workers, spaces, equipment = (defaultdict(list) for _ in range(4))
    baseline_routes = set(baseline)
    for route, chosen in zip(routes, selected):
        model.add_hint(chosen, int(route in baseline_routes))
        workers[route.worker].append(chosen)
        for stop in route.stops:
            job = snapshot["tasks"][stop.task]
            tasks[stop.task].append((chosen, stop))
            interval = model.new_optional_fixed_size_interval_var(
                stop.start, stop.end - stop.start, chosen, "")
            if not job.get("allow_space_overlap"):
                spaces[job["facility_id"]].append(interval)
            if job["equipment"]:
                equipment[job["equipment"]].append(interval)
    for choices in workers.values():
        model.add_at_most_one(choices)
    for choices in tasks.values():
        model.add_at_most_one(chosen for chosen, _ in choices)
    for intervals in spaces.values():
        if len(intervals) > 1:
            model.add_no_overlap(intervals)
    for mop, sweep in predecessors.items():
        for mop_route, mop_stop in tasks.get(mop, []):
            model.add_bool_or([mop_route.Not(), *(sweep_route for sweep_route, sweep_stop
                                                 in tasks.get(sweep, []) if sweep_stop.end <= mop_stop.start)])
    booked_equipment = equipment_usage(snapshot)
    for name, intervals in equipment.items():
        limit = snapshot["equipment"][name]
        counts = booked_equipment[name]
        demands = [1] * len(intervals)
        for quantity in range(1, min(limit, max(counts)) + 1):
            for start, end in occupancy_spans(counts, quantity):
                intervals.append(model.new_fixed_size_interval_var(start, end - start, ""))
                demands.append(1)
        model.add_cumulative(intervals, demands, limit)
    route_weight = 15 * len(snapshot["tasks"]) + 1
    coverage_weight = route_weight * (len(workers) + 1)
    model.maximize(sum(
        variable * (coverage_weight * len(route.stops) - route_weight - route.walking)
        for variable, route in zip(selected, routes)
    ))
    solver = cp_model.CpSolver()
    solver.parameters.max_time_in_seconds = min(time_limit, 4)
    solver.parameters.num_search_workers = 4
    if solver.solve(model) not in (cp_model.FEASIBLE, cp_model.OPTIMAL):
        return baseline
    result = [route for route, chosen in zip(routes, selected) if solver.boolean_value(chosen)]
    return max((baseline, result), key=route_score)


def optimize_building_routes(snapshot, time_limit):
    jobs = snapshot["tasks"]
    predecessors = sweep_predecessors(jobs)
    sweep_counts = Counter(predecessors.values())
    # Identical checks at one space can use either slot while packing, then
    # take the earlier slot for sweeping even when different workers do them.
    interchangeable = {mop: sweep for mop, sweep in predecessors.items()
                       if sweep_counts[sweep] == 1 and all(
                           jobs[mop][key] == jobs[sweep][key]
                           for key in ("duration", "earliest", "cutoff", "eligible", "equipment"))}
    candidates = [build_routes(snapshot, predecessors, reverse_buildings=reverse,
                               checklist_policy=policy, interchangeable=interchangeable,
                               earliest_deadlines_first=prioritize_deadlines)
                  for policy, prioritize_deadlines in (
                      ("split", False), ("break", False), ("keep", False), ("split", True))
                  for reverse in (False, True)]
    routes = select_routes(snapshot, predecessors, candidates, time_limit)
    names = {worker["id"]: worker["name"] for worker in snapshot["workers"]}
    covered = set()
    assignments = []
    for route in routes:
        for stop in route.stops:
            job = jobs[stop.task]
            covered.add(stop.task)
            assignments.append(dict(task_id=job["id"], worker_id=route.worker, worker_name=names[route.worker],
                                    starts=stop.start, ends=stop.end, title=job["title"], path=job["path"],
                                    travel=stop.walking))
    assignments.sort(key=lambda row: (row["worker_name"], row["worker_id"], row["starts"]))
    unassigned = []
    for index, job in enumerate(jobs):
        if index in covered:
            continue
        reason = "No available slot within the task window and shift capacity"
        if not job["eligible"]:
            reason = "No eligible cleaner for this checklist"
        elif job["equipment"] and not snapshot["equipment"].get(job["equipment"]):
            reason = "Equipment capacity has not been set"
        unassigned.append(dict(
            title=job["title"],
            path=job["path"],
            reason=reason,
            template_id=job.get("template_id"),
            facility_id=job.get("facility_id"),
            starts=job["earliest"],
            ends=job["earliest"] + job["duration"],
        ))
    return dict(revision=snapshot["revision"], assignments=assignments, unassigned=unassigned, optimal=False)
