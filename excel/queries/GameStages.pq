let
    Selected = Table.SelectColumns(RawSources[Chess], {"gameId", "gameDate", "date", "userResult", "result", "userColor", "userRating", "opponentRating", "timeClass", "opening"}),
    Renamed = Table.RenameColumns(Selected, {{"gameId", "game_id"}, {"gameDate", "game_date"},
        {"userResult", "raw_user_result"}, {"result", "raw_result"}, {"userColor", "user_color"},
        {"userRating", "user_rating"}, {"opponentRating", "opponent_rating"},
        {"timeClass", "time_class"}, {"opening", "raw_opening"}}),
    // IDs are exact decimal text, not floating-point display strings.
    Ids = Table.TransformColumns(Renamed, {{"game_id", each
        if _ <> null and Number.RoundDown(_) = _ and _ < 9007199254740992
        then Number.ToText(_, "0", "en-US") else error "Invalid game ID", type text}}),
    DatesAndRatings = Table.TransformColumnTypes(Ids, {{"game_date", type date}, {"user_rating", Int64.Type}, {"opponent_rating", Int64.Type}}, "en-US"),
    DottedDate = Table.AddColumn(DatesAndRatings, "dotted_date", each
        Date.FromText(Text.Trim([date]), [Format="yyyy.MM.dd", Culture="en-US"]), type date),
    CheckedGrain = if List.NonNullCount(DottedDate[game_id]) = Table.RowCount(DottedDate)
        and List.Count(List.Distinct(DottedDate[game_id])) = Table.RowCount(DottedDate)
        and Table.IsEmpty(Table.SelectRows(DottedDate, each [game_date] <> [dotted_date] or [game_date] = null))
        then DottedDate else error "Game ID/date validation failed",
    StandardResult = Table.AddColumn(CheckedGrain, "result", each
        let key = Text.Lower(Text.Trim([raw_user_result]), "en-US") in
        if key = "win" then "Win" else if key = "loss" then "Loss"
        else if key = "draw" then "Draw" else if key = "abandoned" then "Abandoned"
        else error "Unknown player-perspective result", type text),
    Eligible = Table.AddColumn(StandardResult, "analysis_eligible", each List.Contains({"Win", "Loss", "Draw"}, [result]), type logical),
    RatingDifference = Table.AddColumn(Eligible, "rating_difference", each [user_rating] - [opponent_rating], Int64.Type),
    OpeningJoin = Table.NestedJoin(RatingDifference, {"raw_opening"}, OpeningLookup, {"raw_opening"}, "opening_lookup", JoinKind.LeftOuter),
    OpeningExpanded = Table.ExpandTableColumn(OpeningJoin, "opening_lookup", {"normalized_opening", "opening_family", "opening_match_status", "opening_alias_id", "raw_exact_family", "normalized_exact_family", "prefix_family"}),
    WeatherJoin = Table.NestedJoin(OpeningExpanded, {"game_date"}, Weather, {"weather_date"}, "weather", JoinKind.LeftOuter),
    WeatherExpanded = Table.ExpandTableColumn(WeatherJoin, "weather", {"weather_date", "tavg_f", "prcp", "tmax", "tmin"}),
    WeatherMatch = Table.AddColumn(WeatherExpanded, "weather_match", each [weather_date] <> null, type logical),
    FirstWeatherDate = List.Min(Weather[weather_date]),
    LastWeatherDate = List.Max(Weather[weather_date]),
    WeatherStatus = Table.AddColumn(WeatherMatch, "weather_status", each if [weather_match] then "matched"
        else if [game_date] < FirstWeatherDate then "before_coverage"
        else if [game_date] > LastWeatherDate then "after_coverage" else "missing_date_within_coverage", type text),
    // Fahrenheit is inferred from this export, not confirmed by export metadata.
    Celsius = Table.AddColumn(WeatherStatus, "tavg_c", each if [tavg_f] = null then null else ([tavg_f] - 32.0) * 5.0 / 9.0, type nullable number),
    TemperatureBand = Table.AddColumn(Celsius, "temperature_band", each if [tavg_f] = null then null
        else if [tavg_f] <= 83 then "cooler" else if [tavg_f] <= 88 then "moderate" else "hotter", type nullable text),
    CheckedJoins = if Table.RowCount(TemperatureBand) = Table.RowCount(CheckedGrain)
        and List.Count(List.Distinct(TemperatureBand[game_id])) = Table.RowCount(CheckedGrain)
        then TemperatureBand else error "An enrichment join changed game grain"
in
    CheckedJoins
