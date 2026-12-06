let
    // 1. Distinct labels and canonical reference: one comparison key per family.
    Families = Table.Buffer(CanonicalFamilies),
    AliasRules = Table.Buffer(RawSources[Aliases]),
    ValidAliases = Table.RowCount(AliasRules) = 14
        and List.Count(List.Distinct(AliasRules[alias_id])) = 14
        and List.Count(List.Distinct(AliasRules[source_prefix])) = 14
        and List.AllTrue(List.Transform(Table.ToRecords(AliasRules), each
            [alias_id] <> null and [source_prefix] <> null and [target_family] <> null
            and [source_prefix] = fnNormalizeOpening([source_prefix])
            and List.Contains(Families[opening_family], [target_family], Comparer.Ordinal))),
    CheckedAliases = if ValidAliases then AliasRules else error "Invalid alias configuration",
    DistinctLabels = Table.Distinct(Table.SelectColumns(RawSources[Chess], {"opening"})),
    RenamedLabels = Table.RenameColumns(DistinctLabels, {{"opening", "raw_opening"}}),
    NormalizedLabels = Table.AddColumn(RenamedLabels, "normalized_opening",
        each fnNormalizeOpening([raw_opening]), type nullable text),

    // 2. Exact joins are the simple before-matching baselines.
    RawNames = Table.DuplicateColumn(Table.SelectColumns(Families, {"opening_family"}),
        "opening_family", "raw_exact_family"),
    RawReference = Table.RenameColumns(RawNames, {{"opening_family", "raw_opening"}}),
    ExactKeyCounts = Table.Group(Families, {"family_key"}, {{"n", each Table.RowCount(_), Int64.Type}}),
    UniqueKeys = Table.SelectRows(ExactKeyCounts, each [n] = 1),
    UniqueFamilies = Table.NestedJoin(Families, {"family_key"}, UniqueKeys,
        {"family_key"}, "unique_key", JoinKind.Inner),
    ExactReference = Table.RenameColumns(Table.SelectColumns(UniqueFamilies,
        {"family_key", "opening_family"}), {{"family_key", "normalized_opening"},
        {"opening_family", "normalized_exact_family"}}),
    RawJoin = Table.NestedJoin(NormalizedLabels, {"raw_opening"}, RawReference,
        {"raw_opening"}, "raw", JoinKind.LeftOuter),
    RawExpanded = Table.ExpandTableColumn(RawJoin, "raw", {"raw_exact_family"}),
    ExactJoin = Table.NestedJoin(RawExpanded, {"normalized_opening"}, ExactReference,
        {"normalized_opening"}, "exact", JoinKind.LeftOuter),
    ExactExpanded = Table.ExpandTableColumn(ExactJoin, "exact", {"normalized_exact_family"}),

    // 3. Pair, filter and group: longest whole-phrase candidates, with ties exposed.
    AddFamilies = Table.AddColumn(ExactExpanded, "families", each Families),
    ExpandedCandidates = Table.ExpandTableColumn(AddFamilies, "families",
        {"opening_family", "family_key", "key_length"}),
    PrefixCandidates = Table.SelectRows(ExpandedCandidates, each
        [normalized_opening] <> null and [normalized_opening] <> "undefined"
        and [family_key] <> null and [family_key] <> ""
        and ([normalized_opening] = [family_key]
            or Text.StartsWith([normalized_opening], [family_key] & " ", Comparer.Ordinal))),
    PrefixLengths = Table.Group(PrefixCandidates, {"raw_opening"},
        {{"key_length", each List.Max([key_length]), Int64.Type}}),
    LongestJoin = Table.NestedJoin(PrefixCandidates, {"raw_opening", "key_length"},
        PrefixLengths, {"raw_opening", "key_length"}, "longest", JoinKind.Inner),
    DistinctLongest = Table.Distinct(Table.SelectColumns(LongestJoin, {"raw_opening", "opening_family"})),
    PrefixCounts = Table.Group(DistinctLongest, {"raw_opening"},
        {{"prefix_count", each Table.RowCount(_), Int64.Type}}),
    CountedPrefixes = Table.NestedJoin(DistinctLongest, {"raw_opening"}, PrefixCounts,
        {"raw_opening"}, "counts", JoinKind.LeftOuter),
    ExpandedPrefixCounts = Table.ExpandTableColumn(CountedPrefixes, "counts", {"prefix_count"}),
    UniquePrefixes = Table.RenameColumns(Table.SelectColumns(
        Table.SelectRows(ExpandedPrefixCounts, each [prefix_count] = 1),
        {"raw_opening", "opening_family"}), {{"opening_family", "prefix_family"}}),
    PrefixJoin = Table.NestedJoin(ExactExpanded, {"raw_opening"}, UniquePrefixes,
        {"raw_opening"}, "prefix", JoinKind.LeftOuter),
    PrefixExpanded = Table.ExpandTableColumn(PrefixJoin, "prefix", {"prefix_family"}),
    CountsJoin = Table.NestedJoin(PrefixExpanded, {"raw_opening"}, PrefixCounts,
        {"raw_opening"}, "counts", JoinKind.LeftOuter),
    CountsExpanded = Table.ExpandTableColumn(CountsJoin, "counts", {"prefix_count"}),
    LabelPrefixes = Table.ReplaceValue(CountsExpanded, null, 0, Replacer.ReplaceValue, {"prefix_count"}),

    // 4. One leading alias, only for unresolved and nonambiguous labels.
    Unresolved = Table.SelectRows(LabelPrefixes, each [prefix_family] = null
        and [prefix_count] <= 1 and [normalized_opening] <> null
        and [normalized_opening] <> "undefined"),
    AddAliases = Table.AddColumn(Unresolved, "aliases", each CheckedAliases),
    ExpandAliases = Table.ExpandTableColumn(AddAliases, "aliases",
        {"alias_id", "source_prefix", "target_family"}),
    ApplicableAliases = Table.SelectRows(ExpandAliases, each
        [normalized_opening] = [source_prefix]
        or Text.StartsWith([normalized_opening], [source_prefix] & " ", Comparer.Ordinal)),
    UniqueAliases = if Table.RowCount(ApplicableAliases)
        = List.Count(List.Distinct(ApplicableAliases[raw_opening]))
        then ApplicableAliases else error "Multiple aliases apply",
    Rewritten = Table.AddColumn(UniqueAliases, "alias_key", each
        fnNormalizeOpening([target_family])
        & Text.Range([normalized_opening], Text.Length([source_prefix])), type text),
    AddAliasFamilies = Table.AddColumn(Rewritten, "families", each Families),
    ExpandAliasCandidates = Table.ExpandTableColumn(AddAliasFamilies, "families",
        {"opening_family", "family_key", "key_length"}),
    AliasCandidates = Table.SelectRows(ExpandAliasCandidates, each
        [alias_key] = [family_key]
        or Text.StartsWith([alias_key], [family_key] & " ", Comparer.Ordinal)),
    AliasLengths = Table.Group(AliasCandidates, {"raw_opening"},
        {{"key_length", each List.Max([key_length]), Int64.Type}}),
    AliasLongestJoin = Table.NestedJoin(AliasCandidates, {"raw_opening", "key_length"},
        AliasLengths, {"raw_opening", "key_length"}, "longest", JoinKind.Inner),
    AliasBest = Table.Distinct(Table.SelectColumns(AliasLongestJoin, {"raw_opening", "opening_family"})),
    AliasCounts = Table.Group(AliasBest, {"raw_opening"}, {{"alias_count", each Table.RowCount(_), Int64.Type}}),
    AliasCountJoin = Table.NestedJoin(AliasBest, {"raw_opening"}, AliasCounts,
        {"raw_opening"}, "counts", JoinKind.LeftOuter),
    AliasCountsExpanded = Table.ExpandTableColumn(AliasCountJoin, "counts", {"alias_count"}),
    AliasMatches = Table.RenameColumns(Table.SelectColumns(
        Table.SelectRows(AliasCountsExpanded, each [alias_count] = 1),
        {"raw_opening", "opening_family"}), {{"opening_family", "alias_family"}}),

    // 5. Build one unique label lookup, retaining provenance for the game join.
    AliasRuleJoin = Table.NestedJoin(LabelPrefixes, {"raw_opening"},
        Table.SelectColumns(Rewritten, {"raw_opening", "alias_id", "target_family"}),
        {"raw_opening"}, "rule", JoinKind.LeftOuter),
    RulesExpanded = Table.ExpandTableColumn(AliasRuleJoin, "rule",
        {"alias_id", "target_family"}, {"opening_alias_id", "target_family"}),
    AliasMatchJoin = Table.NestedJoin(RulesExpanded, {"raw_opening"}, AliasMatches,
        {"raw_opening"}, "match", JoinKind.LeftOuter),
    MatchesExpanded = Table.ExpandTableColumn(AliasMatchJoin, "match", {"alias_family"}),
    FinalFamily = Table.AddColumn(MatchesExpanded, "opening_family", each
        if [prefix_family] <> null then [prefix_family] else [alias_family], type nullable text),
    MatchStatus = Table.AddColumn(FinalFamily, "opening_match_status", each
        if [normalized_opening] = "undefined" then "placeholder"
        else if [prefix_count] > 1 then "ambiguous"
        else if [raw_exact_family] <> null then "raw_exact"
        else if [normalized_exact_family] <> null then "normalized_exact"
        else if [prefix_family] <> null then "family_prefix"
        else if [alias_family] <> null then "aliases" else "unmatched", type text),
    Checked = if Table.IsEmpty(Table.SelectRows(MatchStatus, each
        ([opening_alias_id] <> null and ([alias_family] = null or [alias_family] <> [target_family]))
        or ([raw_exact_family] <> null and [raw_exact_family] <> [opening_family])
        or ([normalized_exact_family] <> null and [normalized_exact_family] <> [opening_family])))
        then MatchStatus else error "A documented or earlier family was reassigned",
    Selected = Table.SelectColumns(Checked, {"raw_opening", "normalized_opening", "opening_family",
        "opening_match_status", "opening_alias_id", "raw_exact_family", "normalized_exact_family", "prefix_family"}),
    Sorted = Table.Sort(Selected, {{"raw_opening", Order.Ascending}})
in
    Sorted
