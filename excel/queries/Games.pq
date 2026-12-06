let
    Selected = Table.SelectColumns(GameStages, {"game_id", "game_date", "raw_user_result", "raw_result", "result",
        "analysis_eligible", "user_color", "user_rating", "opponent_rating", "rating_difference", "time_class",
        "raw_opening", "normalized_opening", "opening_family", "opening_match_status", "opening_alias_id",
        "weather_match", "weather_status", "tavg_f", "tavg_c", "temperature_band", "prcp"}),
    Sorted = Table.Sort(Selected, {{"game_id", Order.Ascending}})
in
    Sorted
