let
    // Synthetic candidates test matching behavior without entering the game data.
    Families = #table(type table [opening_family=text, family_key=text, key_length=Int64.Type],
        {{"Test", "test", 4}, {"Test Accepted", "test accepted", 13}, {"A-B", "a b", 3}, {"A B", "a b", 3}}),
    Longer = fnMatchFamily("test accepted line", Families, "prefix"),
    Boundary = fnMatchFamily("testimony", Families, "prefix"),
    Tie = fnMatchFamily("a b", Families, "prefix"),
    Missing = fnMatchFamily(null, Families, "prefix"),
    Blank = fnMatchFamily("", Families, "prefix"),
    Checks = #table(type table [check_name=text, passed=logical], {
        {"longest_prefix", Longer[family] = "Test Accepted" and not Longer[ambiguous]},
        {"whole_phrase_boundary", Boundary[family] = null and not Boundary[ambiguous]},
        {"tied_families_ambiguous", Tie[family] = null and Tie[ambiguous]},
        {"missing_key_unmatched", Missing[family] = null and not Missing[ambiguous]},
        {"blank_key_unmatched", Blank[family] = null and not Blank[ambiguous]}
    })
in
    Checks
