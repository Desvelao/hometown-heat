# Godot 4.7.2 with export templates, Android SDK, JDK and a debug keystore (pinned image).
FROM barichello/godot-ci:4.7.2

# python3: scripts/app_props.py (with Pillow and fontTools: scripts/make_icon.py). xvfb + mesa + X libs: rendering tests and the editor (make editor).
RUN apt-get update && apt-get install -y --no-install-recommends \
        python3 python3-pil python3-fonttools make rpm xvfb xauth libfontconfig1 libgl1-mesa-dri libglx-mesa0 libegl1 mesa-vulkan-drivers \
        libxcursor1 libxinerama1 libxi6 libxrandr2 libxkbcommon0 libpulse0 \
    && rm -rf /var/lib/apt/lists/*

# SDK packages Godot's Gradle build (Android AAB) needs: installed here because the SDK is read-only at run time.
RUN yes | sdkmanager --licenses >/dev/null \
    && sdkmanager "platforms;android-36" "build-tools;36.1.0" >/dev/null \
    && chmod -R a+rwX /usr/lib/android-sdk

# The base image keeps its Godot setup under /root. Builds run as the host user (docker-compose.yml sets
# `user:`), so give that user a HOME with the same editor settings, debug keystore and export templates.
ENV HOME=/home/dev
ENV PATH=$PATH:/usr/lib/android-sdk/platform-tools
RUN chmod 755 /root \
    && mkdir -p $HOME/.config $HOME/.local/share/godot $HOME/.cache $HOME/.gradle \
    && cp -r /root/.config/godot $HOME/.config/godot \
    && cp /root/debug.keystore $HOME/debug.keystore \
    && sed -i -e "s#/root/debug.keystore#$HOME/debug.keystore#" \
        -e "s#shutdown_adb_on_exit = true#shutdown_adb_on_exit = false#" $HOME/.config/godot/editor_settings-*.tres \
    && ln -s /root/.local/share/godot/export_templates $HOME/.local/share/godot/export_templates \
    && chmod -R a+rwX $HOME
WORKDIR /workspace
