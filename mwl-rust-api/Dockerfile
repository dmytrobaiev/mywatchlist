FROM rust:1-slim-bookworm AS builder

WORKDIR /builder

RUN apt-get update \
	&& apt-get install -y --no-install-recommends pkg-config libssl-dev \
	&& rm -rf /var/lib/apt/lists/*

COPY . .

RUN cargo build --release

FROM debian:bookworm-slim

RUN apt-get update \
	&& apt-get install -y --no-install-recommends ca-certificates libssl3 curl \
	&& rm -rf /var/lib/apt/lists/*

COPY --from=builder /builder/target/release/mwl-rust-api /mwl-rust-api

EXPOSE 8001

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
	CMD curl -fsS "http://127.0.0.1:${PORT:-8001}/health" || exit 1

USER nobody:nogroup
CMD ["/mwl-rust-api"]
