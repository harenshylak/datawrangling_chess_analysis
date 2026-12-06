let
    // Opening resolution is deliberately not required for the weather population.
    EligibleTemperature = Table.SelectRows(Games, each [analysis_eligible] and [weather_match] and [tavg_f] <> null),
    Grouped = Table.Group(EligibleTemperature, {"temperature_band"}, {
        {"games", each Table.RowCount(_), Int64.Type},
        {"wins", each Table.RowCount(Table.SelectRows(_, each [result] = "Win")), Int64.Type},
        {"losses", each Table.RowCount(Table.SelectRows(_, each [result] = "Loss")), Int64.Type},
        {"draws", each Table.RowCount(Table.SelectRows(_, each [result] = "Draw")), Int64.Type}}),
    Bands = #table(type table [band_order=Int64.Type, temperature_band=text], {{1, "cooler"}, {2, "moderate"}, {3, "hotter"}}),
    Joined = Table.NestedJoin(Bands, {"temperature_band"}, Grouped, {"temperature_band"}, "summary", JoinKind.LeftOuter),
    Expanded = Table.ExpandTableColumn(Joined, "summary", {"games", "wins", "losses", "draws"}),
    EmptyCounts = Table.ReplaceValue(Expanded, null, 0, Replacer.ReplaceValue, {"games", "wins", "losses", "draws"}),
    WinRate = Table.AddColumn(EmptyCounts, "win_rate", each if [games] = 0 then null else [wins] / [games], type nullable number),
    Sorted = Table.Sort(WinRate, {{"band_order", Order.Ascending}})
in
    Sorted
