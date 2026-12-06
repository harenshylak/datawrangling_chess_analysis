let
    G = Table.Buffer(Games), S = Table.Buffer(GameStages), W = Table.Buffer(Weather),
    AllOutcomes = Table.Combine({Table.SelectColumns(OpeningSummaryAll, {"games", "wins", "losses", "draws", "win_rate"}),
        Table.SelectColumns(WeatherSummary, {"games", "wins", "losses", "draws", "win_rate"})}),
    Checks = {
        {"game_date_range", List.Min(G[game_date]) = #date(2014, 5, 16) and List.Max(G[game_date]) = #date(2026, 1, 8)},
        {"weather_date_range", List.Min(W[weather_date]) = #date(2014, 5, 16) and List.Max(W[weather_date]) = #date(2025, 8, 24)},
        {"game_schema_22_columns", Table.ColumnCount(G) = 22},
        {"ids_present_and_unique", List.NonNullCount(G[game_id]) = Table.RowCount(G) and List.Count(List.Distinct(G[game_id])) = Table.RowCount(G)},
        {"dotted_dates_agree", Table.IsEmpty(Table.SelectRows(S, each [game_date] <> [dotted_date]))},
        {"valid_colors_and_time_classes", List.AllTrue(List.Transform(G[user_color], each List.Contains({"white", "black"}, _)))
            and List.AllTrue(List.Transform(G[time_class], each List.Contains({"rapid", "blitz", "daily"}, _)))},
        {"eligibility_matches_outcome", Table.IsEmpty(Table.SelectRows(G, each [analysis_eligible] <> List.Contains({"Win", "Loss", "Draw"}, [result])))},
        {"temperature_missingness", Table.IsEmpty(Table.SelectRows(G, each ([tavg_f] = null) <> ([tavg_c] = null)
            or ([temperature_band] <> null) <> ([weather_match] and [tavg_f] <> null)))},
        {"alias_id_status_agree", Table.IsEmpty(Table.SelectRows(G, each ([opening_match_status] = "aliases") <> ([opening_alias_id] <> null)))},
        {"no_family_for_unresolved", Table.IsEmpty(Table.SelectRows(G, each List.Contains({"placeholder", "ambiguous", "unmatched"}, [opening_match_status]) and [opening_family] <> null))},
        {"summary_outcomes_reconcile", Table.IsEmpty(Table.SelectRows(AllOutcomes, each [games] <> [wins] + [losses] + [draws]
            or (if [games] > 0 then [win_rate] = null or [win_rate] < 0 or [win_rate] > 1 else [win_rate] <> null)))},
        {"opening_summary_population", List.Sum(OpeningSummaryAll[games]) = Table.RowCount(Table.SelectRows(G, each [analysis_eligible] and [opening_family] <> null))},
        {"weather_summary_population", List.Sum(WeatherSummary[games]) = Table.RowCount(Table.SelectRows(G, each [analysis_eligible] and [weather_match] and [tavg_f] <> null))},
        {"normalization_apostrophes", fnNormalizeOpening("Queen's Pawn") = "queens pawn"},
        {"normalization_punctuation_whitespace", fnNormalizeOpening("  Caro-Kann  Defense ") = "caro kann defense"},
        {"normalization_preserves_accents", fnNormalizeOpening("Réti") = "réti"},
        {"normalization_preserves_null", fnNormalizeOpening(null) = null},
        {"required_metric_keys", Table.RowCount(ValidationChecks) = 73 and List.Count(List.Distinct(ValidationChecks[metric])) = 73},
        {"required_metrics_pass", List.AllTrue(ValidationChecks[passed])}
    },
    Results = #table(type table [check_name=text, passed=logical], Checks)
in
    Results
