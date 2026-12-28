FROM ubuntu:22.04
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ARG DEBIAN_FRONTEND=noninteractive
ARG GODOT_VERSION=4.7
ARG GODOT_SHA256=0b1a6c54c2c619c12e169fe9241edda4b81080b519451cec2984bf0d2c6cb73c
ARG ANDROID_CLI_REV=13114758
ARG ANDROID_NDK_VERSION=29.0.14206865
ARG ANDROID_PLATFORM=36
ARG ANDROID_BUILD_TOOLS=36.1.0
ARG RUST_TOOLCHAIN=stable
# Upstream's vcpkg manifest has no baseline. Allow a reproducible override.
ARG VCPKG_REF=
ARG USERNAME=vscode
ARG USER_UID=1000
ARG USER_GID=1000

RUN test "$(dpkg --print-architecture)" = amd64 && apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl wget git git-lfs sudo zip unzip tar xz-utils zstd file jq ripgrep rsync \
    build-essential binutils clang clangd lldb gdb ccache ninja-build pkg-config \
    autoconf automake libtool bison flex gettext nasm yasm perl patch \
    python3 python3-pip python3-venv python3-setuptools python3-wheel openjdk-17-jdk \
    libssl-dev libudev-dev libdbus-1-dev libasound2-dev libpulse-dev libspeechd-dev \
    libx11-dev libxcursor-dev libxi-dev libxinerama-dev libxrandr-dev libxext-dev libxrender-dev \
    libxkbcommon-dev libwayland-dev libdecor-0-dev libfontconfig1-dev libfreetype6-dev \
    libgl1-mesa-dev libegl1-mesa-dev libgl1-mesa-dri mesa-vulkan-drivers libvulkan-dev vulkan-tools \
    libdrm-dev libva-dev libpipewire-0.3-dev libsystemd-dev libavahi-client-dev \
    ffmpeg libavcodec-dev libavformat-dev libavutil-dev libswscale-dev libswresample-dev libopus-dev \
    xvfb x11vnc xauth x11-utils openbox xterm novnc websockify fonts-dejavu-core \
    iproute2 iputils-ping procps usbutils shellcheck \
    && rm -rf /var/lib/apt/lists/*
RUN python3 -m pip install --no-cache-dir 'cmake==3.31.10' 'scons==4.9.1'

ENV ANDROID_HOME=/opt/android-sdk \
    ANDROID_SDK_ROOT=/opt/android-sdk \
    ANDROID_ABI=arm64-v8a \
    JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
ENV ANDROID_NDK_HOME=/opt/android-sdk/ndk/${ANDROID_NDK_VERSION} \
    ANDROID_NDK_ROOT=/opt/android-sdk/ndk/${ANDROID_NDK_VERSION} \
    NIGHTFALL_JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
ENV PATH=/opt/android-sdk/cmdline-tools/latest/bin:/opt/android-sdk/platform-tools:${PATH}
RUN mkdir -p "$ANDROID_HOME/cmdline-tools" && \
    curl --fail --location --retry 3 "https://dl.google.com/android/repository/commandlinetools-linux-${ANDROID_CLI_REV}_latest.zip" -o /tmp/android-cli.zip && \
    unzip -q /tmp/android-cli.zip -d /tmp/android-cli && \
    mv /tmp/android-cli/cmdline-tools "$ANDROID_HOME/cmdline-tools/latest" && \
    rm -rf /tmp/android-cli /tmp/android-cli.zip && \
    (yes || true) | sdkmanager --sdk_root="$ANDROID_HOME" --licenses >/dev/null && \
    sdkmanager --sdk_root="$ANDROID_HOME" "platform-tools" "platforms;android-${ANDROID_PLATFORM}" \
      "build-tools;${ANDROID_BUILD_TOOLS}" "ndk;${ANDROID_NDK_VERSION}" && \
    test -f "$ANDROID_NDK_ROOT/build/cmake/android.toolchain.cmake"

ENV NIGHTFALL_GODOT_EDITOR=/usr/local/bin/godot \
    NIGHTFALL_GODOT_TEMPLATE_DIR=/opt/godot/export_templates/${GODOT_VERSION}.stable
RUN mkdir -p /opt/godot "$NIGHTFALL_GODOT_TEMPLATE_DIR" && \
    curl -fL --retry 3 "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip" -o /tmp/godot.zip && \
    echo "$GODOT_SHA256  /tmp/godot.zip" | sha256sum -c - && \
    unzip -q /tmp/godot.zip -d /opt/godot && \
    ln -s "/opt/godot/Godot_v${GODOT_VERSION}-stable_linux.x86_64" /usr/local/bin/godot && \
    chmod +x /usr/local/bin/godot && rm /tmp/godot.zip && \
    curl -fL --retry 3 "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_export_templates.tpz" -o /tmp/templates.tpz && \
    unzip -q /tmp/templates.tpz -d /tmp/godot-templates && \
    cp -a /tmp/godot-templates/templates/. "$NIGHTFALL_GODOT_TEMPLATE_DIR/" && \
    rm -rf /tmp/godot-templates /tmp/templates.tpz && \
    test -f "$NIGHTFALL_GODOT_TEMPLATE_DIR/android_source.zip" && godot --version

ENV VCPKG_ROOT=/opt/vcpkg VCPKG_DEFAULT_TRIPLET=x64-linux VCPKG_DISABLE_METRICS=1
RUN git clone https://github.com/microsoft/vcpkg.git "$VCPKG_ROOT" && \
    if [[ -n "$VCPKG_REF" ]]; then git -C "$VCPKG_ROOT" checkout --detach "$VCPKG_REF"; fi && \
    "$VCPKG_ROOT/bootstrap-vcpkg.sh" -disableMetrics
ENV PATH=/opt/vcpkg:${PATH}

RUN groupadd --gid "$USER_GID" "$USERNAME" && useradd -m --uid "$USER_UID" --gid "$USER_GID" -s /bin/bash "$USERNAME" && \
    echo "$USERNAME ALL=(root) NOPASSWD:ALL" > "/etc/sudoers.d/$USERNAME" && chmod 0440 "/etc/sudoers.d/$USERNAME" && \
    chown -R "$USERNAME:$USERNAME" "$VCPKG_ROOT" "$ANDROID_HOME"
ENV HOME=/home/${USERNAME}
ENV CARGO_HOME=${HOME}/.cargo RUSTUP_HOME=${HOME}/.rustup \
    GRADLE_USER_HOME=${HOME}/.gradle \
    VCPKG_DEFAULT_BINARY_CACHE=${HOME}/.cache/vcpkg/archives \
    NIGHTFALL_BUILD_JOBS=8 CMAKE_BUILD_PARALLEL_LEVEL=8 CARGO_BUILD_JOBS=8
ENV PATH=${CARGO_HOME}/bin:${PATH}
USER ${USERNAME}
RUN curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs -o /tmp/rustup-init.sh && \
    sh /tmp/rustup-init.sh -y --profile minimal --default-toolchain "$RUST_TOOLCHAIN" --no-modify-path && rm /tmp/rustup-init.sh && \
    rustup component add rustfmt clippy && rustup target add aarch64-linux-android && \
    mkdir -p "$HOME/.android" "$GRADLE_USER_HOME" "$CARGO_HOME/registry" "$CARGO_HOME/git" "$VCPKG_DEFAULT_BINARY_CACHE"

USER root
COPY scripts/nf-dev /usr/local/bin/nf-dev
COPY scripts/nf-desktop /usr/local/bin/nf-desktop
COPY scripts/configure-godot.py /usr/local/bin/nf-configure-godot
RUN chmod 0755 /usr/local/bin/nf-dev /usr/local/bin/nf-desktop /usr/local/bin/nf-configure-godot
USER ${USERNAME}
WORKDIR /workspaces
CMD ["sleep", "infinity"]
