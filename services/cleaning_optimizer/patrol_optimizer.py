"""One CP-SAT solve for a week of hourly patrol rounds and guard breaks."""

import hashlib
from collections import Counter, defaultdict

from ortools.sat.python import cp_model


def optimize_patrol(snapshot):
    duties = snapshot["duties"]
    duty_counts = Counter(duty["worker_id"] for duty in duties if not duty["on_leave"])
    if any(count * 7 > 35 for count in duty_counts.values()):
        raise ValueError("A guard is rostered for more than 35 hours.")

    model = cp_model.CpModel()
    choices = defaultdict(list)
    breaks = {}
    breaks_by_hour = defaultdict(list)
    preferences = []
    for index, duty in enumerate(duties):
        if duty["on_leave"]:
            continue
        start = duty["first_round"]
        free = [hour for hour in range(8) if duty["free_hours"] & (1 << hour)]
        if not free:
            continue
        pauses = {hour: model.new_bool_var(f"break:{index}:{hour}") for hour in free}
        breaks[index] = pauses
        model.add_exactly_one(pauses.values())
        for hour, pause in pauses.items():
            breaks_by_hour[start + hour].append(pause)
            preferences.append(abs(hour - 4) * pause)

        if not snapshot["route_ready"] or duty["patrol_limit"] <= 0:
            continue
        rounds = {hour: model.new_bool_var(f"patrol:{index}:{hour}") for hour in free}
        model.add(sum(rounds.values()) <= min(4, duty["patrol_limit"]))
        for hour, selected in rounds.items():
            model.add(selected + pauses[hour] <= 1)
            if hour + 1 in rounds:
                model.add(selected + rounds[hour + 1] <= 1)
            choices[start + hour].append((index, selected))
            seed = f'{snapshot["week"]}:{start + hour}:{duty["worker_id"]}'
            rank = int.from_bytes(hashlib.sha256(seed.encode()).digest()[:2]) % 16
            preferences.append(rank * selected)

    overlaps = []
    for hour, breaks_at_hour in breaks_by_hour.items():
        if len(breaks_at_hour) > 1:
            overlap = model.new_int_var(0, len(breaks_at_hour) - 1, f"break_overlap:{hour}")
            model.add(overlap >= sum(breaks_at_hour) - 1)
            overlaps.append(overlap)
    coverage = []
    for options in choices.values():
        chosen = [option for _, option in options]
        model.add_at_most_one(chosen)
        coverage.extend(chosen)

    # Coverage dominates all break and random-order preferences.
    break_weight = 16 * 168 + 4 * len(duties) + 1
    coverage_weight = break_weight * (len(duties) + 1)
    model.maximize(coverage_weight * sum(coverage) - break_weight * sum(overlaps) - sum(preferences))
    solver = cp_model.CpSolver()
    solver.parameters.max_time_in_seconds = 15
    solver.parameters.num_search_workers = 1
    status = solver.solve(model)
    if status not in (cp_model.OPTIMAL, cp_model.FEASIBLE):
        raise ValueError("The optimizer could not build a weekly patrol draft.")

    assignments = [
        {"round": hour, "worker_id": duties[index]["worker_id"],
         "worker_name": duties[index].get("worker_name")}
        for hour in range(168)
        for index, option in choices[hour]
        if solver.boolean_value(option)
    ]
    covered = {row["round"] for row in assignments}
    return {
        "week": snapshot["week"],
        "revision": snapshot.get("revision"),
        "route_ready": snapshot["route_ready"],
        "assignments": assignments,
        "breaks": [
            {"first_round": duties[index]["first_round"],
             "worker_id": duties[index]["worker_id"],
             "round": duties[index]["first_round"] + hour}
            for index, pauses in breaks.items()
            for hour, pause in pauses.items()
            if solver.boolean_value(pause)
        ],
        "uncovered": [hour for hour in range(168) if hour not in covered],
    }
