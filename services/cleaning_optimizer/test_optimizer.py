import unittest

from optimizer import optimize
from building_routes import optimize_building_routes


def job(index, *, duration=45, earliest=480, cutoff=1020, level="L1", building="D", equipment=None):
    return dict(id=str(index), title=f"Cleaning {index}", path=f"Space {index}",
                facility_id=str(index), building_id=building, level_id=level,
                earliest=earliest, cutoff=cutoff, duration=duration, equipment=equipment,
                eligible=["a", "b"])


def fixture(tasks):
    return dict(revision="fixture", now_minute=0, tasks=tasks, space_busy=[], equipment_busy=[],
                equipment={}, workers=[
                    dict(id=worker, name=worker, capacity=480, availability=[[480, 1020]], busy=[])
                    for worker in ("a", "b")
                ])

def combined_daily_snapshot():
    return fixture([
        {**job(1), "title": "Toilet Cleaning", "facility_id": "toilet"},
        {**job(2, duration=10), "title": "Sweep floor", "facility_id": "stairs"},
        {**job(3, duration=10), "title": "Mop floor", "facility_id": "stairs"},
    ])

def twice_daily_snapshot():
    return fixture([
        {**job(1, earliest=540, cutoff=840), "title": "Toilet Cleaning", "facility_id": "toilet"},
        {**job(2, earliest=840), "title": "Toilet Cleaning", "facility_id": "toilet"},
        {**job(3, duration=10), "title": "Sweep floor", "facility_id": "stairs"},
        {**job(4, duration=10, earliest=495), "title": "Mop floor", "facility_id": "stairs"},
    ])


class CleaningRoutes(unittest.TestCase):
    def test_two_daily_toilet_occurrences_survive_one_draft(self):
        assignments = optimize(twice_daily_snapshot())["assignments"]
        self.assertEqual(4, len(assignments))
        toilet = [item for item in assignments if item["title"] == "Toilet Cleaning"]
        self.assertEqual([540, 840], [item["starts"] for item in toilet])

    def test_daily_toilet_sweep_and_mop_can_share_one_cleaner(self):
        assignments = optimize(combined_daily_snapshot())["assignments"]
        self.assertEqual({"Toilet Cleaning", "Sweep floor", "Mop floor"}, {a["title"] for a in assignments})
        self.assertEqual(1, len({a["worker_id"] for a in assignments}))
        self.assertEqual(70, assignments[-1]["ends"] - assignments[0]["starts"])
        by_title = {assignment["title"]: assignment for assignment in assignments}
        self.assertLessEqual(by_title["Sweep floor"]["ends"], by_title["Mop floor"]["starts"])

    def test_four_same_level_toilets_stay_with_one_cleaner(self):
        result = optimize(fixture([job(i) for i in range(4)]))
        assignments = result["assignments"]
        self.assertEqual([], result["unassigned"])
        self.assertEqual(1, len({a["worker_id"] for a in assignments}))
        self.assertEqual([0, 5, 5, 5], [a["travel"] for a in assignments])
        self.assertEqual(195, assignments[-1]["ends"] - assignments[0]["starts"])

    def test_work_and_travel_respect_lunch_and_capacity(self):
        snapshot = fixture([job(1, duration=230), job(2, duration=240, level="L2"),
                            job(3, duration=10, building="K")])
        result = optimize(snapshot)
        self.assertEqual([], result["unassigned"])
        self.assertEqual(2, len({a["worker_id"] for a in result["assignments"]}))
        for row in result["assignments"]:
            self.assertTrue(row["ends"] <= 720 or row["starts"] >= 780)

    def test_one_machine_cannot_be_booked_twice(self):
        snapshot = fixture([job(1, duration=10, earliest=480, cutoff=490, equipment="scrubber"),
                            job(2, duration=10, earliest=480, cutoff=490, equipment="scrubber")])
        snapshot["equipment"] = {"scrubber": 1}
        result = optimize(snapshot)
        self.assertEqual(1, len(result["assignments"]))
        self.assertEqual(1, len(result["unassigned"]))

    def test_cleaning_jobs_cannot_overlap_at_the_same_space(self):
        snapshot = fixture([job(1, duration=10, earliest=480, cutoff=490),
                            {**job(2, duration=10, earliest=480, cutoff=490), "facility_id": "1"}])
        result = optimize(snapshot)
        self.assertEqual(1, len(result["assignments"]))

    def test_event_can_share_a_space_with_a_different_cleaner(self):
        event = {**job(2, earliest=480, cutoff=525), "facility_id": "1",
                 "allow_space_overlap": True}
        fixed = {**job(1, earliest=480, cutoff=525), "eligible": ["a"]}
        for solve in (optimize, lambda snapshot: optimize_building_routes(snapshot, 1)):
            with self.subTest(solver=solve):
                assignments = solve(fixture([fixed, event]))["assignments"]
                self.assertEqual({("1", "a", 480), ("2", "b", 480)}, {
                    (row["task_id"], row["worker_id"], row["starts"]) for row in assignments
                })

                snapshot = fixture([event])
                snapshot["space_busy"] = [dict(facility_id="1", start=480, end=525)]
                snapshot["workers"][0]["busy"] = [[480, 525, True]]
                assignments = solve(snapshot)["assignments"]
                self.assertEqual(["b"], [row["worker_id"] for row in assignments])

    def test_exact_event_start_does_not_slide_to_next_available_slot(self):
        first = {**job(1, earliest=480, cutoff=525), "allow_space_overlap": True}
        second = {**job(2, earliest=540, cutoff=585), "allow_space_overlap": True}
        snapshot = fixture([first, second])
        for worker in snapshot["workers"]:
            worker["busy"] = [[480, 495, True]]

        for solve in (optimize, lambda snapshot: optimize_building_routes(snapshot, 1)):
            with self.subTest(solver=solve):
                draft = solve(snapshot)
                self.assertEqual([("2", 540)], [
                    (row["task_id"], row["starts"]) for row in draft["assignments"]
                ])
                self.assertEqual(1, len(draft["unassigned"]))

    def test_large_draft_spans_shifts_and_keeps_sweep_before_mop(self):
        workers = [f"cleaner-{index:03d}" for index in range(150)]
        tasks = []
        for index in range(24):
            shift_start = 480 if index < 12 else 840
            for offset, title in enumerate(("Mop floor", "Sweep floor")):
                tasks.append({
                    **job(index * 2 + offset, duration=10, earliest=shift_start,
                          cutoff=shift_start + 60, building=f"Block {index // 6}"),
                    "title": title, "facility_id": f"space-{index}", "eligible": workers,
                })
        snapshot = fixture(tasks)
        snapshot["workers"] = [
            dict(id=worker, name=worker, capacity=420, busy=[],
                 availability=[[480, 720], [780, 960]] if index < 75 else [[840, 1080], [1140, 1320]])
            for index, worker in enumerate(workers)
        ]

        result = optimize(snapshot)

        self.assertEqual("fixture", result["revision"])
        self.assertEqual([], result["unassigned"])
        assignments = {row["task_id"]: row for row in result["assignments"]}
        self.assertEqual(len(tasks), len(assignments))
        for index in range(24):
            mop, sweep = (assignments[str(index * 2 + offset)] for offset in (0, 1))
            self.assertLessEqual(sweep["ends"], mop["starts"])
            if index < 12:
                self.assertLessEqual(mop["ends"], 540)
            else:
                self.assertGreaterEqual(sweep["starts"], 840)


if __name__ == "__main__":
    unittest.main()
