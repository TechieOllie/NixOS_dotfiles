# The one opacity every translucent surface shares, so blur looks alike
# whether an app draws its own alpha (Ghostty, Luciole, Noctalia's notifications, Zen's interface) or the
# compositor fades its whole window (the Electron apps, through the
# rule home/noctalia.nix renders into umbriel/style.toml). It is high because
# that second kind fades text and images too. To see more or less of the
# blur, change this number. Noctalia's bar and panels don't follow it: they
# sit at 0.80, a fixed step of Noctalia's (home/noctalia.nix).
#
# A function of osConfig because only Umbriel hosts have blur on. niri (the
# VM) stays opaque: its blur rules are commented out in
# home/niri/cfg/rules.kdl, and its `opacity` rule can't show blur at all.
# Umbriel's can: it blurs behind a window faded by a rule
# (src/scene/surface_blur.cpp). See docs/decisions.md, "Blur on Umbriel".
osConfig: if osConfig.features.umbriel then 0.93 else 1.0
