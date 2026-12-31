FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential \
        cmake \
        libxkbcommon-dev \
        qt6-base-dev \
        qt6-base-dev-tools

WORKDIR /work
