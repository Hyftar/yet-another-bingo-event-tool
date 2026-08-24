ARG ELIXIR_VERSION=1.18.4
ARG OTP_VERSION=27.3.4.16
ARG DEBIAN_VERSION=bookworm-20260803-slim

ARG BUILDER_IMAGE="hexpm/elixir:${ELIXIR_VERSION}-erlang-${OTP_VERSION}-debian-${DEBIAN_VERSION}"
ARG RUNNER_IMAGE="debian:${DEBIAN_VERSION}"

FROM ${BUILDER_IMAGE} AS builder

# install build dependencies
RUN apt-get update -y && apt-get install -y build-essential git curl \
    && apt-get clean && rm -f /var/lib/apt/lists/*_*

# prepare build dir
WORKDIR /app

# install hex + rebar
# `--force` matters: without it these prompt for confirmation, get EOF in a
# non-interactive build, install nothing, and still exit 0 -- so the build only
# fails later, at `mix deps.get`.
RUN mix local.hex --force && mix local.rebar --force

# set build ENV
ENV MIX_ENV="prod"

# install mix dependencies
COPY mix.exs mix.lock ./
RUN mix deps.get
RUN mkdir config

# copy compile-time config files before we compile dependencies
# to ensure any relevant config change will trigger the dependencies
# to be re-compiled.
COPY config/config.exs config/${MIX_ENV}.exs config/
RUN mix deps.compile

COPY priv priv

COPY lib lib

COPY assets assets

# rel/overlays/bin/migrate is copied into the release root by `mix release`,
# which is what creates /app/bin/migrate.
COPY rel rel

# Compile the release
RUN mix compile

# Build the asset bundles. This has to run after `mix compile`: colocated
# JS/CSS is written into _build during compilation and Tailwind reads it from
# there. `assets.deploy` minifies both bundles and then digests priv/static,
# which is what `cache_static_manifest` in config/prod.exs points at.
RUN mix assets.setup
RUN mix assets.deploy

# Changes to config/runtime.exs don't require recompiling the code
COPY config/runtime.exs config/

RUN mix release

# start a new build stage so that the final image will only contain
# the compiled release and other runtime necessities
FROM ${RUNNER_IMAGE}


RUN apt-get update -y && \
    apt-get install -y libstdc++6 openssl libncurses5 locales ca-certificates make \
    && apt-get clean && rm -f /var/lib/apt/lists/*_*

# Set the locale
RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen

ENV LANG="en_US.UTF-8"
ENV LANGUAGE="en_US:en"
ENV LC_ALL="en_US.UTF-8"


WORKDIR "/app"

RUN useradd -m yabet
RUN chown -R yabet:yabet .

# set runner ENV
ENV MIX_ENV="prod"

# Only copy the final release from the build stage
COPY --from=builder /app/_build/${MIX_ENV}/rel/yabet ./

# So `make deploy-start` can be run by hand inside the container.
COPY Makefile ./

USER yabet

# If using an environment that doesn't automatically reap zombie processes, it is
# advised to add an init process such as tini via `apt-get install`
# above and adding an entrypoint. See https://github.com/krallin/tini for details
# ENTRYPOINT ["/tini", "--"]
# Same two steps as `make deploy-start`, but without make in the process tree:
# running the release through make leaves SIGTERM ignored, so the VM never shuts
# down gracefully and docker has to SIGKILL it after the stop timeout. `exec`
# makes beam.smp PID 1 so it receives the signal itself.
CMD ["/bin/sh", "-c", "/app/bin/migrate && exec /app/bin/yabet start"]
