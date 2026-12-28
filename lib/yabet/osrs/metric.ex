defmodule Yabet.Osrs.Metric do
  @moduledoc """
  The Wise Old Man metrics a metric goal can be set on.

  Names are WOM's own, since they are what the competition endpoint is asked for.
  WOM has no endpoint listing them; the source is the keys of a player's
  `latestSnapshot.data`, and new bosses have to be added here by hand.

  `ehp` and `ehb` are left out. They are fractional estimates of time spent, not
  something a player can be asked to go and get.
  """

  @skills ~w(
    overall attack defence strength hitpoints ranged prayer magic cooking woodcutting
    fletching fishing firemaking crafting smithing mining herblore agility thieving slayer
    farming runecrafting hunter construction sailing
  )

  @bosses ~w(
    abyssal_sire alchemical_hydra amoxliatl araxxor artio barrows_chests brutus bryophyta
    callisto calvarion cerberus chambers_of_xeric chambers_of_xeric_challenge_mode
    chaos_elemental chaos_fanatic commander_zilyana corporeal_beast crazy_archaeologist
    dagannoth_prime dagannoth_rex dagannoth_supreme deranged_archaeologist
    doom_of_mokhaiotl duke_sucellus general_graardor giant_mole grotesque_guardians
    hespori kalphite_queen king_black_dragon kraken kreearra kril_tsutsaroth lunar_chests
    mad_angel maggot_king mimic nex nightmare phosanis_nightmare obor phantom_muspah
    sarachnis scorpia scurrius shellbane_gryphon skotizo sol_heredit spindel tempoross
    the_gauntlet the_corrupted_gauntlet the_fractured_archive the_hueycoatl the_leviathan
    the_royal_titans the_whisperer theatre_of_blood theatre_of_blood_hard_mode
    thermonuclear_smoke_devil tombs_of_amascut tombs_of_amascut_expert tzkal_zuk tztok_jad
    vardorvis venenatis vetion vorkath wintertodt yama zalcano zulrah
  )

  @activities ~w(
    bounty_hunter_hunter bounty_hunter_rogue clue_scrolls_all clue_scrolls_beginner
    clue_scrolls_easy clue_scrolls_medium clue_scrolls_hard clue_scrolls_elite
    clue_scrolls_master last_man_standing pvp_arena soul_wars_zeal guardians_of_the_rift
    colosseum_glory collections_logged
  )

  @kinds Map.new(@skills, &{&1, :skill})
         |> Map.merge(Map.new(@bosses, &{&1, :boss}))
         |> Map.merge(Map.new(@activities, &{&1, :activity}))

  @type kind :: :skill | :boss | :activity

  @spec all() :: [String.t()]
  def all, do: @skills ++ @bosses ++ @activities

  @doc "The metrics of one kind, in the order they should be offered."
  @spec of_kind(kind()) :: [String.t()]
  def of_kind(:skill), do: @skills
  def of_kind(:boss), do: @bosses
  def of_kind(:activity), do: @activities

  @doc "What a metric counts: experience for a skill, kills for a boss, a score otherwise."
  @spec kind(String.t()) :: kind() | nil
  def kind(metric), do: Map.get(@kinds, metric)

  @doc "A readable name. Not translated: these are proper nouns of an English game."
  @spec label(String.t()) :: String.t()
  def label(metric) do
    metric
    |> String.split("_")
    |> Enum.map_join(" ", &String.capitalize/1)
  end
end
