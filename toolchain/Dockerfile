FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends \
    clang-19 lld-19 llvm-19 libclang-rt-19-dev libc++-19-dev libc++abi-19-dev g++ \
    curl ca-certificates git unzip make cmake ninja-build pkg-config python3 file binutils procps strace \
    libssl-dev libcurl4-openssl-dev \
    libpulse-dev pulseaudio pulseaudio-utils \
    libdbus-1-dev dbus \
    libwayland-dev wayland-protocols libxkbcommon-dev libxcb1-dev libxcb-randr0-dev \
    libfreetype-dev libharfbuzz-dev libfontconfig-dev fonts-dejavu-core \
    libvulkan1 mesa-vulkan-drivers vulkan-tools weston xvfb \
    libnss3 libnspr4 libglib2.0-0t64 \
    >/dev/null && rm -rf /var/lib/apt/lists/*
COPY install.sh /tmp/install.sh
RUN sh /tmp/install.sh --version 0.0.21 --root /opt/blood && chmod -R a+rX /opt/blood
ADD --checksum=sha256:95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a \
    https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-linux-x86_64-release.zip /tmp/wgpu.zip
RUN mkdir -p /opt/wgpu-native && unzip -q /tmp/wgpu.zip -d /opt/wgpu-native && rm /tmp/wgpu.zip
COPY wgpu-cc /opt/blood/bin/wgpu-cc
ENV PATH=/opt/blood/bin:/usr/lib/llvm-19/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    BLOOD_CC=/opt/blood/bin/wgpu-cc HOME=/tmp
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends gnome-keyring libsecret-tools playerctl >/dev/null && rm -rf /var/lib/apt/lists/*
