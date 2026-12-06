let
    Expected = RawSources[Expected],
    Joined = Table.NestedJoin(Expected, {"metric"}, ValidationMetrics, {"metric"}, "measured", JoinKind.FullOuter),
    Renamed = Table.RenameColumns(Joined, {{"value", "expected_value"}}),
    Expanded = Table.ExpandTableColumn(Renamed, "measured", {"metric", "value"}, {"measured_metric", "value"}),
    Passed = Table.AddColumn(Expanded, "passed", each [metric] <> null and [measured_metric] <> null and [expected_value] = [value], type logical),
    Selected = Table.SelectColumns(Passed, {"metric", "expected_value", "value", "passed"}),
    Sorted = Table.Sort(Selected, {{"metric", Order.Ascending}})
in
    Sorted
