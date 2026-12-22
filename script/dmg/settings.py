"""Finder layout for the Pocket disk image, loaded by dmgbuild."""

format = "UDZO"
compression_level = 9
files = [defines["app"]]
symlinks = {"Applications": "/Applications"}
icon = "Resources/Pocket.icns"
background = "script/dmg/background.png"
window_rect = ((220, 150), (600, 340))
default_view = "icon-view"
icon_size = 96
text_size = 13
icon_locations = {"Pocket.app": (150, 154), "Applications": (450, 154)}
