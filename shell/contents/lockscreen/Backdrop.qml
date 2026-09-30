// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick.Effects

// The blurred wallpaper that glass refracts.
MultiEffect {
    // How far the wallpaper on screen has drifted from its place, in screen
    // heights, and so from this texture; positive is downward.
    property real shift: 0
}
