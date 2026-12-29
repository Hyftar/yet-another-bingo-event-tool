defmodule Yabet.Osrs.BossLog do
  @moduledoc """
  Which bosses a page of the collection log belongs to.

  An item only says which pages it is on, and those are named after the boss as the
  game writes it, or after a place, or after several bosses at once. This is what
  ties an item back to the kill counts Wise Old Man tracks.

  Pages about anything else (clues, minigames, pets) are not in here. A new boss
  needs a line, along with its metric in `Yabet.Osrs.Metric`.
  """

  @pages %{
    "Abyssal Sire" => ~w(abyssal_sire),
    "Alchemical Hydra" => ~w(alchemical_hydra),
    "Amoxliatl" => ~w(amoxliatl),
    "Araxxor" => ~w(araxxor),
    "Barrows Chests" => ~w(barrows_chests),
    "Brutus" => ~w(brutus),
    "Bryophyta" => ~w(bryophyta),
    "Callisto and Artio" => ~w(callisto artio),
    "Cerberus" => ~w(cerberus),
    "Chambers of Xeric" => ~w(chambers_of_xeric chambers_of_xeric_challenge_mode),
    "Chaos Elemental" => ~w(chaos_elemental),
    "Chaos Fanatic" => ~w(chaos_fanatic),
    "Commander Zilyana" => ~w(commander_zilyana),
    "Corporeal Beast" => ~w(corporeal_beast),
    "Crazy Archaeologist" => ~w(crazy_archaeologist),
    "Dagannoth Kings" => ~w(dagannoth_prime dagannoth_rex dagannoth_supreme),
    "Deranged archaeologist" => ~w(deranged_archaeologist),
    "Doom of Mokhaiotl" => ~w(doom_of_mokhaiotl),
    "Duke Sucellus" => ~w(duke_sucellus),
    "Fortis Colosseum" => ~w(sol_heredit),
    "General Graardor" => ~w(general_graardor),
    "Giant Mole" => ~w(giant_mole),
    "Grotesque Guardians" => ~w(grotesque_guardians),
    "Hespori" => ~w(hespori),
    "Kalphite Queen" => ~w(kalphite_queen),
    "King Black Dragon" => ~w(king_black_dragon),
    "Kraken" => ~w(kraken),
    "Kree'arra" => ~w(kreearra),
    "K'ril Tsutsaroth" => ~w(kril_tsutsaroth),
    "Maggot King" => ~w(maggot_king),
    "Moons of Peril" => ~w(lunar_chests),
    "Nex" => ~w(nex),
    "Obor" => ~w(obor),
    "Phantom Muspah" => ~w(phantom_muspah),
    "Royal Titans" => ~w(the_royal_titans),
    "Sarachnis" => ~w(sarachnis),
    "Scorpia" => ~w(scorpia),
    "Scurrius" => ~w(scurrius),
    "Shellbane Gryphon" => ~w(shellbane_gryphon),
    "Skotizo" => ~w(skotizo),
    "Tempoross" => ~w(tempoross),
    "The Fight Caves" => ~w(tztok_jad),
    "The Fractured Archive" => ~w(the_fractured_archive),
    "The Gauntlet" => ~w(the_gauntlet the_corrupted_gauntlet),
    "The Hueycoatl" => ~w(the_hueycoatl),
    "The Inferno" => ~w(tzkal_zuk),
    "The Leviathan" => ~w(the_leviathan),
    "The Mad Angel" => ~w(mad_angel),
    "The Nightmare" => ~w(nightmare phosanis_nightmare),
    "The Whisperer" => ~w(the_whisperer),
    "Theatre of Blood" => ~w(theatre_of_blood theatre_of_blood_hard_mode),
    "Thermonuclear Smoke Devil" => ~w(thermonuclear_smoke_devil),
    "Tombs of Amascut" => ~w(tombs_of_amascut tombs_of_amascut_expert),
    "Vardorvis" => ~w(vardorvis),
    "Venenatis and Spindel" => ~w(venenatis spindel),
    "Vet'ion and Calvar'ion" => ~w(vetion calvarion),
    "Vorkath" => ~w(vorkath),
    "Wintertodt" => ~w(wintertodt),
    "Yama" => ~w(yama),
    "Zalcano" => ~w(zalcano),
    "Zulrah" => ~w(zulrah)
  }

  @doc "Every page that belongs to a boss."
  @spec pages() :: [String.t()]
  def pages, do: Map.keys(@pages)

  @doc """
  The metrics of the bosses that the given pages belong to.

  ## Examples

      iex> Yabet.Osrs.BossLog.bosses(["All Pets", "The Inferno"])
      ["tzkal_zuk"]

  """
  @spec bosses([String.t()]) :: [String.t()]
  def bosses(pages), do: pages |> Enum.flat_map(&Map.get(@pages, &1, [])) |> Enum.uniq()
end
