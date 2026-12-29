FROM debian:trixie-slim
RUN dpkg --add-architecture i386 && apt-get -o Acquire::Retries=4 update && \
    DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::Retries=4 install -y --no-install-recommends \
    gcc-aarch64-linux-gnu g++-aarch64-linux-gnu libc6-dev-arm64-cross binutils-aarch64-linux-gnu \
    qemu-user-static qemu-user-binfmt kmod systemd e2fsprogs rsync util-linux mount procps \
    file curl libcap2-bin python3 dpkg-dev patch patchelf desktop-file-utils device-tree-compiler \
    gzip xz-utils zstd 7zip ca-certificates wine wine32:i386 xvfb xauth && \
    7za i >/dev/null && rm -rf /var/lib/apt/lists/*
ENV WINEARCH=win32 WINEDEBUG=-all WINEPREFIX=/tmp/rkwine LC_ALL=C.UTF-8
WORKDIR /project
ENTRYPOINT ["bash", "/src/ci/build.sh"]
