"""Layout read by dmgbuild. No credentials are needed to compose the disk."""
import os

app = defines["app"]
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(app, "Contents", "Resources", "TintChord.icns")
background = defines["background"]
icon_locations = {"TintChord.app": (146, 195), "Applications": (474, 195)}
window_rect = ((190, 140), (620, 378))
icon_size = 106
text_size = 14
show_status_bar = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_tab_view = False
format = "UDZO"
