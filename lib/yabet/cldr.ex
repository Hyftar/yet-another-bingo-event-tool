defmodule Yabet.Cldr do
  @moduledoc """
  The CLDR backend: locale data for anything that formats a date or a number.

  Locales are the same two Gettext has, and `gettext: YabetWeb.Gettext` is what
  lets a Gettext locale name be handed straight to a CLDR call, so the date in a
  page follows the locale the rest of its copy was translated in. Adding a
  Gettext locale means adding it here too, or dates fall back to English.

  `otp_app: :yabet` is what puts the locale data in `priv/cldr` instead of inside
  the `:ex_cldr` dependency: locales that do not ship with the package (fr does
  not) are downloaded the first time this module compiles, and from `priv` they
  are committed to the repo and copied into the release. So the Docker build
  never has to reach the CLDR download host, and it resolves through
  `:code.priv_dir/1` at runtime rather than through the working directory.
  """
  use Cldr,
    otp_app: :yabet,
    locales: ~w(en fr),
    default_locale: "en",
    gettext: YabetWeb.Gettext,
    providers: [Cldr.Number, Cldr.Calendar, Cldr.DateTime]
end
